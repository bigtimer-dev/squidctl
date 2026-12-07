import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1140
    height: 760
    minimumWidth: 880
    minimumHeight: 600
    visible: true
    title: backend.remoteHost.length > 0 ? ("SquidCtl · " + backend.remoteHost) : "SquidCtl"
    color: "#0e0e10"

    Material.theme: Material.Dark
    Material.accent: theme.accent
    Material.roundedScale: theme.radius

    property bool helpVisible: false
    property bool advancedExpanded: false
    property int activeTab: 0 // 0 = Variables, 1 = Server Log
    property bool confirmQuitOpen: false

    readonly property color surfaceColor: "#16161a"
    readonly property color surfaceAltColor: "#1c1c22"
    readonly property color borderColor: "#282832"
    readonly property color mutedText: "#9a9aa6"
    readonly property int smallRadius: Math.min(4, theme.radius)

    function isTyping() {
        return win.activeFocusItem !== null && (win.activeFocusItem instanceof TextInput)
    }

    function requestQuit() {
        if (backend.dirty && !confirmQuitOpen) {
            confirmQuitOpen = true
        } else {
            Qt.quit()
        }
    }

    onClosing: function(close) {
        if (backend.dirty && !confirmQuitOpen) {
            close.accepted = false
            confirmQuitOpen = true
        }
    }

    Shortcut {
        sequence: "?"
        context: Qt.ApplicationShortcut
        onActivated: if (!win.isTyping()) win.helpVisible = !win.helpVisible
    }
    Shortcut {
        sequence: "Escape"
        context: Qt.ApplicationShortcut
        onActivated: {
            if (win.helpVisible) win.helpVisible = false
            else if (win.confirmQuitOpen) win.confirmQuitOpen = false
        }
    }
    Shortcut {
        sequence: "Q"
        context: Qt.ApplicationShortcut
        onActivated: if (!win.isTyping()) win.requestQuit()
    }
    Shortcut {
        sequences: [StandardKey.Save]
        context: Qt.ApplicationShortcut
        onActivated: backend.save()
    }
    Shortcut {
        sequence: "Ctrl+R"
        context: Qt.ApplicationShortcut
        onActivated: backend.applyAndRestart()
    }
    Shortcut {
        sequence: "Space"
        context: Qt.ApplicationShortcut
        onActivated: if (!win.isTyping() && !win.helpVisible && !win.confirmQuitOpen) backend.applyAndRestart()
    }
    Shortcut {
        sequence: "S"
        context: Qt.ApplicationShortcut
        onActivated: {
            if (win.isTyping()) return
            if (backend.serverState === "running" || backend.serverState === "starting")
                backend.stopServer()
            else
                backend.startServer()
        }
    }
    Shortcut {
        sequence: "L"
        context: Qt.ApplicationShortcut
        onActivated: if (!win.isTyping()) win.activeTab = (win.activeTab === 0 ? 1 : 0)
    }
    Shortcut { sequence: "1"; context: Qt.ApplicationShortcut; onActivated: if (!win.isTyping() && backend.presets.length > 0) backend.applyPreset(backend.presets[0].id) }
    Shortcut { sequence: "2"; context: Qt.ApplicationShortcut; onActivated: if (!win.isTyping() && backend.presets.length > 1) backend.applyPreset(backend.presets[1].id) }
    Shortcut { sequence: "3"; context: Qt.ApplicationShortcut; onActivated: if (!win.isTyping() && backend.presets.length > 2) backend.applyPreset(backend.presets[2].id) }
    Shortcut { sequence: "4"; context: Qt.ApplicationShortcut; onActivated: if (!win.isTyping() && backend.presets.length > 3) backend.applyPreset(backend.presets[3].id) }
    Shortcut { sequence: "5"; context: Qt.ApplicationShortcut; onActivated: if (!win.isTyping() && backend.presets.length > 4) backend.applyPreset(backend.presets[4].id) }

    // Inline chip button that follows theme.accent and theme.radius cleanly.
    component OptionChip: Rectangle {
        id: chip
        property string label: ""
        property bool active: false
        property bool warning: false
        signal clicked()

        implicitHeight: 30
        implicitWidth: Math.max(58, chipText.implicitWidth + 20)
        radius: win.smallRadius
        color: active ? (warning ? "#e05252" : theme.accent)
                      : (chipHover.hovered ? "#25252f" : "#1c1c22")
        border.width: 1
        border.color: active ? (warning ? "#e05252" : theme.accent) : win.borderColor

        Text {
            id: chipText
            anchors.centerIn: parent
            text: chip.label
            font.pixelSize: 12
            font.weight: chip.active ? Font.DemiBold : Font.Normal
            color: chip.active ? (chip.warning ? "white" : theme.accentForeground) : "#e2e2ea"
        }

        HoverHandler { id: chipHover }
        TapHandler { onTapped: chip.clicked() }
    }

    // Compact dark-themed SpinBox so `-`, the value, and `+` are always crisp and never
    // clipped by Material's 56px default touch-target indicators or vertical field padding.
    component CompactSpinBox: SpinBox {
        id: spin
        editable: true
        implicitWidth: 124
        implicitHeight: 32
        font.pixelSize: 12
        font.family: "monospace"
        topPadding: 0
        bottomPadding: 0
        leftPadding: 28
        rightPadding: 28

        background: Rectangle {
            radius: win.smallRadius
            color: spin.enabled ? "#1c1c22" : "#141418"
            border.width: 1
            border.color: spin.activeFocus ? theme.accent
                        : (spin.hovered && spin.enabled ? "#3e3e4e" : win.borderColor)
        }

        contentItem: TextInput {
            text: spin.displayText
            font: spin.font
            color: spin.enabled ? "#f0f0f5" : "#6c6c78"
            selectionColor: theme.accent
            selectedTextColor: theme.accentForeground
            horizontalAlignment: Qt.AlignHCenter
            verticalAlignment: Qt.AlignVCenter
            readOnly: !spin.editable
            validator: spin.validator
            inputMethodHints: Qt.ImhFormattedNumbersOnly
            selectByMouse: true
            clip: true
        }

        down.indicator: Rectangle {
            x: spin.mirrored ? spin.width - width - 1 : 1
            y: 1
            width: 27
            height: spin.height - 2
            radius: Math.max(0, win.smallRadius - 1)
            color: spin.down.pressed ? "#30303e"
                 : (spin.down.hovered && spin.enabled ? "#262632" : "transparent")

            Rectangle {
                anchors.right: spin.mirrored ? undefined : parent.right
                anchors.left: spin.mirrored ? parent.left : undefined
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 4
                anchors.bottomMargin: 4
                width: 1
                color: win.borderColor
            }

            Text {
                anchors.centerIn: parent
                text: "−"
                font.pixelSize: 15
                font.weight: Font.Medium
                color: (spin.enabled && spin.value > spin.from) ? "#e8e8f2" : "#565664"
            }
        }

        up.indicator: Rectangle {
            x: spin.mirrored ? 1 : spin.width - width - 1
            y: 1
            width: 27
            height: spin.height - 2
            radius: Math.max(0, win.smallRadius - 1)
            color: spin.up.pressed ? "#30303e"
                 : (spin.up.hovered && spin.enabled ? "#262632" : "transparent")

            Rectangle {
                anchors.left: spin.mirrored ? undefined : parent.left
                anchors.right: spin.mirrored ? parent.right : undefined
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 4
                anchors.bottomMargin: 4
                width: 1
                color: win.borderColor
            }

            Text {
                anchors.centerIn: parent
                text: "+"
                font.pixelSize: 15
                font.weight: Font.Medium
                color: (spin.enabled && spin.value < spin.to) ? "#e8e8f2" : "#565664"
            }
        }
    }

    // Right-to-left languages mirror the window; Translator sets Qt.application.layoutDirection.
    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            // ── Header Bar ───────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 62
                radius: theme.radius
                color: win.surfaceColor
                border.width: 1
                border.color: win.borderColor

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 10
                    spacing: 8

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 180
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                text: "SquidCtl"
                                color: "#f4f4f8"
                                font.pixelSize: 18
                                font.weight: Font.Bold
                            }

                            Rectangle {
                                visible: backend.remoteHost.length > 0
                                implicitHeight: 22
                                implicitWidth: remoteLabel.implicitWidth + 14
                                radius: win.smallRadius
                                color: "#1c2432"
                                border.width: 1
                                border.color: theme.accent
                                Text {
                                    id: remoteLabel
                                    anchors.centerIn: parent
                                    text: "ssh:" + backend.remoteHost
                                    color: theme.accent
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                }
                            }

                            // Server state pill
                            Rectangle {
                                implicitHeight: 22
                                implicitWidth: stateRow.implicitWidth + 16
                                radius: win.smallRadius
                                color: backend.serverState === "running" ? "#163022"
                                     : (backend.serverState === "starting" || backend.serverState === "stopping") ? "#302814"
                                     : "#23232c"
                                border.width: 1
                                border.color: backend.serverState === "running" ? "#2e7d52"
                                            : (backend.serverState === "starting" || backend.serverState === "stopping") ? "#a37c24"
                                            : win.borderColor

                                RowLayout {
                                    id: stateRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Rectangle {
                                        width: 8
                                        height: 8
                                        radius: 4
                                        color: backend.serverState === "running" ? "#3dd68c"
                                             : (backend.serverState === "starting" || backend.serverState === "stopping") ? "#f0b429"
                                             : "#7a7a88"
                                    }
                                    Text {
                                        text: backend.serverState === "running" ? qsTr("Running")
                                            : backend.serverState === "starting" ? qsTr("Starting…")
                                            : backend.serverState === "stopping" ? qsTr("Stopping…")
                                            : qsTr("Stopped")
                                        color: "#ececf2"
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }

                            Rectangle {
                                visible: backend.dirty
                                implicitHeight: 22
                                implicitWidth: unsavedLabel.implicitWidth + 14
                                radius: win.smallRadius
                                color: "#322414"
                                border.width: 1
                                border.color: "#b07625"
                                Text {
                                    id: unsavedLabel
                                    anchors.centerIn: parent
                                    text: qsTr("Unsaved")
                                    color: "#f5be67"
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                            }
                        }

                        Text {
                            text: backend.runningSummary.length > 0
                                  ? backend.runningSummary
                                  : (backend.isQwen4
                                     ? qsTr("squid-qwen4 · Qwen4-35B-A3B presets & engine variables")
                                     : qsTr("squid5090-8gb presets, checkpoints & engine variables"))
                            color: win.mutedText
                            font.pixelSize: 12
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    Button {
                        text: qsTr("Save")
                        enabled: backend.dirty && !backend.busy
                        flat: true
                        Material.roundedScale: theme.radius
                        onClicked: backend.save()
                    }

                    Button {
                        text: (backend.serverState === "running" || backend.serverState === "starting")
                              ? qsTr("Stop") : qsTr("Start")
                        enabled: !backend.busy
                        Material.roundedScale: theme.radius
                        onClicked: {
                            if (backend.serverState === "running" || backend.serverState === "starting")
                                backend.stopServer()
                            else
                                backend.startServer()
                        }
                    }

                    Button {
                        text: backend.busy ? qsTr("Working…") : qsTr("Apply && Restart")
                        enabled: !backend.busy
                        highlighted: true
                        Material.roundedScale: theme.radius
                        onClicked: backend.applyAndRestart()
                    }

                    ToolButton {
                        text: "?"
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        onClicked: win.helpVisible = !win.helpVisible
                    }
                }
            }

            // ── Main Content Split ───────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 14

                // ── Left Column: Recommendations + Models ────────────────────────
                Flickable {
                    Layout.preferredWidth: Math.min(360, Math.max(280, Math.round(win.width * 0.39)))
                    Layout.minimumWidth: 270
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: leftColumn.implicitHeight + 4
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: leftColumn
                        width: parent.width
                        spacing: 12

                        // Recommendations header
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: qsTr("Recommendations")
                                color: "#f0f0f5"
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                visible: backend.activePreset === "custom"
                                implicitHeight: 20
                                implicitWidth: customTag.implicitWidth + 12
                                radius: win.smallRadius
                                color: "#23232f"
                                border.width: 1
                                border.color: theme.accent
                                Text {
                                    id: customTag
                                    anchors.centerIn: parent
                                    text: qsTr("Custom")
                                    color: theme.accent
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        // Preset cards
                        Repeater {
                            model: backend.presets
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: backend.activePreset === modelData.id

                                Layout.fillWidth: true
                                implicitHeight: presetCol.implicitHeight + 20
                                radius: theme.radius
                                color: selected ? "#1e1e26" : (presetHover.hovered ? "#1a1a20" : win.surfaceColor)
                                border.width: selected ? 2 : 1
                                border.color: selected ? theme.accent : win.borderColor

                                ColumnLayout {
                                    id: presetCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Rectangle {
                                            width: 20
                                            height: 20
                                            radius: win.smallRadius
                                            color: selected ? theme.accent : "#252530"
                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData.shortcut
                                                color: selected ? theme.accentForeground : "#c6c6d4"
                                                font.pixelSize: 11
                                                font.weight: Font.Bold
                                            }
                                        }

                                        Text {
                                            text: modelData.name
                                            color: "#f4f4f8"
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        Rectangle {
                                            implicitHeight: 19
                                            implicitWidth: badgeText.implicitWidth + 10
                                            radius: win.smallRadius
                                            color: selected ? theme.accent : "#252530"
                                            Text {
                                                id: badgeText
                                                anchors.centerIn: parent
                                                text: modelData.badge
                                                color: selected ? theme.accentForeground : "#d4d4df"
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                            }
                                        }
                                    }

                                    Text {
                                        text: modelData.subtitle
                                        color: "#d4d4e0"
                                        font.pixelSize: 12
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: modelData.metrics
                                        color: win.mutedText
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        visible: selected && Boolean(modelData.notes)
                                        text: modelData.notes || ""
                                        color: "#b4b8cc"
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                        Layout.topMargin: 2
                                    }
                                }

                                HoverHandler { id: presetHover }
                                TapHandler { onTapped: backend.applyPreset(modelData.id) }
                            }
                        }

                        // Model section
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 4
                            Text {
                                text: qsTr("Model Checkpoint")
                                color: "#f0f0f5"
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            Item { Layout.fillWidth: true }
                            Button {
                                text: qsTr("Rescan")
                                flat: true
                                implicitHeight: 28
                                font.pixelSize: 11
                                Material.roundedScale: theme.radius
                                onClicked: backend.refreshModels()
                            }
                        }

                        Repeater {
                            model: backend.models
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: backend.model === modelData.id

                                Layout.fillWidth: true
                                implicitHeight: modelCol.implicitHeight + 18
                                radius: theme.radius
                                color: selected ? "#1e1e26" : (modelHover.hovered ? "#1a1a20" : win.surfaceColor)
                                border.width: selected ? 2 : 1
                                border.color: selected ? theme.accent : win.borderColor

                                ColumnLayout {
                                    id: modelCol
                                    anchors.fill: parent
                                    anchors.margins: 9
                                    spacing: 3

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Rectangle {
                                            width: 10
                                            height: 10
                                            radius: 5
                                            color: selected ? theme.accent : "transparent"
                                            border.width: 2
                                            border.color: selected ? theme.accent : "#5a5a68"
                                        }
                                        Text {
                                            text: modelData.label
                                            color: "#f4f4f8"
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Rectangle {
                                            visible: (modelData.engine || "").length > 0
                                            implicitHeight: 18
                                            implicitWidth: engText.implicitWidth + 10
                                            radius: win.smallRadius
                                            color: modelData.engine === "squid-qwen4" ? "#1c2a3a" : "#252530"
                                            border.width: 1
                                            border.color: modelData.engine === "squid-qwen4" ? theme.accent : win.borderColor
                                            Text {
                                                id: engText
                                                anchors.centerIn: parent
                                                text: modelData.engine || ""
                                                color: modelData.engine === "squid-qwen4" ? theme.accent : "#b4b4c4"
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                            }
                                        }
                                    }

                                    Text {
                                        text: modelData.source
                                        color: selected ? theme.accent : "#a8a8b8"
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: modelData.description
                                        color: win.mutedText
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                HoverHandler { id: modelHover }
                                TapHandler { onTapped: backend.model = modelData.id }
                            }
                        }

                        // Model extras: Uncensor & Routing Prior
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: modelExtras.implicitHeight + 20
                            radius: theme.radius
                            color: win.surfaceColor
                            border.width: 1
                            border.color: win.borderColor

                            ColumnLayout {
                                id: modelExtras
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    visible: !backend.isQwen4
                                    Layout.fillWidth: true
                                    ColumnLayout {
                                        spacing: 1
                                        Layout.fillWidth: true
                                        Text {
                                            text: qsTr("Uncensor LoRA Projection")
                                            color: "#ececf2"
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                        }
                                        Text {
                                            text: backend.currentModelHasUncensor
                                                  ? qsTr("Applies AtomicChat rank-1 projection at runtime")
                                                  : qsTr("Not available in this checkpoint folder")
                                            color: win.mutedText
                                            font.pixelSize: 11
                                        }
                                    }
                                    Switch {
                                        checked: backend.uncensor && backend.currentModelHasUncensor
                                        enabled: backend.currentModelHasUncensor
                                        onToggled: backend.uncensor = checked
                                    }
                                }

                                Rectangle { visible: !backend.isQwen4; Layout.fillWidth: true; height: 1; color: win.borderColor }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Text {
                                        text: qsTr("Decode-Cache Routing Prior")
                                        color: "#ececf2"
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }
                                    ComboBox {
                                        Layout.fillWidth: true
                                        model: backend.priors
                                        textRole: "label"
                                        Material.roundedScale: theme.radius
                                        currentIndex: {
                                            for (var i = 0; i < backend.priors.length; ++i) {
                                                if (backend.priors[i].id === backend.prior) return i
                                            }
                                            return 0
                                        }
                                        onActivated: function(idx) {
                                            if (idx >= 0 && idx < backend.priors.length)
                                                backend.prior = backend.priors[idx].id
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Right Column: Variables + Server Log ─────────────────────────
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    // Tab switcher
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        OptionChip {
                            label: qsTr("Variables")
                            active: win.activeTab === 0
                            onClicked: win.activeTab = 0
                        }
                        OptionChip {
                            label: qsTr("Server Log")
                            active: win.activeTab === 1
                            onClicked: {
                                win.activeTab = 1
                                backend.refreshStatus()
                            }
                        }

                        Item { Layout.fillWidth: true }

                        Button {
                            text: qsTr("Reset Defaults")
                            flat: true
                            implicitHeight: 30
                            font.pixelSize: 12
                            Material.roundedScale: theme.radius
                            onClicked: backend.resetDefaults()
                        }
                    }

                    // Tab 0: Variables
                    Flickable {
                        visible: win.activeTab === 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: varsColumn.implicitHeight + 8
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        ColumnLayout {
                            id: varsColumn
                            width: parent.width
                            spacing: 12

                            // ── Section 1 (Qwen4): Context, QSA KV & NVMe PLE ───
                            Rectangle {
                                visible: backend.isQwen4
                                Layout.fillWidth: true
                                implicitHeight: q4KvCol.implicitHeight + 24
                                radius: theme.radius
                                color: win.surfaceColor
                                border.width: 1
                                border.color: win.borderColor

                                ColumnLayout {
                                    id: q4KvCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 12

                                    Text {
                                        text: qsTr("Context, QSA KV Cache & NVMe PLE")
                                        color: "#f4f4f8"
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                    }

                                    // Context Length (CTX)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Context Length (CTX)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("128K fits directly in VRAM Q4 KV (680 MiB) · 256K–1M with BasinQSA"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: "32K"; active: backend.ctx === 32768; onClicked: backend.ctx = 32768 }
                                            OptionChip { label: "64K"; active: backend.ctx === 65536; onClicked: backend.ctx = 65536 }
                                            OptionChip { label: "128K"; active: backend.ctx === 131072; onClicked: backend.ctx = 131072 }
                                            OptionChip { label: "256K"; active: backend.ctx === 262144; onClicked: { backend.ctx = 262144; backend.qwen4Basin = true } }
                                            OptionChip { label: "512K"; active: backend.ctx === 524288; onClicked: { backend.ctx = 524288; backend.qwen4Basin = true } }
                                            CompactSpinBox {
                                                from: 4096
                                                to: 1048576
                                                stepSize: 4096
                                                editable: true
                                                value: backend.ctx
                                                implicitWidth: 136
                                                onValueModified: backend.ctx = value
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // Max Output Tokens (MAX_OUT)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Max Output Tokens (MAX_OUT)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("Default per-reply completion cap (thinking + final response)"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: "8K"; active: backend.maxOut === 8192; onClicked: backend.maxOut = 8192 }
                                            OptionChip { label: "16K"; active: backend.maxOut === 16384; onClicked: backend.maxOut = 16384 }
                                            OptionChip { label: "32K"; active: backend.maxOut === 32768; onClicked: backend.maxOut = 32768 }
                                            OptionChip { label: "64K"; active: backend.maxOut === 65536; onClicked: backend.maxOut = 65536 }
                                            CompactSpinBox {
                                                from: 1024
                                                to: 131072
                                                stepSize: 4096
                                                editable: true
                                                value: backend.maxOut
                                                implicitWidth: 136
                                                onValueModified: backend.maxOut = value
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // QSA KV Precision (QWEN4_KV)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("QSA KV Cache Precision (QWEN4_KV)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("Only 10 QSA layers store KV (30 GDN layers are O(1) FP32) · q4 uses just 680 MiB @ 128K"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: "q4"; active: backend.qwen4Kv === "q4"; onClicked: backend.qwen4Kv = "q4" }
                                            OptionChip { label: "fp8"; active: backend.qwen4Kv === "fp8"; onClicked: backend.qwen4Kv = "fp8" }
                                            OptionChip { label: "bf16"; active: backend.qwen4Kv === "bf16"; onClicked: backend.qwen4Kv = "bf16" }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // BasinQSA Host-Backed KV (QWEN4_BASIN)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("BasinQSA Host-Backed KV (QWEN4_BASIN)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("Keep Off up to 128K for fastest VRAM attention; enable for 256K–1M context"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Switch {
                                            checked: backend.qwen4Basin
                                            onToggled: backend.qwen4Basin = checked
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // NVMe PLE Table (QWEN4_PLE)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("NVMe Per-Layer Embeddings (QWEN4_PLE)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("Streams 19.07 GiB FP8 n-gram table from NVMe (0 VRAM, 16 MiB RAM cache)"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Switch {
                                            checked: backend.qwen4Ple
                                            onToggled: backend.qwen4Ple = checked
                                        }
                                    }
                                }
                            }

                            // ── Section 2 (Qwen4): Reasoning, Quantization & Hybrid MoE ──
                            Rectangle {
                                visible: backend.isQwen4
                                Layout.fillWidth: true
                                implicitHeight: q4MoeCol.implicitHeight + 24
                                radius: theme.radius
                                color: win.surfaceColor
                                border.width: 1
                                border.color: win.borderColor

                                ColumnLayout {
                                    id: q4MoeCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 12

                                    Text {
                                        text: qsTr("Reasoning, Speculation & Hybrid MoE")
                                        color: "#f4f4f8"
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                    }

                                    // Default Reasoning Effort (QWEN4_EFFORT)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Default Reasoning Effort (QWEN4_EFFORT)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("Controls Qwen4 thinking depth (can also be overridden per API request)"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: "xhigh"; active: backend.qwen4Effort === "xhigh"; onClicked: backend.qwen4Effort = "xhigh" }
                                            OptionChip { label: "high"; active: backend.qwen4Effort === "high"; onClicked: backend.qwen4Effort = "high" }
                                            OptionChip { label: "low"; active: backend.qwen4Effort === "low"; onClicked: backend.qwen4Effort = "low" }
                                            OptionChip { label: "off"; active: backend.qwen4Effort === "off"; onClicked: backend.qwen4Effort = "off" }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // Dense Quantization Mode (QWEN4_MODE)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Dense Weight Precision (QWEN4_MODE)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("nvfp4 (1.33 GiB, fastest & max cache) · fp8 (2.22 GiB) · exact BF16"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: "nvfp4"; active: backend.qwen4Mode === "nvfp4"; onClicked: backend.qwen4Mode = "nvfp4" }
                                            OptionChip { label: "fp8"; active: backend.qwen4Mode === "fp8"; onClicked: backend.qwen4Mode = "fp8" }
                                            OptionChip { label: "exact"; active: backend.qwen4Mode === "exact"; onClicked: backend.qwen4Mode = "exact" }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // Expert Placement Strategy (QWEN4_VRAM_LAYERS)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("VRAM Expert Placement (QWEN4_VRAM_LAYERS)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("0 = Global Top-K Bank-A+B (3,129 hot experts w/ host-MoE MTP, dynamic EWMA, recommended) · 1–12 = pin whole layers"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: qsTr("Global Top-K (0)"); active: backend.qwen4VramLayers === 0; onClicked: backend.qwen4VramLayers = 0 }
                                            OptionChip { label: "10L"; active: backend.qwen4VramLayers === 10; onClicked: backend.qwen4VramLayers = 10 }
                                            CompactSpinBox {
                                                from: 0
                                                to: 12
                                                editable: true
                                                value: backend.qwen4VramLayers
                                                implicitWidth: 112
                                                onValueModified: backend.qwen4VramLayers = value
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // DFlash 2 Parallel Block-8 Speculative Decoding (QWEN4_DFLASH2)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text { text: qsTr("DFlash 2 Block-8 Speculation (QWEN4_DFLASH2)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                                Text { text: qsTr("Adaptive {2,7} + lossless Block Verification (142–196 tok/s code/math & 64K, 159 MiB VRAM; supersedes MTP)"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            }
                                            Switch {
                                                checked: backend.qwen4Dflash2
                                                onToggled: backend.qwen4Dflash2 = checked
                                            }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            visible: backend.qwen4Dflash2
                                            OptionChip { label: qsTr("NVFP4 (159M)"); active: backend.qwen4Dflash2Mode === "nvfp4"; onClicked: backend.qwen4Dflash2Mode = "nvfp4" }
                                            OptionChip { label: qsTr("FP8 (271M)"); active: backend.qwen4Dflash2Mode === "fp8"; onClicked: backend.qwen4Dflash2Mode = "fp8" }
                                            OptionChip { label: qsTr("Exact BF16 (526M)"); active: backend.qwen4Dflash2Mode === "exact"; onClicked: backend.qwen4Dflash2Mode = "exact" }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // Native Host-MoE MTP Speculative Decoding (QWEN4_MTP)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Native Host-MoE MTP Speculation (QWEN4_MTP)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("1 = graphed 1-layer MTP (~100 tok/s, +433 MiB host RAM, +0.03 GiB VRAM) · 0 = off"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: qsTr("Off (0)"); active: backend.qwen4Mtp === 0; onClicked: backend.qwen4Mtp = 0 }
                                            OptionChip { label: qsTr("1-Step (1)"); active: backend.qwen4Mtp === 1; onClicked: backend.qwen4Mtp = 1 }
                                            OptionChip { label: "2"; active: backend.qwen4Mtp === 2; onClicked: backend.qwen4Mtp = 2 }
                                            CompactSpinBox {
                                                from: 0
                                                to: 7
                                                editable: true
                                                value: backend.qwen4Mtp
                                                implicitWidth: 112
                                                onValueModified: backend.qwen4Mtp = value
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // Prompt Lookup N-Gram Speculation (QWEN4_LOOKUP)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Prompt Lookup N-Gram Speculation (QWEN4_LOOKUP)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("Zero-VRAM prompt/output n-gram drafts that stack with DFlash 2 & MTP for code edits & tool calls"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Switch {
                                            checked: backend.qwen4Lookup
                                            onToggled: backend.qwen4Lookup = checked
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // Ada sm_89 FP8 Tensor Core Prefill (QWEN4_PREFILL_FP8)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Ada FP8 Tensor Core Prefill (QWEN4_PREFILL_FP8)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("Per-token row-scaled FP8 cuBLASLt prefill (1.20–1.29K tok/s @ 8K–64K, +11–17%, 0 extra VRAM)"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Switch {
                                            checked: backend.qwen4PrefillFp8
                                            onToggled: backend.qwen4PrefillFp8 = checked
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // Optional Cache-Aware MoE-Spec CPU Expert Budget (QWEN4_MOE_SPEC_BUDGET)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Cache-Aware MoE-Spec CPU Budget (QWEN4_MOE_SPEC_BUDGET)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("0 = Exact 0% loss (196 tok/s HE) · 12 = Coding turbo (206 tok/s HE, 83/108 parity) · 8 = Aggressive (229 tok/s, -4.4pp MMLU)"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: qsTr("Exact (0)"); active: backend.qwen4MoeSpecBudget === 0; onClicked: backend.qwen4MoeSpecBudget = 0 }
                                            OptionChip { label: qsTr("Coding (12)"); active: backend.qwen4MoeSpecBudget === 12; onClicked: backend.qwen4MoeSpecBudget = 12 }
                                            OptionChip { label: qsTr("Turbo (8)"); active: backend.qwen4MoeSpecBudget === 8; onClicked: backend.qwen4MoeSpecBudget = 8 }
                                            CompactSpinBox {
                                                from: 0
                                                to: 64
                                                editable: true
                                                value: backend.qwen4MoeSpecBudget
                                                implicitWidth: 112
                                                onValueModified: backend.qwen4MoeSpecBudget = value
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // Loop4-HC v3.0 Recurrent Depth Sidecar (QWEN4_LOOP4HC)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text { text: qsTr("Loop4-HC v3.0 Recurrent Depth (QWEN4_LOOP4HC)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                                Text { text: qsTr("Zero-LoRA Depth-AttnRes loop over L12..27 (0 VRAM when off · +~0.75 GiB VRAM at T=3)"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            }
                                            Switch {
                                                checked: backend.qwen4Loop4hc
                                                onToggled: backend.qwen4Loop4hc = checked
                                            }
                                        }
                                        Flow {
                                            visible: backend.qwen4Loop4hc
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: qsTr("Prompt-Split"); active: backend.qwen4Loop4hcSplit; onClicked: backend.qwen4Loop4hcSplit = true }
                                            OptionChip { label: qsTr("Uniform"); active: !backend.qwen4Loop4hcSplit; onClicked: backend.qwen4Loop4hcSplit = false }
                                            OptionChip { label: "T=2"; active: backend.qwen4Loop4hcPasses === 2; onClicked: backend.qwen4Loop4hcPasses = 2 }
                                            OptionChip { label: "T=3"; active: backend.qwen4Loop4hcPasses === 3; onClicked: backend.qwen4Loop4hcPasses = 3 }
                                            OptionChip { label: "CD 0.00"; active: Math.abs(backend.qwen4Loop4hcCd) < 0.01; onClicked: backend.qwen4Loop4hcCd = 0.0 }
                                            OptionChip { label: "CD 0.15"; active: Math.abs(backend.qwen4Loop4hcCd - 0.15) < 0.01; onClicked: backend.qwen4Loop4hcCd = 0.15 }
                                            OptionChip { label: qsTr("MTP Adapter"); active: backend.qwen4Loop4hcMtpAdapter; onClicked: backend.qwen4Loop4hcMtpAdapter = !backend.qwen4Loop4hcMtpAdapter }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // API Port (PORT)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("API Port (PORT)"); color: "#e8e8f0"; font.pixelSize: 13 }
                                            Text { text: "http://127.0.0.1:" + backend.port + "/v1"; color: win.mutedText; font.pixelSize: 11 }
                                        }
                                        CompactSpinBox {
                                            from: 1024
                                            to: 65535
                                            editable: true
                                            value: backend.port
                                            implicitWidth: 124
                                            onValueModified: backend.port = value
                                        }
                                    }
                                }
                            }

                            // ── Section 3 (Qwen4): Advanced Sampling & Vision ────
                            Rectangle {
                                visible: backend.isQwen4
                                Layout.fillWidth: true
                                implicitHeight: q4AdvCol.implicitHeight + 20
                                radius: theme.radius
                                color: win.surfaceColor
                                border.width: 1
                                border.color: win.borderColor

                                ColumnLayout {
                                    id: q4AdvCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: (win.advancedExpanded ? "▾ " : "▸ ") + qsTr("Advanced Sampling, Speculation, PrefixStore & Vision")
                                            color: "#f0f0f5"
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: qsTr("MTP Vocab, PrefixStore, Vision, Sampling")
                                            color: win.mutedText
                                            font.pixelSize: 11
                                        }
                                        TapHandler { onTapped: win.advancedExpanded = !win.advancedExpanded }
                                    }

                                    GridLayout {
                                        visible: win.advancedExpanded
                                        Layout.fillWidth: true
                                        columns: win.width >= 1060 ? 2 : 1
                                        columnSpacing: 16
                                        rowSpacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "QWEN4_MTP_VOCAB"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 248320; stepSize: 16384; editable: true
                                                enabled: backend.qwen4Mtp > 0
                                                value: backend.qwen4MtpVocab
                                                implicitWidth: 132
                                                Layout.minimumWidth: 132
                                                onValueModified: backend.qwen4MtpVocab = value
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "QWEN4_PREFIX_RAM_MB"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 65536; stepSize: 512; editable: true
                                                value: backend.qwen4PrefixRamMb
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                onValueModified: backend.qwen4PrefixRamMb = value
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.columnSpan: win.width >= 1060 ? 2 : 1
                                            spacing: 8
                                            Text { text: "QWEN4_PREFIX_DIR"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace" }
                                            TextField {
                                                Layout.fillWidth: true
                                                placeholderText: qsTr("Optional persistent .q4kv cache dir (empty = RAM-only)")
                                                text: backend.qwen4PrefixDir
                                                font.pixelSize: 12
                                                font.family: "monospace"
                                                onEditingFinished: backend.qwen4PrefixDir = text
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_VISION"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true }
                                            Switch {
                                                checked: backend.vision
                                                onToggled: backend.vision = checked
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_IMAGE_MAX_TOKENS"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 64; to: 4096; stepSize: 100; editable: true
                                                enabled: backend.vision
                                                value: backend.imageMaxTokens
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                onValueModified: backend.imageMaxTokens = value
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "QWEN4_TEMP"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 200; stepSize: 5; editable: true
                                                value: Math.round(backend.qwen4Temp * 100)
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                textFromValue: function(v) { return (v / 100.0).toFixed(2) }
                                                valueFromText: function(t) { return Math.round(parseFloat(t) * 100) }
                                                onValueModified: backend.qwen4Temp = value / 100.0
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "QWEN4_TOP_P"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 5; to: 100; stepSize: 5; editable: true
                                                value: Math.round(backend.qwen4TopP * 100)
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                textFromValue: function(v) { return (v / 100.0).toFixed(2) }
                                                valueFromText: function(t) { return Math.round(parseFloat(t) * 100) }
                                                onValueModified: backend.qwen4TopP = value / 100.0
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "QWEN4_MIN_P"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 100; stepSize: 1; editable: true
                                                value: Math.round(backend.qwen4MinP * 100)
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                textFromValue: function(v) { return (v / 100.0).toFixed(2) }
                                                valueFromText: function(t) { return Math.round(parseFloat(t) * 100) }
                                                onValueModified: backend.qwen4MinP = value / 100.0
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "QWEN4_TOP_K"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 200; stepSize: 5; editable: true
                                                value: backend.qwen4TopK
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                onValueModified: backend.qwen4TopK = value
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "QWEN4_PRESENCE_PENALTY"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 300; stepSize: 10; editable: true
                                                value: Math.round(backend.qwen4PresencePenalty * 100)
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                textFromValue: function(v) { return (v / 100.0).toFixed(2) }
                                                valueFromText: function(t) { return Math.round(parseFloat(t) * 100) }
                                                onValueModified: backend.qwen4PresencePenalty = value / 100.0
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "QWEN4_MAX_THINK_TOKENS"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: -1; to: 32768; stepSize: 512; editable: true
                                                value: backend.qwen4MaxThinkTokens
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                onValueModified: backend.qwen4MaxThinkTokens = value
                                            }
                                        }

                                        Text {
                                            text: qsTr("0 = auto by effort (2048 low / 12288 high / 24576 xhigh) · -1 = unlimited · presence_penalty=1.0 prevents thinking loops")
                                            color: win.mutedText
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                            Layout.columnSpan: win.width >= 1060 ? 2 : 1
                                        }

                                        Flow {
                                            Layout.fillWidth: true
                                            Layout.columnSpan: win.width >= 1060 ? 2 : 1
                                            spacing: 6
                                            OptionChip {
                                                label: qsTr("Stock / Decompile (T=1.0, k=20, pres=1.0)")
                                                active: Math.abs(backend.qwen4Temp - 1.0) < 0.005 && Math.abs(backend.qwen4TopP - 0.95) < 0.005 && Math.abs(backend.qwen4MinP) < 0.005 && backend.qwen4TopK === 20 && Math.abs(backend.qwen4PresencePenalty - 1.0) < 0.005
                                                onClicked: {
                                                    backend.qwen4Temp = 1.0
                                                    backend.qwen4TopP = 0.95
                                                    backend.qwen4MinP = 0.0
                                                    backend.qwen4TopK = 20
                                                    backend.qwen4PresencePenalty = 1.0
                                                }
                                            }
                                            OptionChip {
                                                label: qsTr("Focused (T=0.7, min_p=0.05, pres=1.0)")
                                                active: Math.abs(backend.qwen4Temp - 0.7) < 0.005 && Math.abs(backend.qwen4TopP - 0.95) < 0.005 && Math.abs(backend.qwen4MinP - 0.05) < 0.005 && backend.qwen4TopK === 20 && Math.abs(backend.qwen4PresencePenalty - 1.0) < 0.005
                                                onClicked: {
                                                    backend.qwen4Temp = 0.7
                                                    backend.qwen4TopP = 0.95
                                                    backend.qwen4MinP = 0.05
                                                    backend.qwen4TopK = 20
                                                    backend.qwen4PresencePenalty = 1.0
                                                }
                                            }
                                            OptionChip {
                                                label: qsTr("Greedy (T=0)")
                                                active: Math.abs(backend.qwen4Temp) < 0.005
                                                onClicked: backend.qwen4Temp = 0.0
                                            }
                                        }
                                    }
                                }
                            }

                            // ── Section 1: Context & KV Cache (squid5090) ────────
                            Rectangle {
                                visible: !backend.isQwen4
                                Layout.fillWidth: true
                                implicitHeight: kvCol.implicitHeight + 24
                                radius: theme.radius
                                color: win.surfaceColor
                                border.width: 1
                                border.color: win.borderColor

                                ColumnLayout {
                                    id: kvCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 12

                                    Text {
                                        text: qsTr("Context & KV Cache")
                                        color: "#f4f4f8"
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                    }

                                    // Context Length (CTX)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Context Length (CTX)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("131072 daily · up to 262144 with BasinKV"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: "32K"; active: backend.ctx === 32768; onClicked: backend.ctx = 32768 }
                                            OptionChip { label: "64K"; active: backend.ctx === 65536; onClicked: backend.ctx = 65536 }
                                            OptionChip { label: "128K"; active: backend.ctx === 131072; onClicked: backend.ctx = 131072 }
                                            OptionChip { label: "256K"; active: backend.ctx === 262144; onClicked: backend.ctx = 262144 }
                                            CompactSpinBox {
                                                from: 4096
                                                to: 262144
                                                stepSize: 4096
                                                editable: true
                                                value: backend.ctx
                                                implicitWidth: 136
                                                onValueModified: backend.ctx = value
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // Max Output Tokens (MAX_OUT)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Max Output Tokens (MAX_OUT)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("Per-reply token cap (thinking + answer) · auto-detected by agents"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: "8K"; active: backend.maxOut === 8192; onClicked: backend.maxOut = 8192 }
                                            OptionChip { label: "16K"; active: backend.maxOut === 16384; onClicked: backend.maxOut = 16384 }
                                            OptionChip { label: "32K"; active: backend.maxOut === 32768; onClicked: backend.maxOut = 32768 }
                                            OptionChip { label: "64K"; active: backend.maxOut === 65536; onClicked: backend.maxOut = 65536 }
                                            CompactSpinBox {
                                                from: 1024
                                                to: 131072
                                                stepSize: 4096
                                                editable: true
                                                value: backend.maxOut
                                                implicitWidth: 136
                                                onValueModified: backend.maxOut = value
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // BasinKV toggle
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("BasinKV Sparse Bulk KV (BASIN)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("Keeps 20/48 expert banks in VRAM and enables 256K context"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Switch {
                                            checked: backend.basin
                                            onToggled: backend.basin = checked
                                        }
                                    }

                                    // Dense Global KV format (when BASIN=0)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        opacity: backend.basin ? 0.45 : 1.0
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Dense Global KV Format (KV)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text {
                                                text: backend.basin
                                                      ? qsTr("Used when BasinKV is turned off")
                                                      : qsTr("wht_q4 has 2x lower NLL drift than plain q4 at 0% overhead")
                                                color: win.mutedText
                                                font.pixelSize: 11
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                            }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: "wht_q4"; active: backend.kv === "wht_q4"; onClicked: backend.kv = "wht_q4" }
                                            OptionChip { label: "q4"; active: backend.kv === "q4"; onClicked: backend.kv = "q4" }
                                            OptionChip { label: "fp8"; active: backend.kv === "fp8"; onClicked: backend.kv = "fp8" }
                                            OptionChip { label: "bf16"; active: backend.kv === "bf16"; onClicked: backend.kv = "bf16" }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // Local SWA KV format (LOCAL_KV)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Local SWA KV Format (LOCAL_KV)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("wht_q4 frees ~147 MiB VRAM and beats fp8 in NLL"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: "wht_q4"; active: backend.localKv === "wht_q4"; onClicked: backend.localKv = "wht_q4" }
                                            OptionChip { label: "bf16"; active: backend.localKv === "bf16"; onClicked: backend.localKv = "bf16" }
                                            OptionChip { label: "fp8"; active: backend.localKv === "fp8"; onClicked: backend.localKv = "fp8" }
                                            OptionChip { label: "q4"; warning: true; active: backend.localKv === "q4"; onClicked: backend.localKv = "q4" }
                                        }
                                        Text {
                                            visible: backend.localKv === "q4"
                                            text: qsTr("Warning: unrotated local q4 causes +0.0302 NLL drift on SWA layers. Use wht_q4 or bf16 instead.")
                                            color: "#f07171"
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    // Bank-B VRAM Decode Cache Slots (N2)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text {
                                                text: qsTr("Bank-B Decode Cache Slots (N2)")
                                                color: "#e8e8f0"
                                                font.pixelSize: 13
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                            }
                                            Text {
                                                text: qsTr("Effective: %1 slots · 96 safe daily, 110 max speed without desktop pressure")
                                                      .arg(backend.effectiveN2)
                                                color: win.mutedText
                                                font.pixelSize: 11
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                            }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip {
                                                label: qsTr("Auto")
                                                active: backend.n2Auto
                                                onClicked: backend.n2Auto = !backend.n2Auto
                                            }
                                            OptionChip {
                                                label: "110"
                                                visible: backend.basin && backend.fast
                                                active: !backend.n2Auto && backend.n2Value === 110
                                                onClicked: {
                                                    backend.n2Auto = false
                                                    backend.n2Value = 110
                                                }
                                            }
                                            CompactSpinBox {
                                                from: 0
                                                to: 256
                                                stepSize: 4
                                                editable: true
                                                enabled: !backend.n2Auto && backend.basin && backend.fast
                                                value: backend.n2Auto ? backend.effectiveN2 : backend.n2Value
                                                implicitWidth: 120
                                                onValueModified: backend.n2Value = value
                                            }
                                        }
                                    }
                                }
                            }

                            // ── Section 2: Hybrid MoE & Server ───────────────────
                            Rectangle {
                                visible: !backend.isQwen4
                                Layout.fillWidth: true
                                implicitHeight: moeCol.implicitHeight + 24
                                radius: theme.radius
                                color: win.surfaceColor
                                border.width: 1
                                border.color: win.borderColor

                                ColumnLayout {
                                    id: moeCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 12

                                    Text {
                                        text: qsTr("Hybrid MoE, Speculative Decoding & Server")
                                        color: "#f4f4f8"
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("CPU + GPU Hybrid MoE (FAST)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("8 AVX-512 CPU threads compute RAM experts (~4x faster than GPU-only)"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Switch {
                                            checked: backend.fast
                                            onToggled: backend.fast = checked
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("DSpark Speculative Drafter (MTP)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("Adaptive {2,4,8} verify (7 with FAST=1, 0 with FAST=0)"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: qsTr("Off (0)"); active: backend.mtp === 0; onClicked: backend.mtp = 0 }
                                            OptionChip { label: qsTr("Max (7)"); active: backend.mtp === 7; onClicked: backend.mtp = 7 }
                                            CompactSpinBox {
                                                from: 0
                                                to: 7
                                                editable: true
                                                value: backend.mtp
                                                implicitWidth: 112
                                                onValueModified: backend.mtp = value
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("Demoted VRAM Experts (DEMOTE)"); color: "#e8e8f0"; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                            Text { text: qsTr("Coldest VRAM experts traded for hot cache slots"); color: win.mutedText; font.pixelSize: 11; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                                        }
                                        CompactSpinBox {
                                            from: 0
                                            to: 600
                                            stepSize: 25
                                            editable: true
                                            enabled: backend.fast
                                            value: backend.demote
                                            implicitWidth: 120
                                            onValueModified: backend.demote = value
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: win.borderColor }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { text: qsTr("API Port (PORT)"); color: "#e8e8f0"; font.pixelSize: 13 }
                                            Text { text: "http://127.0.0.1:" + backend.port + "/v1"; color: win.mutedText; font.pixelSize: 11 }
                                        }
                                        CompactSpinBox {
                                            from: 1024
                                            to: 65535
                                            editable: true
                                            value: backend.port
                                            implicitWidth: 124
                                            onValueModified: backend.port = value
                                        }
                                    }
                                }
                            }

                            // ── Section 3: Advanced Engine Variables ─────────────
                            Rectangle {
                                visible: !backend.isQwen4
                                Layout.fillWidth: true
                                implicitHeight: advCol.implicitHeight + 20
                                radius: theme.radius
                                color: win.surfaceColor
                                border.width: 1
                                border.color: win.borderColor

                                ColumnLayout {
                                    id: advCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: (win.advancedExpanded ? "▾ " : "▸ ") + qsTr("Advanced Engine Variables")
                                            color: "#f0f0f5"
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: qsTr("BasinKV, DraftRing, PrefixStore, Vision, HTTP")
                                            color: win.mutedText
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                            Layout.maximumWidth: 260
                                        }
                                        TapHandler { onTapped: win.advancedExpanded = !win.advancedExpanded }
                                    }

                                    GridLayout {
                                        visible: win.advancedExpanded
                                        Layout.fillWidth: true
                                        columns: win.width >= 1060 ? 2 : 1
                                        columnSpacing: 16
                                        rowSpacing: 10

                                        // SQUID_BASIN_RESIDENT
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_BASIN_RESIDENT"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 512; to: 8192; stepSize: 256; editable: true
                                                enabled: backend.basin
                                                value: backend.basinResident
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                onValueModified: backend.basinResident = value
                                            }
                                        }

                                        // SQUID_BASIN_CAP
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_BASIN_CAP"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 1; to: 8; editable: true
                                                enabled: backend.basin
                                                value: backend.basinCap
                                                implicitWidth: 112
                                                Layout.minimumWidth: 112
                                                onValueModified: backend.basinCap = value
                                            }
                                        }

                                        // SQUID_BASIN_ALPHA (0..100 scaled by 0.01)
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_BASIN_ALPHA"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 100; stepSize: 5; editable: true
                                                enabled: backend.basin
                                                value: Math.round(backend.basinAlpha * 100)
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                textFromValue: function(v) { return (v / 100.0).toFixed(2) }
                                                valueFromText: function(t) { return Math.round(parseFloat(t) * 100) }
                                                onValueModified: backend.basinAlpha = value / 100.0
                                            }
                                        }

                                        // SQUID_BASIN_COFETCH
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_BASIN_COFETCH"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            Switch {
                                                enabled: backend.basin
                                                checked: backend.basinCofetch
                                                onToggled: backend.basinCofetch = checked
                                            }
                                        }

                                        // SQUID_DSPARK_RING
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_DSPARK_RING"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 262144; stepSize: 4096; editable: true
                                                value: backend.dsparkRing
                                                implicitWidth: 132
                                                Layout.minimumWidth: 132
                                                onValueModified: backend.dsparkRing = value
                                            }
                                        }

                                        // SQUID_DRAFT_VOCAB
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Text { text: "SQUID_DRAFT_VOCAB"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            OptionChip { label: "auto"; active: backend.draftVocab === "auto"; onClicked: backend.draftVocab = "auto" }
                                            OptionChip { label: "full"; active: backend.draftVocab === "full"; onClicked: backend.draftVocab = "full" }
                                        }

                                        // SQUID_PREFIX_STORE
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_PREFIX_STORE"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            Switch {
                                                checked: backend.prefixStore
                                                onToggled: backend.prefixStore = checked
                                            }
                                        }

                                        // SQUID_PREFIX_CACHE_RAM_MB
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_PREFIX_CACHE_RAM_MB"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 65536; stepSize: 512; editable: true
                                                enabled: backend.prefixStore
                                                value: backend.prefixCacheRamMb
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                onValueModified: backend.prefixCacheRamMb = value
                                            }
                                        }

                                        // SQUID_PREFIX_CACHE_DISK_MB
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_PREFIX_CACHE_DISK_MB"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 262144; stepSize: 1024; editable: true
                                                enabled: backend.prefixStore
                                                value: backend.prefixCacheDiskMb
                                                implicitWidth: 132
                                                Layout.minimumWidth: 132
                                                onValueModified: backend.prefixCacheDiskMb = value
                                            }
                                        }

                                        // SQUID_VISION
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "QWEN4_MTP_VOCAB"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 248320; stepSize: 16384; editable: true
                                                enabled: backend.qwen4Mtp > 0
                                                value: backend.qwen4MtpVocab
                                                implicitWidth: 132
                                                Layout.minimumWidth: 132
                                                onValueModified: backend.qwen4MtpVocab = value
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "QWEN4_PREFIX_RAM_MB"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 0; to: 65536; stepSize: 512; editable: true
                                                value: backend.qwen4PrefixRamMb
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                onValueModified: backend.qwen4PrefixRamMb = value
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.columnSpan: win.width >= 1060 ? 2 : 1
                                            spacing: 8
                                            Text { text: "QWEN4_PREFIX_DIR"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace" }
                                            TextField {
                                                Layout.fillWidth: true
                                                placeholderText: qsTr("Optional persistent .q4kv cache dir (empty = RAM-only)")
                                                text: backend.qwen4PrefixDir
                                                font.pixelSize: 12
                                                font.family: "monospace"
                                                onEditingFinished: backend.qwen4PrefixDir = text
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_VISION"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true }
                                            Switch {
                                                checked: backend.vision
                                                onToggled: backend.vision = checked
                                            }
                                        }

                                        // SQUID_IMAGE_MAX_TOKENS
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_IMAGE_MAX_TOKENS"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 64; to: 4096; stepSize: 100; editable: true
                                                enabled: backend.vision
                                                value: backend.imageMaxTokens
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                onValueModified: backend.imageMaxTokens = value
                                            }
                                        }

                                        // SQUID_HTTP_RECV_TIMEOUT_S
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_HTTP_RECV_TIMEOUT_S"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 1; to: 3600; stepSize: 5; editable: true
                                                value: backend.httpRecvTimeoutS
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                onValueModified: backend.httpRecvTimeoutS = value
                                            }
                                        }

                                        // SQUID_HTTP_SEND_TIMEOUT_S
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: "SQUID_HTTP_SEND_TIMEOUT_S"; color: "#d6d6e2"; font.pixelSize: 12; font.family: "monospace"; Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight }
                                            CompactSpinBox {
                                                from: 1; to: 3600; stepSize: 5; editable: true
                                                value: backend.httpSendTimeoutS
                                                implicitWidth: 124
                                                Layout.minimumWidth: 124
                                                onValueModified: backend.httpSendTimeoutS = value
                                            }
                                        }
                                    }
                                }
                            }

                            // ── Section 4: Command Preview ───────────────────────
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: cmdCol.implicitHeight + 20
                                radius: theme.radius
                                color: win.surfaceColor
                                border.width: 1
                                border.color: win.borderColor

                                ColumnLayout {
                                    id: cmdCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: qsTr("Effective Launch Command")
                                            color: "#e8e8f0"
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                        }
                                        Item { Layout.fillWidth: true }
                                        Button {
                                            text: qsTr("Copy")
                                            flat: true
                                            implicitHeight: 28
                                            font.pixelSize: 11
                                            Material.roundedScale: theme.radius
                                            onClicked: backend.copyCommand()
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: cmdText.implicitHeight + 16
                                        radius: win.smallRadius
                                        color: "#0b0b0e"
                                        border.width: 1
                                        border.color: win.borderColor

                                        Text {
                                            id: cmdText
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            text: backend.commandPreview
                                            color: "#c8d6e5"
                                            font.family: "monospace"
                                            font.pixelSize: 11
                                            wrapMode: Text.WrapAnywhere
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Tab 1: Server Log
                    Rectangle {
                        visible: win.activeTab === 1
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: theme.radius
                        color: "#0b0b0e"
                        border.width: 1
                        border.color: win.borderColor

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: backend.remoteHost.length > 0
                                        ? qsTr("Live Server Log (%1:~/Work/models/squid-server.log)").arg(backend.remoteHost)
                                        : qsTr("Live Server Log (~/Work/models/squid-server.log)")
                                    color: win.mutedText
                                    font.pixelSize: 12
                                }
                                Item { Layout.fillWidth: true }
                                Button {
                                    text: qsTr("Refresh")
                                    flat: true
                                    implicitHeight: 28
                                    font.pixelSize: 11
                                    Material.roundedScale: theme.radius
                                    onClicked: backend.refreshStatus()
                                }
                            }

                            ScrollView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true

                                TextArea {
                                    readOnly: true
                                    text: backend.serverLog.length > 0 ? backend.serverLog : qsTr("No server log output yet.")
                                    color: "#cfd4df"
                                    font.family: "monospace"
                                    font.pixelSize: 11
                                    wrapMode: TextEdit.WrapAnywhere
                                    background: null
                                }
                            }
                        }
                    }
                }
            }

            // ── Status Bar ───────────────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Text {
                    text: backend.statusMessage.length > 0
                          ? backend.statusMessage
                          : qsTr("Press 1–5 for presets, Space to Apply & Restart, ? for shortcuts")
                    color: backend.hasError ? "#f07171" : win.mutedText
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                Text {
                    text: backend.configPath
                    color: "#6b6b7a"
                    font.family: "monospace"
                    font.pixelSize: 11
                    elide: Text.ElideMiddle
                    Layout.maximumWidth: 320
                }
            }
        }

        // ── Keyboard Shortcuts Help Overlay ──────────────────────────────────────
        Rectangle {
            visible: win.helpVisible
            anchors.fill: parent
            color: "#b0000000"

            TapHandler { onTapped: win.helpVisible = false }

            Rectangle {
                anchors.centerIn: parent
                width: Math.min(460, parent.width - 48)
                height: helpCol.implicitHeight + 36
                radius: theme.radius
                color: win.surfaceColor
                border.width: 1
                border.color: theme.accent

                TapHandler {}

                ColumnLayout {
                    id: helpCol
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 10

                    Text {
                        text: qsTr("Keyboard Shortcuts")
                        color: "#f4f4f8"
                        font.pixelSize: 16
                        font.weight: Font.Bold
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 16
                        rowSpacing: 8

                        Text { text: "1 – 5"; color: theme.accent; font.family: "monospace"; font.pixelSize: 12; font.weight: Font.Bold }
                        Text { text: qsTr("Select recommendation preset"); color: "#e4e4ec"; font.pixelSize: 12 }

                        Text { text: "Space / Ctrl+R"; color: theme.accent; font.family: "monospace"; font.pixelSize: 12; font.weight: Font.Bold }
                        Text { text: qsTr("Save and restart active model engine"); color: "#e4e4ec"; font.pixelSize: 12 }

                        Text { text: "Ctrl+S"; color: theme.accent; font.family: "monospace"; font.pixelSize: 12; font.weight: Font.Bold }
                        Text { text: qsTr("Save config to ~/.config/squidctl/env"); color: "#e4e4ec"; font.pixelSize: 12 }

                        Text { text: "S"; color: theme.accent; font.family: "monospace"; font.pixelSize: 12; font.weight: Font.Bold }
                        Text { text: qsTr("Start or stop active model engine"); color: "#e4e4ec"; font.pixelSize: 12 }

                        Text { text: "L"; color: theme.accent; font.family: "monospace"; font.pixelSize: 12; font.weight: Font.Bold }
                        Text { text: qsTr("Toggle Variables / Server Log view"); color: "#e4e4ec"; font.pixelSize: 12 }

                        Text { text: "?"; color: theme.accent; font.family: "monospace"; font.pixelSize: 12; font.weight: Font.Bold }
                        Text { text: qsTr("Toggle this shortcut overlay"); color: "#e4e4ec"; font.pixelSize: 12 }

                        Text { text: "Q"; color: theme.accent; font.family: "monospace"; font.pixelSize: 12; font.weight: Font.Bold }
                        Text { text: qsTr("Quit SquidCtl"); color: "#e4e4ec"; font.pixelSize: 12 }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Item { Layout.fillWidth: true }
                        Button {
                            text: qsTr("Close")
                            highlighted: true
                            Material.roundedScale: theme.radius
                            onClicked: win.helpVisible = false
                        }
                    }
                }
            }
        }

        // ── Unsaved Changes Confirm Overlay ──────────────────────────────────────
        Rectangle {
            visible: win.confirmQuitOpen
            anchors.fill: parent
            color: "#b0000000"

            Rectangle {
                anchors.centerIn: parent
                width: Math.min(420, parent.width - 48)
                height: quitCol.implicitHeight + 36
                radius: theme.radius
                color: win.surfaceColor
                border.width: 1
                border.color: theme.accent

                ColumnLayout {
                    id: quitCol
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 12

                    Text {
                        text: qsTr("Unsaved Changes")
                        color: "#f4f4f8"
                        font.pixelSize: 16
                        font.weight: Font.Bold
                    }
                    Text {
                        text: qsTr("Your recommendation settings have not been saved to ~/.config/squidctl/env yet.")
                        color: win.mutedText
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Item { Layout.fillWidth: true }
                        Button {
                            text: qsTr("Cancel")
                            flat: true
                            Material.roundedScale: theme.radius
                            onClicked: win.confirmQuitOpen = false
                        }
                        Button {
                            text: qsTr("Discard")
                            Material.roundedScale: theme.radius
                            onClicked: Qt.quit()
                        }
                        Button {
                            text: qsTr("Save && Quit")
                            highlighted: true
                            Material.roundedScale: theme.radius
                            onClicked: {
                                if (backend.save())
                                    Qt.quit()
                                else
                                    win.confirmQuitOpen = false
                            }
                        }
                    }
                }
            }
        }
    }
}
