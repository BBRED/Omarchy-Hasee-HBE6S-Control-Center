import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../components"
import "../Model.js" as Model
import "../PanelStub.js" as PanelStub

        Column {
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher
  readonly property bool searchActive: procSearch.activeFocus
  id: procColumn
          width: parent.width
          spacing: Style.space(6)
          visible: procColumn.pp.tab === 6

          // What the search box is filtering by right now.
          property string procQuery: ""

          // No auto-focus: the search box lights up only once it actually
          // holds focus (a click, or Tab into it). Until then the panel's
          // j/k/r shortcuts keep working. Leaving the page hands the focus
          // back to the key catcher.
          onVisibleChanged: {
            if (!visible) Qt.callLater(function() { keyCatcher.forceActiveFocus() })
          }

          // The column widths of the table, shared by the header and the rows:
          // name, CPU, GPU, memory, ports, download, upload, then the kill
          // button. The process page widens the card to fit them.
          readonly property real nameWidth: Style.space(84)
          readonly property real cpuWidth: Style.space(56)
          readonly property real gpuWidth: Style.space(56)
          readonly property real memWidth: Style.space(68)
          readonly property real portWidth: Style.space(120)
          readonly property real downWidth: Style.space(80)
          readonly property real upWidth: Style.space(80)
          readonly property real killWidth: Style.space(56)

          // The rows scroll inside their own ListView with a scrollbar, so
          // the page stays about as tall as the overview instead of filling
          // the screen.
          readonly property real rowHeight: Style.space(22)
          readonly property real listMaxHeight: Style.space(260)

          // How the rows are ordered: a column key, then a direction. The
          // same header sorts again the other way on a second click. The
          // process page opens sorted by name.
          property string sortKey: "name"
          property bool sortAsc: true

          readonly property var sorters: ({
            name: function(p) { return p.name.toLowerCase() },
            cpu: function(p) { return p.cpu === null ? -1 : p.cpu },
            gpu: function(p) { return p.gpu === null ? -1 : p.gpu },
            mem: function(p) { return p.memMb === null ? -1 : p.memMb },
            ports: function(p) { return p.ports !== "" ? 1 : 0 },
            down: function(p) { return p.netDownKb === null ? -1 : p.netDownKb },
            up: function(p) { return p.netUpKb === null ? -1 : p.netUpKb }
          })

          readonly property var sortedProcs: {
            var rows = procColumn.pp.procs.slice()
            // Name, PID and listening port all match the same query, so
            // "chrome", a bare PID and a port number are one search box.
            var query = procQuery.trim().toLowerCase()
            if (query !== "") {
              rows = rows.filter(function(p) {
                return p.name.toLowerCase().indexOf(query) !== -1
                  || String(p.pid).indexOf(query) !== -1
                  || String(p.ports).toLowerCase().indexOf(query) !== -1
              })
            }
            var fn = sorters[sortKey]
            if (fn) {
              rows.sort(function(a, b) {
                var x = fn(a), y = fn(b)
                if (x === y) return 0
                var r = x < y ? -1 : 1
                return sortAsc ? r : -r
              })
            }
            return rows
          }

          // Grouped view and selection, modelled after
          // Murali-lns/omarchy-task-manager: same-name processes collapse
          // into one expandable row whose figures are the sums of the group,
          // rows are selected by click, and the end-task actions live in a
          // footer instead of on every row.
          property bool grouped: false
          property var expanded: ({})
          property string selectedKey: ""
          property string armedKey: ""

          readonly property bool selectedAlive: {
            if (selectedKey === "") return false
            for (var i = 0; i < displayRows.length; i++)
              if (displayRows[i].key === selectedKey) return true
            return false
          }

          readonly property var displayRows: {
            var rows = sortedProcs
            var out = []
            if (!grouped) {
              for (var i = 0; i < rows.length; i++) {
                var p = rows[i]
                out.push({ key: "p" + p.pid, isGroup: false, count: 1, pid: p.pid,
                  name: p.name, cpu: p.cpu, gpu: p.gpu, memMb: p.memMb,
                  ports: p.ports, netUpKb: p.netUpKb, netDownKb: p.netDownKb })
              }
              return out
            }
            var order = []
            var groups = {}
            for (var j = 0; j < rows.length; j++) {
              var q = rows[j]
              var g = groups[q.name]
              if (!g) {
                g = groups[q.name] = { key: "g:" + q.name, isGroup: true, count: 0,
                  pid: -1, name: q.name, cpu: null, gpu: null, memMb: null,
                  ports: [], netUpKb: null, netDownKb: null }
                order.push(g)
              }
              g.count += 1
              if (q.cpu !== null) g.cpu = (g.cpu === null ? 0 : g.cpu) + q.cpu
              if (q.gpu !== null) g.gpu = (g.gpu === null ? 0 : g.gpu) + q.gpu
              if (q.memMb !== null) g.memMb = (g.memMb === null ? 0 : g.memMb) + q.memMb
              if (q.netUpKb !== null) g.netUpKb = (g.netUpKb === null ? 0 : g.netUpKb) + q.netUpKb
              if (q.netDownKb !== null) g.netDownKb = (g.netDownKb === null ? 0 : g.netDownKb) + q.netDownKb
              if (q.ports !== "") {
                var parts = q.ports.split(" ")
                for (var s = 0; s < parts.length; s++)
                  if (parts[s] !== "" && g.ports.indexOf(parts[s]) === -1) g.ports.push(parts[s])
              }
            }
            for (var k = 0; k < order.length; k++) {
              var grp = order[k]
              grp.ports = grp.ports.join(" ")
              out.push(grp)
              if (expanded[grp.name]) {
                for (var m = 0; m < rows.length; m++) {
                  var c = rows[m]
                  if (c.name !== grp.name) continue
                  out.push({ key: "p" + c.pid, isGroup: false, count: 1, pid: c.pid,
                    name: c.name, cpu: c.cpu, gpu: c.gpu, memMb: c.memMb,
                    ports: c.ports, netUpKb: c.netUpKb, netDownKb: c.netDownKb })
                }
              }
            }
            return out
          }

          function toggleGroup(name) {
            var next = {}
            for (var k in expanded) next[k] = expanded[k]
            next[name] = !next[name]
            expanded = next
          }

          function endSelected(force) {
            var row = null
            for (var i = 0; i < displayRows.length; i++)
              if (displayRows[i].key === selectedKey) { row = displayRows[i]; break }
            if (!row) return
            if (row.isGroup) {
              for (var n = 0; n < procs.length; n++)
                if (procs[n].name === row.name) killProcess(procs[n].pid, force)
            } else {
              killProcess(row.pid, force)
            }
            if (!force) armedKey = selectedKey
          }

          function selectedName() {
            for (var i = 0; i < displayRows.length; i++)
              if (displayRows[i].key === selectedKey)
                return displayRows[i].isGroup
                  ? displayRows[i].name + "（" + displayRows[i].count + "）"
                  : displayRows[i].name + "（PID " + displayRows[i].pid + "）"
            return ""
          }

          // The rows live in a ListModel and are updated in place. Replacing
          // a JS array every poll would rebuild every delegate and yank the
          // list back to the top in the middle of a scroll.
          ListModel { id: procModel }

          function rowFields(p) {
            // ListModel drops a null member and never creates a role for it,
            // which would leave the delegate's required properties unbound.
            // Every numeric field is >= 0 when read, so -1 marks "no reading".
            return {
              key: p.key, isGroup: p.isGroup, count: p.count,
              pid: p.pid, name: p.name,
              cpu: p.cpu === null ? -1 : p.cpu,
              gpu: p.gpu === null ? -1 : p.gpu,
              memMb: p.memMb === null ? -1 : p.memMb,
              ports: p.ports,
              netUpKb: p.netUpKb === null ? -1 : p.netUpKb,
              netDownKb: p.netDownKb === null ? -1 : p.netDownKb
            }
          }

          function syncProcModel() {
            var rows = sortedProcs
            // Whether the view is parked at the end, read before the model
            // changes: layout after the change nudges contentY, which would
            // otherwise look like the user scrolled away from the bottom.
            var wasAtBottom = procList && procList.height > 0 &&
              procList.contentY >= procList.contentHeight - procList.height - 2
            // Empty cache (first sample, or a fully replaced list): plain fill.
            if (procModel.count === 0) {
              for (var a = 0; a < rows.length; a++) procModel.append(rowFields(rows[a]))
              return
            }
            // Drop the rows whose process has gone.
            var wanted = {}
            for (var i = 0; i < rows.length; i++) wanted[rows[i].key] = true
            for (var r = procModel.count - 1; r >= 0; r--) {
              if (!wanted[procModel.get(r).key]) procModel.remove(r)
            }
            // Then walk the target order: move a row into place, insert a new
            // one, or update the figures of the row already there. None of
            // these rebuilds a delegate, which is what made the table blink
            // whenever a process started or stopped.
            var at = {}
            for (var j = 0; j < procModel.count; j++) at[procModel.get(j).key] = j
            for (var pos = 0; pos < rows.length; pos++) {
              var row = rows[pos]
              var cur = at[row.key]
              if (cur === undefined) {
                procModel.insert(pos, rowFields(row))
                for (var k1 in at) if (at[k1] >= pos) at[k1] += 1
                at[row.key] = pos
              } else if (cur !== pos) {
                procModel.move(cur, pos, 1)
                if (cur < pos) {
                  for (var k2 in at) if (at[k2] > cur && at[k2] <= pos) at[k2] -= 1
                } else {
                  for (var k3 in at) if (at[k3] >= pos && at[k3] < cur) at[k3] += 1
                }
                at[row.key] = pos
              }
              procModel.set(pos, rowFields(row))
            }
            // Keep a selection that points at a live row: the first one when
            // nothing is selected, and the top row when the selection left.
            if (rows.length > 0) {
              var ok = false
              for (var w = 0; w < rows.length; w++)
                if (rows[w].key === selectedKey) { ok = true; break }
              if (!ok) selectedKey = rows[0].key
            } else selectedKey = ""
            // A shorter list (processes exiting) can leave contentY past the
            // new end, which draws a blank page under a bar that no longer
            // matches; a longer one must keep a view that was at the bottom
            // at the bottom. Fix both once the layout settles.
            Qt.callLater(function() {
              if (!procList) return
              var maxY = Math.max(0, procList.contentHeight - procList.height)
              if (procList.contentY > maxY || wasAtBottom) procList.contentY = maxY
            })
          }

          onSortedProcsChanged: syncProcModel()
          onDisplayRowsChanged: syncProcModel()
          Component.onCompleted: syncProcModel()

          function headerClicked(key) {
            if (key === "kill") return  // the action column does not sort
            if (sortKey === key) sortAsc = !sortAsc
            else { sortKey = key; sortAsc = key === "name" }
          }

          PanelSeparator { id: procSep; foreground: procColumn.pp.foreground }

          PanelSectionHeader {
            id: procHeader
            text: strings.t("proc.title")
            foreground: procColumn.pp.foreground
            fontFamily: procColumn.pp.fontFamily
          }

          // Search box at the top of the page: filters by name, PID or
          // listening port as you type. FilterInput is a TextInput, so input
          // methods (fcitx5) work here too.
          Rectangle {
            id: procSearchBox
            width: parent.width
            height: Style.space(26)
            radius: Style.space(4)
            color: Commons.Util.alpha(procColumn.pp.foreground, procSearch.activeFocus ? 0.10 : 0.05)
            // Focus is loud on purpose: an accent border two pixels wide and
            // a brighter fill make it obvious the next keystrokes go here.
            border.width: procSearch.activeFocus ? 2 : 1
            border.color: procSearch.activeFocus
              ? Commons.Color.accent
              : Commons.Util.alpha(procColumn.pp.foreground, 0.16)

            Behavior on border.color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

            // The whole frame focuses the input, not just the text run: this
            // sits under the input, which keeps its own clicks.
            MouseArea {
              anchors.fill: parent
              onClicked: procSearch.forceActiveFocus()
            }

            Text {
              id: procSearchGlyph
              anchors.left: parent.left
              anchors.leftMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "\uf002"
              color: procSearch.activeFocus ? Commons.Color.accent : Commons.Util.alpha(procColumn.pp.foreground, 0.55)
              font.family: procColumn.pp.fontFamily
              font.pixelSize: Style.font.caption
            }

            FilterInput {
              id: procSearch
              focus: false
              anchors.left: procSearchGlyph.right
              anchors.leftMargin: Style.space(6)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              color: procColumn.pp.foreground
              font.family: procColumn.pp.fontFamily
              font.pixelSize: Style.font.bodySmall
              onTextChanged: procColumn.procQuery = text
              // Escape or Enter hands the keys back to the panel, so j/k
              // scroll again and a second Escape closes the card as usual.
              Keys.onEscapePressed: function(event) {
                keyCatcher.forceActiveFocus()
                event.accepted = true
              }
              Keys.onReturnPressed: function(event) {
                keyCatcher.forceActiveFocus()
                event.accepted = true
              }
              Keys.onEnterPressed: function(event) {
                keyCatcher.forceActiveFocus()
                event.accepted = true
              }
            }

            Text {
              anchors.fill: procSearch
              verticalAlignment: Text.AlignVCenter
              visible: procSearch.text.length === 0 && !procSearch.preeditText
              textFormat: Text.PlainText
              text: strings.t("proc.search")
              color: Commons.Util.alpha(procColumn.pp.foreground, 0.45)
              font.family: procColumn.pp.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
          }

          Text {
            id: procEmptyText
            width: parent.width
            visible: procColumn.sortedProcs.length === 0
            textFormat: Text.PlainText
            text: procColumn.pp.procs.length === 0 ? strings.t("proc.empty") : strings.t("proc.noMatches")
            color: Commons.Util.alpha(procColumn.pp.foreground, 0.6)
            font.family: procColumn.pp.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }
          // The header: one cell per column, a click sorts by that column.
          Row {
            id: procHeaderRow
            width: parent.width - Style.space(10)
            spacing: Style.space(2)
            visible: procColumn.sortedProcs.length > 0

            Repeater {
              model: [
                { key: "name", label: strings.t("proc.colName"), width: procColumn.nameWidth, align: Text.AlignLeft },
                { key: "cpu", label: strings.t("proc.colCpu"), width: procColumn.cpuWidth, align: Text.AlignRight },
                { key: "gpu", label: strings.t("proc.colGpu"), width: procColumn.gpuWidth, align: Text.AlignRight },
                { key: "mem", label: strings.t("proc.colMem"), width: procColumn.memWidth, align: Text.AlignRight },
                { key: "ports", label: strings.t("proc.colPorts"), width: procColumn.portWidth, align: Text.AlignLeft },
                { key: "down", label: strings.t("proc.colDown"), width: procColumn.downWidth, align: Text.AlignRight },
                { key: "up", label: strings.t("proc.colUp"), width: procColumn.upWidth, align: Text.AlignRight }
              ]

                Rectangle {
                  id: headerCell
                  required property var modelData
                  width: modelData.width
                  height: Style.space(18)
                  radius: Style.space(4)
                  color: procColumn.sortKey === modelData.key
                    ? Commons.Util.alpha(procColumn.pp.foreground, 0.18)
                    : Commons.Util.alpha(procColumn.pp.foreground, 0.10)
                  border.width: 1
                  border.color: Commons.Util.alpha(procColumn.pp.foreground, 0.16)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: headerCell.modelData.label
                      + (procColumn.sortKey === headerCell.modelData.key
                        ? (procColumn.sortAsc ? " \u2191" : " \u2193") : "")
                    horizontalAlignment: headerCell.modelData.align
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    color: procColumn.sortKey === headerCell.modelData.key
                      ? procColumn.pp.foreground
                      : Commons.Util.alpha(procColumn.pp.foreground, 0.65)
                    font.family: procColumn.pp.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      keyCatcher.forceActiveFocus()
                      procColumn.headerClicked(headerCell.modelData.key)
                    }
                  }
                }
              }
            }

          // One row per process. A ListView, not a Repeater: the full process
          // table is hundreds of rows and only the visible ones are built.
          // The scrollbar is drawn here rather than as a control: the default
          // ScrollBar style draws nothing legible on the dark card.
          Item {
            id: procArea
            width: parent.width
            visible: procModel.count > 0
            readonly property real footerHeight: Style.space(30)
            height: Math.min(procModel.count * (procColumn.rowHeight + Style.space(2)),
              procColumn.listMaxHeight) + footerHeight

            ListView {
              id: procList
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              anchors.bottomMargin: parent.footerHeight
              anchors.rightMargin: Style.space(10)
              clip: true
              spacing: Style.space(2)
              boundsBehavior: Flickable.StopAtBounds
              interactive: contentHeight > height
              // Updated in place by syncProcModel(), never swapped out, so a
              // poll cannot reset the scroll position.
              model: procModel

              // The list owns its presses for flicking, so the parent's tap
              // handler never sees a click on a row; take focus back here.
              TapHandler {
                onTapped: keyCatcher.forceActiveFocus()
              }

              delegate: Item {
              id: procRow
              required property string key
              required property bool isGroup
              required property int count
              required property int pid
              required property string name
              required property real cpu
              required property real gpu
              required property real memMb
              required property string ports
              required property real netUpKb
              required property real netDownKb
              width: procList.width
              height: procColumn.rowHeight

                // Selected-row highlight, the way the reference task
                // manager marks the row the footer acts on.
                Rectangle {
                  anchors.fill: parent
                  radius: Style.space(4)
                  color: procColumn.selectedKey === procRow.key
                    ? Commons.Util.alpha(Commons.Color.accent, 0.16) : "transparent"
                  Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                }

                // Tap, not MouseArea: a TapHandler lets the ListView keep
                // its flick, while a click still selects the row.
                TapHandler {
                  onTapped: {
                    procColumn.selectedKey = procRow.key
                    keyCatcher.forceActiveFocus()
                  }
                }

                Row {
                  anchors.fill: parent
                  spacing: Style.space(2)

                Rectangle {
                  width: procColumn.nameWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: procRow.isGroup
                    ? Commons.Util.alpha(procColumn.pp.foreground, 0.10)
                    : Commons.Util.alpha(procColumn.pp.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(procColumn.pp.foreground, 0.12)

                  MouseArea {
                    anchors.fill: parent
                    enabled: procRow.isGroup
                    cursorShape: procRow.isGroup ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: procColumn.toggleGroup(procRow.name)
                  }

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: (procRow.isGroup
                      ? (procColumn.expanded[procRow.name] ? "▾ " : "▸ ")
                      : (procColumn.grouped ? "    └ " : ""))
                      + procRow.name
                      + (procRow.isGroup ? "（" + procRow.count + "）" : "")
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    color: procColumn.pp.foreground
                    font.family: procColumn.pp.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: procRow.isGroup
                  }
                }

                Rectangle {
                  width: procColumn.cpuWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: Commons.Util.alpha(procColumn.pp.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(procColumn.pp.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: procRow.cpu >= 0 ? numbered(procRow.cpu, 1) + "%" : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: Commons.Util.alpha(procColumn.pp.foreground, 0.75)
                    font.family: procColumn.pp.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Rectangle {
                  width: procColumn.gpuWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: Commons.Util.alpha(procColumn.pp.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(procColumn.pp.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: procRow.gpu >= 0
                      ? numbered(procRow.gpu, 0) + "%" : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: Commons.Util.alpha(procColumn.pp.foreground, 0.75)
                    font.family: procColumn.pp.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Rectangle {
                  width: procColumn.memWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: Commons.Util.alpha(procColumn.pp.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(procColumn.pp.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: procRow.memMb >= 0 ? strings.t("values.mb").arg(numbered(procRow.memMb, 0)) : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: Commons.Util.alpha(procColumn.pp.foreground, 0.75)
                    font.family: procColumn.pp.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Rectangle {
                  width: procColumn.portWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: procRow.ports !== ""
                    ? Commons.Util.alpha(procColumn.pp.foreground, 0.09)
                    : Commons.Util.alpha(procColumn.pp.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(procColumn.pp.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    // Several ports are shown whole: the column is as wide as
                    // the list needs and the text shrinks instead of eliding.
                    text: procRow.ports !== "" ? procRow.ports : "\u2014"
                    verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Style.font.caption - 2
                    color: Commons.Util.alpha(procColumn.pp.foreground, 0.7)
                    font.family: procColumn.pp.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Rectangle {
                  width: procColumn.downWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: Commons.Util.alpha(procColumn.pp.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(procColumn.pp.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: procRow.netDownKb >= 0 && procRow.netDownKb > 0
                      ? "\u2193 " + procColumn.pp.rateKb(procRow.netDownKb) : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: procRow.netDownKb >= 0 && procRow.netDownKb > 0
                      ? procColumn.pp.readColour : Commons.Util.alpha(procColumn.pp.foreground, 0.75)
                    font.family: procColumn.pp.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Rectangle {
                  width: procColumn.upWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: Commons.Util.alpha(procColumn.pp.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(procColumn.pp.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: procRow.netUpKb >= 0 && procRow.netUpKb > 0
                      ? "\u2191 " + procColumn.pp.rateKb(procRow.netUpKb) : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: procRow.netUpKb >= 0 && procRow.netUpKb > 0
                      ? procColumn.pp.writeColour : Commons.Util.alpha(procColumn.pp.foreground, 0.75)
                    font.family: procColumn.pp.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

              }
            }
          }

            // The end-task footer, in the style of the reference task
            // manager: the actions live here instead of on every row.
            // "End task" asks first (SIGTERM); "Force end" only appears once
            // that was tried and the target is still there (SIGKILL).
            Row {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              spacing: Style.space(6)

              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Style.space(240)
                textFormat: Text.PlainText
                text: procColumn.selectedKey === "" ? "" : strings.t("proc.selected")
                  .arg(procColumn.selectedName())
                elide: Text.ElideRight
                color: Commons.Util.alpha(procColumn.pp.foreground, 0.65)
                font.family: procColumn.pp.fontFamily
                font.pixelSize: Style.font.caption
              }

              Button {
                width: Style.space(110)
                height: Style.space(24)
                text: strings.t("proc.endTask")
                fontSize: Style.font.caption
                foreground: procColumn.pp.foreground
                fontFamily: procColumn.pp.fontFamily
                bordered: true
                enabled: procColumn.selectedKey !== ""
                onClicked: {
                  keyCatcher.forceActiveFocus()
                  procColumn.endSelected(false)
                }
              }

              Button {
                width: Style.space(110)
                height: Style.space(24)
                text: strings.t("proc.forceEnd")
                fontSize: Style.font.caption
                foreground: procColumn.pp.urgent
                fontFamily: procColumn.pp.fontFamily
                bordered: true
                visible: procColumn.armedKey === procColumn.selectedKey
                  && procColumn.selectedAlive
                onClicked: {
                  keyCatcher.forceActiveFocus()
                  procColumn.endSelected(true)
                }
              }
            }

            // The scrollbar, in the shell's own colours: a 4px thumb over a
            // quiet track, and a press or drag on it moves the list. It hides
            // itself when every row fits.
            Item {
              id: procScrollBar
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              anchors.bottomMargin: parent.footerHeight
              width: Style.space(6)
              // Count-based, not contentHeight-based: a model rebuild zeroes
              // contentHeight for a beat and would make the bar flicker.
              visible: procModel.count * (procColumn.rowHeight + Style.space(2))
                > procColumn.listMaxHeight

              readonly property real contentHeight: Math.max(1, procList.contentHeight)
              readonly property real thumbHeight: Math.max(Style.space(20),
                height * Math.min(1, procList.height / contentHeight))

              Rectangle {
                width: parent.width
                height: procScrollBar.thumbHeight
                radius: width / 2
                color: Commons.Util.alpha(procColumn.pp.foreground, procScrollDrag.pressed ? 0.75 : 0.55)
                y: (procScrollBar.height - height) * Math.max(0, Math.min(1,
                  procList.contentY / Math.max(1, procScrollBar.contentHeight - procList.height)))
              }

              MouseArea {
                id: procScrollDrag
                anchors.fill: parent
                // The thumb follows the pointer: its centre maps to contentY.
                function jumpTo(mouseY) {
                  var maxY = procScrollBar.contentHeight - procList.height
                  if (maxY <= 0) return
                  var travel = Math.max(1, procScrollBar.height - procScrollBar.thumbHeight)
                  var frac = Math.max(0, Math.min(1,
                    (mouseY - procScrollBar.thumbHeight / 2) / travel))
                  procList.contentY = frac * maxY
                }
                onPressed: function(mouse) { jumpTo(mouse.y) }
                onPositionChanged: function(mouse) { if (pressed) jumpTo(mouse.y) }
                onClicked: keyCatcher.forceActiveFocus()
              }
            }
          }



          Text {
            id: procKillHint
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("proc.killHint")
            color: Commons.Util.alpha(procColumn.pp.foreground, 0.55)
            font.family: procColumn.pp.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
