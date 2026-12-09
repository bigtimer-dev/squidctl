import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "squidctl.panel"
  ipcTarget: "squidctl"
  manageIpc: false

  // "" is the main page; "model" | "preset" | "effort" | "speed" opens its picker page.
  property string page: ""
  property int rowIndex: 0
  property bool cursorActive: false
  property bool centredOnBar: false

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property real iconSize: Style.bar.iconSize > 0 ? Style.bar.iconSize : Style.space(16)

  readonly property bool isActive: svc.running || svc.starting || (svc.powerBusy && svc.powerOn)
  readonly property color barIconColor: isActive ? barForeground : Qt.darker(barForeground, 1.55)
  readonly property color dotColor: svc.running ? "#3dd68c" : "#f0b429"
  readonly property string powerHint: svc.powerOn ? "Stop local LLM server" : "Start local LLM server"

  readonly property var settingRows: {
    var list = [
      { id: "model", label: "Model" },
      { id: "preset", label: "Preset" }
    ]
    if (svc.isQwen4) list.push({ id: "effort", label: "Thinking" })
    list.push({ id: "speed", label: "Speed" })
    return list
  }

  readonly property var toggleRows: {
    var list = []
    if (svc.isQwen4) {
      if (svc.hasPiLora) list.push({ id: "piLora", label: "Pi Coding LoRA", checked: svc.piLora })
      if (svc.hasLoop4hc) list.push({ id: "loop4hc", label: "Loop4-HC Depth", checked: svc.loop4hc })
    } else if (svc.hasUncensor) {
      list.push({ id: "uncensor", label: "Uncensor LoRA", checked: svc.uncensor })
    }
    list.push({ id: "vision", label: "Vision", checked: svc.vision })
    return list
  }

  readonly property var rows: {
    var r = ["power"]
    if (svc.showRestartBanner) r.push("restart")
    for (var i = 0; i < settingRows.length; i++) r.push(settingRows[i].id)
    for (var j = 0; j < toggleRows.length; j++) r.push("toggle:" + toggleRows[j].id)
    r.push("copyUrl")
    r.push("openApp")
    return r
  }

  readonly property var pageOptions: optionsFor(page)
  readonly property string currentRow: cursorActive && page === "" ? rows[Math.min(rowIndex, rows.length - 1)] : ""

  function optionsFor(id) {
    if (id === "model") return svc.modelOptions
    if (id === "preset") return svc.presetOptions
    if (id === "effort") return svc.effortOptions
    if (id === "speed") return svc.speedOptions
    return []
  }

  function valueOf(id) {
    if (id === "model") return svc.model
    if (id === "preset") return svc.activePreset
    if (id === "effort") return svc.effort
    if (id === "speed") return svc.speed
    return ""
  }

  function titleOf(id) {
    for (var i = 0; i < settingRows.length; i++) if (settingRows[i].id === id) return settingRows[i].label
    return ""
  }

  function labelOf(id) {
    if (id === "model") return svc.modelLabel
    if (id === "preset") return svc.activePresetLabel
    var opts = optionsFor(id)
    var val = valueOf(id)
    for (var i = 0; i < opts.length; i++) {
      if (String(opts[i].value) === val) return String(opts[i].label)
    }
    return val
  }

  function formatGpuLine() {
    if (!svc.running && !svc.starting) return "Idle (standby)"
    if (svc.gpuVramTotalMib > 0) {
      var usedG = (svc.gpuVramUsedMib / 1024.0).toFixed(1)
      var totG = (svc.gpuVramTotalMib / 1024.0).toFixed(1)
      return svc.gpuTempC + "°C · " + usedG + "/" + totG + " GB"
    }
    if (svc.freeVram !== "") return svc.freeVram + " free"
    return "Active"
  }

  function formatBarTooltip() {
    var head = "SquidCtl · " + (svc.running ? "Running" : (svc.starting ? "Starting…" : "Stopped"))
    var parts = [svc.modelLabel, svc.ctxK + "K"]
    if (svc.running && svc.lastTps !== "") parts.push(svc.lastTps)
    if (svc.gpuVramTotalMib > 0) parts.push(formatGpuLine())
    return head + "\n" + parts.join(" · ")
  }

  function inMiddleOfBar() {
    var window = root.QsWindow.window
    if (!window) return false
    var vertical = root.bar && root.bar.vertical
    var at = root.mapToItem(null, root.width / 2, root.height / 2)
    var span = vertical ? window.height : window.width
    var middle = vertical ? at.y : at.x
    return span > 0 && middle > span / 3 && middle < span * 2 / 3
  }

  function openPanel() {
    root.centredOnBar = root.inMiddleOfBar()
    root.open()
    if (root.centredOnBar) Qt.callLater(function() {
      if (root.opened && root.bar && typeof root.bar.setCenterHoverRevealSuppressed === "function")
        root.bar.setCenterHoverRevealSuppressed(true)
    })
  }

  function togglePanel() {
    if (root.opened) root.close()
    else root.openPanel()
  }

  function openPage(id, byPointer) {
    page = id
    var opts = optionsFor(id)
    var val = valueOf(id)
    var idx = 0
    for (var i = 0; i < opts.length; i++) {
      if (String(opts[i].value) === val) { idx = i; break }
    }
    rowIndex = idx
    if (byPointer) cursorActive = false
    panelFlick.contentY = 0
  }

  function leavePage(byPointer) {
    var from = page
    page = ""
    panelFlick.contentY = 0
    rowIndex = Math.max(0, rows.indexOf(from))
    if (byPointer) cursorActive = false
  }

  function choose(value, byPointer) {
    svc.setSetting(page, value)
    leavePage(byPointer)
  }

  function setRowCursor(id) {
    cursorActive = true
    rowIndex = Math.max(0, rows.indexOf(id))
  }

  function moveCursor(dx, dy) {
    cursorActive = true
    if (page !== "") {
      if (dx < 0) { leavePage(false); return }
      if (dy === 0) return
      rowIndex = Math.max(-1, Math.min(pageOptions.length - 1, rowIndex + dy))
      return
    }
    if (dx > 0 && optionsFor(currentRow).length > 0) { openPage(currentRow, false); return }
    if (dy === 0) return
    rowIndex = Math.max(0, Math.min(rows.length - 1, rowIndex + dy))
  }

  function activate(id, byPointer) {
    if (byPointer === undefined) byPointer = true
    if (id === "power") svc.togglePower()
    else if (id === "restart") svc.restartServer()
    else if (optionsFor(id).length > 0) openPage(id, byPointer)
    else if (id.indexOf("toggle:") === 0) {
      var k = id.slice(7)
      var cur = (k === "piLora" ? svc.piLora : k === "loop4hc" ? svc.loop4hc : k === "uncensor" ? svc.uncensor : svc.vision)
      svc.setSetting(k, !cur ? "1" : "0")
    }
    else if (id === "copyUrl") svc.copyApiUrl()
    else if (id === "openApp") { svc.openSquidCtl(); root.close() }
  }

  function activateCursor() {
    if (page !== "") {
      if (rowIndex < 0) leavePage(false)
      else if (rowIndex < pageOptions.length) choose(String(pageOptions[rowIndex].value), false)
      return
    }
    activate(currentRow, false)
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: if (!opened && centredOnBar && bar && typeof bar.setCenterHoverRevealSuppressed === "function") {
    bar.setCenterHoverRevealSuppressed(false)
  } else if (opened) {
    page = ""
    cursorActive = false
    rowIndex = 0
    panelFlick.contentY = 0
    svc.refresh()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  Service {
    id: svc
  }

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.openPanel() }
    function close(): void { root.close() }
    function toggle(): void { root.togglePanel() }
    function refresh(): string { svc.refresh(); return "ok" }
    function status(): string { return svc.state + " " + svc.modelLabel }
  }

  Component.onCompleted: svc.refresh()

  // Poll faster while the popover is open
  Timer {
    interval: 2000
    repeat: true
    running: root.opened && !svc.powerBusy
    onTriggered: svc.refresh()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    tooltipText: root.formatBarTooltip()
    iconComponent: Component {
      Item {
        SquidIcon {
          anchors.centerIn: parent
          iconSize: root.iconSize
          color: root.barIconColor
          eyeColor: root.bar ? root.bar.background : Commons.Color.background
          showDot: root.isActive
          dotColor: root.dotColor
        }
      }
    }
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) svc.openSquidCtl()
      else root.togglePanel()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    centerOnBar: root.centredOnBar
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(580))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        root.moveCursor(dx, dy)
      }
      onActivateRequested: if (root.cursorActive) root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        var key = t.toLowerCase()
        if (key === "c") svc.copyApiUrl()
        else if (key === "r") svc.refresh()
        else if (key === "o") { svc.openSquidCtl(); root.close() }
      }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          x: Style.space(2)
          width: panelFlick.width - Style.space(4)
          spacing: Style.space(10)

          // ---- Hero Header with Power Switch --------------------------------
          Item {
            id: hero
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, powerSwitch.implicitHeight)

            SquidIcon {
              id: heroIcon
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              iconSize: Style.font.display
              color: root.foreground
              eyeColor: Commons.Color.background
              opacity: root.isActive ? 1.0 : 0.48
              showDot: root.isActive
              dotColor: root.dotColor
            }

            ToggleSwitch {
              id: powerSwitch
              checked: svc.powerOn
              busy: svc.powerBusy
              hasCursor: root.currentRow === "power"
              foreground: root.foreground
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              onHovered: function(on) { if (on) root.setRowCursor("power") }
              onToggled: svc.togglePower()

              PanelToolTip {
                visible: powerSwitch.containsMouse
                text: root.powerHint
                fontFamily: root.fontFamily
              }
            }

            Column {
              id: heroLabels
              anchors.left: heroIcon.right
              anchors.leftMargin: Style.space(12)
              anchors.right: parent.right
              anchors.rightMargin: powerSwitch.width + Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Text {
                textFormat: Text.PlainText
                text: "squidctl"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
              }

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: (svc.actionStatus !== ""
                      ? svc.actionStatus
                      : (svc.powerBusy && svc.powerOn) || svc.starting
                        ? "Starting · " + svc.modelLabel
                        : svc.running
                          ? "Running · " + svc.modelLabel
                          : "Stopped · " + svc.modelLabel).toUpperCase()
                color: Qt.darker(root.foreground, 1.38)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.0
                elide: Text.ElideRight
              }
            }
          }

          PanelSeparator { foreground: root.foreground }

          // ---- Main Page ----------------------------------------------------
          Column {
            visible: root.page === ""
            width: parent.width
            spacing: Style.space(8)

            // Live Worth-Knowing Info Card
            BorderSurface {
              width: parent.width
              implicitHeight: statsGrid.implicitHeight + Style.space(14)
              color: "transparent"
              borderSpec: Border.controlSpec("normal", root.foreground, Commons.Color.accent)
              radius: Style.cornerRadius

              GridLayout {
                id: statsGrid
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                columns: 2
                columnSpacing: Style.space(12)
                rowSpacing: Style.space(6)

                StatCell {
                  label: "GPU / VRAM"
                  value: root.formatGpuLine()
                }
                StatCell {
                  label: svc.running ? "LAST SPEED" : "CONTEXT"
                  value: svc.running
                         ? (svc.lastTps !== "" ? svc.lastTps : "Idle · ready")
                         : (svc.ctxK + "K · " + (svc.isQwen4 && svc.ssdCache !== "" ? "SSD cache" : "RAM cache"))
                }
                StatCell {
                  label: svc.running ? "DECODE CACHE" : "PRESET"
                  value: svc.running
                         ? (svc.cachedExperts !== "" ? svc.cachedExperts : (svc.freeVram !== "" ? svc.freeVram + " free" : "Loaded"))
                         : svc.activePresetLabel
                }
                StatCell {
                  label: "API PORT"
                  value: ":" + svc.port + (svc.running ? " (online)" : (svc.starting ? " (starting)" : " (offline)"))
                }
              }
            }

            // Restart-to-Apply Callout (only when running & settings changed)
            ActionRow {
              visible: svc.showRestartBanner
              rowId: "restart"
              glyph: ""
              label: "Apply & Restart Server"
              caption: "Settings changed since server started"
              accentHighlight: true
            }

            // Core Quick Settings (drill-down pages)
            Column {
              width: parent.width
              spacing: Style.space(4)

              Repeater {
                model: root.settingRows
                SettingRow {
                  required property var modelData
                  rowId: modelData.id
                  label: modelData.label
                  value: root.labelOf(modelData.id)
                }
              }
            }

            PanelSeparator { foreground: root.foreground }

            // Quick Add-on Toggles
            Column {
              width: parent.width
              spacing: Style.space(4)

              Repeater {
                model: root.toggleRows
                ToggleRow {
                  required property var modelData
                  rowId: "toggle:" + modelData.id
                  label: modelData.label
                  checked: modelData.checked
                }
              }
            }

            PanelSeparator { foreground: root.foreground }

            // Quick Actions
            Column {
              width: parent.width
              spacing: Style.space(4)

              ActionRow {
                rowId: "copyUrl"
                glyph: ""
                label: svc.copied ? "Copied API URL" : "Copy API URL"
                caption: svc.apiUrl
                hint: "C"
              }

              ActionRow {
                rowId: "openApp"
                glyph: ""
                label: "Open SquidCtl"
                caption: "Full settings, SSD cache, custom presets & log"
                hint: "O"
                chevron: true
              }
            }
          }

          // ---- Sub-Page Picker (Model / Preset / Thinking / Speed) ----------
          Column {
            visible: root.page !== ""
            width: parent.width
            spacing: Style.space(4)

            BackRow { width: parent.width }

            Repeater {
              model: root.pageOptions
              OptionRow {
                required property var modelData
                required property int index
                width: parent.width
                option: modelData
                optionIndex: index
              }
            }
          }
        }
      }
    }
  }

  // ---- Reusable Native-Styled Row Components --------------------------------

  component StatCell: ColumnLayout {
    property string label: ""
    property string value: ""
    Layout.fillWidth: true
    spacing: Style.space(1)

    Text {
      textFormat: Text.PlainText
      text: label
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption - 1
      font.bold: true
      font.letterSpacing: 0.8
    }
    Text {
      textFormat: Text.PlainText
      Layout.fillWidth: true
      text: value
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      elide: Text.ElideRight
    }
  }

  component SettingRow: CursorSurface {
    id: settingRow
    property string rowId: ""
    property string label: ""
    property string value: ""

    width: parent ? parent.width : implicitWidth
    hasCursor: root.currentRow === rowId
    foreground: root.foreground
    implicitHeight: settingContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.setRowCursor(settingRow.rowId)
      onClicked: root.openPage(settingRow.rowId, true)
    }

    RowLayout {
      id: settingContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        text: settingRow.label
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }

      Text {
        textFormat: Text.PlainText
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignRight
        text: settingRow.value
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        text: "›"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }
    }
  }

  component ToggleRow: CursorSurface {
    id: toggleRow
    property string rowId: ""
    property string label: ""
    property bool checked: false

    width: parent ? parent.width : implicitWidth
    hasCursor: root.currentRow === rowId
    foreground: root.foreground
    implicitHeight: toggleContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.setRowCursor(toggleRow.rowId)
      onClicked: root.activate(toggleRow.rowId)
    }

    RowLayout {
      id: toggleContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        Layout.fillWidth: true
        text: toggleRow.label
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        text: toggleRow.checked ? "ON" : "OFF"
        color: toggleRow.checked ? Commons.Color.accent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }
    }
  }

  component BackRow: CursorSurface {
    hasCursor: root.cursorActive && root.page !== "" && root.rowIndex < 0
    foreground: root.foreground
    implicitHeight: backContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: { root.cursorActive = true; root.rowIndex = -1 }
      onClicked: root.leavePage(true)
    }

    RowLayout {
      id: backContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        text: "‹"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }

      Text {
        textFormat: Text.PlainText
        Layout.fillWidth: true
        text: root.titleOf(root.page)
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
      }
    }
  }

  component OptionRow: CursorSurface {
    id: optionRow
    property var option: null
    property int optionIndex: 0
    readonly property string optionValue: option ? String(option.value) : ""
    readonly property bool selected: optionValue === root.valueOf(root.page)

    hasCursor: root.cursorActive && root.page !== "" && root.rowIndex === optionIndex
    foreground: root.foreground
    implicitHeight: optionContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: { root.cursorActive = true; root.rowIndex = optionRow.optionIndex }
      onClicked: root.choose(optionRow.optionValue, true)
    }

    RowLayout {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        Layout.preferredWidth: Style.space(14)
        text: optionRow.selected ? "" : ""
        color: Commons.Color.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        Layout.alignment: Qt.AlignVCenter
      }

      ColumnLayout {
        id: optionContent
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          textFormat: Text.PlainText
          Layout.fillWidth: true
          text: optionRow.option ? String(optionRow.option.label) : ""
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: optionRow.selected
          elide: Text.ElideRight
        }

        Text {
          textFormat: Text.PlainText
          Layout.fillWidth: true
          visible: text !== ""
          text: optionRow.option && optionRow.option.caption ? String(optionRow.option.caption) : ""
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }
  }

  component ActionRow: CursorSurface {
    id: actionRow
    property string rowId: ""
    property string glyph: ""
    property string label: ""
    property string caption: ""
    property string hint: ""
    property bool chevron: false
    property bool accentHighlight: false

    width: parent ? parent.width : implicitWidth
    hasCursor: root.currentRow === rowId
    foreground: actionRow.accentHighlight ? Commons.Color.accent : root.foreground
    implicitHeight: actionContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.setRowCursor(actionRow.rowId)
      onClicked: root.activate(actionRow.rowId)
    }

    RowLayout {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        text: actionRow.glyph
        color: actionRow.accentHighlight ? Commons.Color.accent : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.icon
        Layout.alignment: Qt.AlignVCenter
      }

      ColumnLayout {
        id: actionContent
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          textFormat: Text.PlainText
          Layout.fillWidth: true
          text: actionRow.label
          color: actionRow.accentHighlight ? Commons.Color.accent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: actionRow.accentHighlight
          elide: Text.ElideRight
        }

        Text {
          textFormat: Text.PlainText
          Layout.fillWidth: true
          visible: actionRow.caption !== ""
          text: actionRow.caption
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      Text {
        textFormat: Text.PlainText
        visible: actionRow.hint !== ""
        text: actionRow.hint
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        Layout.alignment: Qt.AlignVCenter
      }

      Text {
        textFormat: Text.PlainText
        visible: actionRow.chevron
        text: "›"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        Layout.alignment: Qt.AlignVCenter
      }
    }
  }
}
