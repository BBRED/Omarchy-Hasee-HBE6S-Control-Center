#!/bin/bash

# Regression coverage for proc-kill, runnable with plain bash: `test/proc-kill.sh`.
#
# Every case runs against processes this script starts itself -- a real SIGTERM,
# a real escalation to SIGKILL, real /proc entries -- and the EXIT trap kills
# anything still running, so a failed assertion cannot leave a stray `sleep 300`
# behind. Cases that need a root process are skipped when there is none (or when
# this script is root, where the ownership check cannot fail).

set -uo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
helper=$here/../proc-kill

failures=0
pids=()
groups=()

cleanup() {
  local p
  for p in "${pids[@]}"; do
    kill -KILL -- "$p" 2>/dev/null || true
  done
  # A process started through setsid leads its own group, so its children (which
  # proc-kill itself does not touch) can be cleared with one signal.
  for p in "${groups[@]}"; do
    kill -KILL -- "-$p" 2>/dev/null || true
  done
  return 0
}
trap cleanup EXIT

fail() {
  echo "proc-kill test failed: $*" >&2
  failures=$((failures + 1))
}

expect() { # expect <what> <expected> <actual>
  [[ $2 == "$3" ]] || fail "$1: expected '$2', got '$3'"
}

run() { # run <args...>; leaves stdout+stderr in $out and the status in $rc
  out=$("$helper" "$@" 2>&1)
  rc=$?
}

reaped_gone() { # the pid is gone after we reap it ourselves
  local p=$1
  wait "$p" 2>/dev/null
  ! kill -0 "$p" 2>/dev/null
}

# procfs reports st_size 0 even for a full command line, so `[[ -s ]]` would be
# false for every process: read the first NUL-terminated word instead.
has_cmdline() {
  local word
  read -r -d '' word < "/proc/$1/cmdline" 2>/dev/null
}

[[ -x $helper ]] || {
  echo "proc-kill test failed: $helper is missing or not executable" >&2
  exit 1
}

# ------------------------------------------------- SIGTERM is enough for sleep

sleep 300 &
pid=$!
pids+=("$pid")
run "$pid"
expect "sigterm: output" "terminated" "$out"
expect "sigterm: exit" 0 "$rc"
reaped_gone "$pid" || fail "sigterm: process $pid is still running"

# ----------------------------------------- TERM ignored, so it escalates to KILL

# The shell ignores TERM and its `sleep` child inherits the same disposition, so
# only SIGKILL ends it. setsid gives it a group of its own: after the SIGKILL the
# sleep is reparented but stays in that group, where the cleanup above finds it.
setsid bash -c 'trap "" TERM; sleep 300' &
pid=$!
groups+=("$pid")
# Out of the job table: bash would otherwise report the expected SIGKILL on
# stderr as "Killed" when it reaps it. `wait` still works on a disowned child.
disown "$pid" 2>/dev/null || true
sleep 0.2
expect "stubborn: is its own session leader" "$pid" "$(ps -o sid= -p "$pid" 2>/dev/null | tr -d ' ')"
run "$pid"
expect "escalation: output" "killed" "$out"
expect "escalation: exit" 0 "$rc"
reaped_gone "$pid" || fail "escalation: process $pid is still running"
kill -KILL -- "-$pid" 2>/dev/null || true
sleep 0.3
[[ -z $(pgrep -g "$pid" 2>/dev/null) ]] ||
  fail "escalation: process group $pid still has members"

# --------------------------------------------------------------------- refusals

run 1
expect "pid 1: exit" 1 "$rc"
[[ $out == *"PID 1"* ]] || fail "pid 1: expected a refusal, got '$out'"

# A pid that was just reaped: it cannot be reused within these milliseconds.
sleep 0.01 &
dead=$!
wait "$dead" 2>/dev/null
run "$dead"
expect "nonexistent pid: exit" 1 "$rc"
[[ $out == *"no such process"* ]] || fail "nonexistent pid: got '$out'"

run abc
expect "non-numeric pid: exit" 2 "$rc"
[[ $out == *"invalid pid"* ]] || fail "non-numeric pid: got '$out'"

run 12abc
expect "trailing junk pid: exit" 2 "$rc"

run 0
expect "pid 0: exit" 2 "$rc"

run 4194305
expect "pid above the kernel maximum: exit" 2 "$rc"

# Kernel threads have an empty command line. They are root's, so they also test
# that the kernel-thread refusal is reported before the ownership one.
kpid=
for p in $(pgrep -u root 2>/dev/null); do
  (( p == 1 )) && continue
  [[ -d /proc/$p ]] || continue
  has_cmdline "$p" && continue
  kpid=$p
  break
done
if [[ -z $kpid ]]; then
  echo "proc-kill test: skipped kernel-thread check (none found)"
else
  run "$kpid"
  expect "kernel thread: exit" 1 "$rc"
  [[ $out == *"kernel thread, not signalled"* ]] ||
    fail "kernel thread: got '$out'"
fi

# A root process owned by someone else: refused with a message and left alone.
if (( EUID == 0 )); then
  echo "proc-kill test: skipped root-owned check (running as root)"
else
  rootpid=
  for p in $(pgrep -u root 2>/dev/null); do
    (( p == 1 )) && continue
    [[ -d /proc/$p ]] || continue
    has_cmdline "$p" || continue
    rootpid=$p
    break
  done
  if [[ -z $rootpid ]]; then
    echo "proc-kill test: skipped root-owned check (no root process with a command line)"
  else
    run "$rootpid"
    expect "root-owned: exit" 1 "$rc"
    [[ $out == *"not permitted"* ]] || fail "root-owned: got '$out'"
    # kill -0 would fail on a root process for want of permission, so check the
    # /proc entry instead: it is still there, so nothing was signalled.
    [[ -d /proc/$rootpid ]] ||
      fail "root-owned: $rootpid disappeared despite the refusal"
  fi
fi

# --------------------------------------------------------------- --check polls

sleep 300 &
pid=$!
pids+=("$pid")
run --check "$pid"
expect "--check alive: output" "alive" "$out"
expect "--check alive: exit" 0 "$rc"
kill -TERM -- "$pid" 2>/dev/null || true
wait "$pid" 2>/dev/null
run --check "$pid"
expect "--check gone: output" "gone" "$out"
expect "--check gone: exit" 1 "$rc"

# A pid that never existed reads the same way, which is what the panel polls for.
run --check "$dead"
expect "--check nonexistent: output" "gone" "$out"
expect "--check nonexistent: exit" 1 "$rc"

# ------------------------------------------------------------------- reporting

if (( failures > 0 )); then
  echo "proc-kill test failed: $failures assertion(s)" >&2
  exit 1
fi

echo "proc-kill test ok"