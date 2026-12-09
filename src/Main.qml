import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Dialogs
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1120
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
    property int activeTab: 0 // 0 = Quick Settings, 1 = Advanced, 2 = Server Log
    property int lastSettingsTab: 0
    property bool confirmQuitOpen: false
    property bool savePresetOpen: false
    property string advFilter: ""
    property bool logAutoScroll: true

    function advMatches(keywords) {
        var q = advFilter.trim().toLowerCase()
        if (q.length === 0) return true
        var hay = keywords.toLowerCase()
        var parts = q.split(/\s+/)
        for (var i = 0; i < parts.length; ++i) {
            if (parts[i].length > 0 && hay.indexOf(parts[i]) === -1)
                return false
        }
        return true
    }

    readonly property color surfaceColor: "#16161a"
    readonly property color surfaceAltColor: "#1c1c22"
    readonly property color borderColor: "#282832"
    readonly property color mutedText: "#9a9aa6"
    readonly property color dimText: "#6e6e7c"
    readonly property int smallRadius: Math.min(4, theme.radius)

    readonly property bool serverActive: backend.serverState === "running" || backend.serverState === "starting"

    function isTyping() {
        return win.activeFocusItem !== null && (win.activeFocusItem instanceof TextInput)
    }

    function formatTokens(n) {
        if (n >= 1024 && n % 1024 === 0)
            return (n / 1024) + "K"
        return String(n)
    }

    function qwen4EffortLabel(effort) {
        if (effort === "off") return qsTr("Off")
        if (effort === "low") return qsTr("Low")
        if (effort === "high") return qsTr("High")
        if (effort === "xhigh") return qsTr("Max")
        return effort
    }

    function qwen4DrafterLabel(d) {
        if (d === "dflash2") return "DFlash 2"
        if (d === "mtp") return "MTP (k=" + backend.qwen4Mtp + ")"
        return qsTr("Off")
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

    FolderDialog {
        id: prefixDirDialog
        title: qsTr("Select SSD Prefix Cache Folder")
        currentFolder: backend.folderUrlForPath(backend.qwen4PrefixDir)
        onAccepted: {
            var picked = backend.localPathFromUrl(selectedFolder)
            if (picked.length > 0)
                backend.qwen4PrefixDir = picked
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
            else if (win.savePresetOpen) win.savePresetOpen = false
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
        onActivated: if (!win.isTyping() && !win.helpVisible && !win.confirmQuitOpen && !win.savePresetOpen) backend.applyAndRestart()
    }
    Shortcut {
        sequence: "S"
        context: Qt.ApplicationShortcut
        onActivated: {
            if (win.isTyping()) return
            if (win.serverActive)
                backend.stopServer()
            else
                backend.startServer()
        }
    }
    Shortcut {
        sequence: "L"
        context: Qt.ApplicationShortcut
        onActivated: {
            if (win.isTyping()) return
            if (win.activeTab === 2) {
                win.activeTab = win.lastSettingsTab
            } else {
                win.lastSettingsTab = win.activeTab
                win.activeTab = 2
                backend.refreshStatus()
            }
        }
    }
    Shortcut { sequence: "1"; context: Qt.ApplicationShortcut; onActivated: if (!win.isTyping() && backend.presets.length > 0) backend.applyPreset(backend.presets[0].id) }
    Shortcut { sequence: "2"; context: Qt.ApplicationShortcut; onActivated: if (!win.isTyping() && backend.presets.length > 1) backend.applyPreset(backend.presets[1].id) }
    Shortcut { sequence: "3"; context: Qt.ApplicationShortcut; onActivated: if (!win.isTyping() && backend.presets.length > 2) backend.applyPreset(backend.presets[2].id) }
    Shortcut { sequence: "4"; context: Qt.ApplicationShortcut; onActivated: if (!win.isTyping() && backend.presets.length > 3) backend.applyPreset(backend.presets[3].id) }
    Shortcut { sequence: "5"; context: Qt.ApplicationShortcut; onActivated: if (!win.isTyping() && backend.presets.length > 4) backend.applyPreset(backend.presets[4].id) }

    // ── Reusable UI Components ───────────────────────────────────────────────────

    // Clickable option chip that strictly enforces `enabled` and supports hover tooltips.
    component OptionChip: Rectangle {
        id: chip
        property string label: ""
        property bool active: false
        property bool warning: false
        property string tip: ""
        signal clicked()

        implicitHeight: 30
        implicitWidth: Math.max(58, chipText.implicitWidth + 20)
        radius: win.smallRadius
        color: !enabled ? "#131318"
             : active ? (warning ? "#d94b4b" : theme.accent)
             : (chipHover.hovered ? "#272733" : "#1c1c23")
        border.width: 1
        border.color: !enabled ? "#20202a"
                    : active ? (warning ? "#d94b4b" : theme.accent)
                    : (chipHover.hovered ? "#424254" : win.borderColor)

        Text {
            id: chipText
            anchors.centerIn: parent
            text: chip.label
            font.pixelSize: 12
            font.weight: chip.active && chip.enabled ? Font.DemiBold : Font.Normal
            color: !chip.enabled ? "#565664"
                 : chip.active ? (chip.warning ? "white" : theme.accentForeground)
                 : "#e4e4ec"
        }

        HoverHandler {
            id: chipHover
            cursorShape: chip.enabled ? Qt.PointingHandCursor : Qt.ForbiddenCursor
        }
        TapHandler {
            enabled: chip.enabled
            onTapped: chip.clicked()
        }
        ToolTip.visible: chipHover.hovered && chip.tip.length > 0
        ToolTip.delay: 350
        ToolTip.text: chip.tip
    }

    // Small status / explanation badge used inline next to titles and in the summary strip.
    component StatusBadge: Rectangle {
        id: badge
        property string label: ""
        property string kind: "muted" // "muted" | "ok" | "warn" | "danger" | "info" | "accent"
        property string tip: ""

        visible: label.length > 0
        implicitHeight: 20
        implicitWidth: badgeTxt.implicitWidth + 12
        radius: win.smallRadius
        color: kind === "ok" ? "#152f22"
             : kind === "warn" ? "#332314"
             : kind === "danger" ? "#38181b"
             : kind === "info" ? "#182538"
             : kind === "accent" ? "#21212e"
             : "#202029"
        border.width: 1
        border.color: kind === "ok" ? "#2c7a50"
                    : kind === "warn" ? "#a86d24"
                    : kind === "danger" ? "#b83b44"
                    : kind === "info" ? "#3b6da8"
                    : kind === "accent" ? theme.accent
                    : win.borderColor

        Text {
            id: badgeTxt
            anchors.centerIn: parent
            text: badge.label
            font.pixelSize: 10
            font.weight: Font.DemiBold
            color: badge.kind === "ok" ? "#5ee3a0"
                 : badge.kind === "warn" ? "#f5be67"
                 : badge.kind === "danger" ? "#ff8890"
                 : badge.kind === "info" ? "#8cc4ff"
                 : badge.kind === "accent" ? theme.accent
                 : "#b4b4c4"
        }

        HoverHandler { id: badgeHover }
        ToolTip.visible: badgeHover.hovered && badge.tip.length > 0
        ToolTip.delay: 300
        ToolTip.text: badge.tip
    }

    // Section card with crisp title & optional subtitle.
    component SectionCard: Rectangle {
        id: card
        property string title: ""
        property string subtitle: ""
        property string badgeText: ""
        property string badgeKind: "muted"
        default property alias content: innerCol.data

        Layout.fillWidth: true
        implicitHeight: outerCol.implicitHeight + 24
        radius: theme.radius
        color: win.surfaceColor
        border.width: 1
        border.color: win.borderColor

        ColumnLayout {
            id: outerCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                visible: card.title.length > 0

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        text: card.title
                        color: "#f4f4f8"
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }
                    StatusBadge {
                        label: card.badgeText
                        kind: card.badgeKind
                    }
                    Item { Layout.fillWidth: true }
                }

                Text {
                    visible: card.subtitle.length > 0
                    text: card.subtitle
                    color: win.mutedText
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }

            ColumnLayout {
                id: innerCol
                Layout.fillWidth: true
                spacing: 11
            }
        }
    }

    // Standard header for an individual setting row: title + optional env tag + status pill + plain description.
    component SettingHeader: ColumnLayout {
        id: sh
        property string title: ""
        property string envVar: ""
        property string description: ""
        property string statusText: ""
        property string statusKind: "muted"
        property bool dimmed: false

        Layout.fillWidth: true
        spacing: 2

        Flow {
            Layout.fillWidth: true
            spacing: 6

            Text {
                text: sh.title
                color: sh.dimmed ? "#848494" : "#ececf4"
                font.pixelSize: 13
                font.weight: Font.Medium
            }
            Text {
                visible: sh.envVar.length > 0
                text: sh.envVar
                color: "#6b6b7e"
                font.family: "monospace"
                font.pixelSize: 11
                topPadding: 2
            }
            StatusBadge {
                label: sh.statusText
                kind: sh.statusKind
            }
        }

        Text {
            visible: sh.description.length > 0
            text: sh.description
            color: sh.dimmed ? "#6c6c7c" : win.mutedText
            font.pixelSize: 11
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }
    }

    component Divider: Rectangle {
        Layout.fillWidth: true
        height: 1
        color: win.borderColor
    }

    // Compact dark-themed SpinBox so `-`, the value, and `+` are always crisp.
    component CompactSpinBox: SpinBox {
        id: spin
        editable: true
        implicitWidth: 124
        implicitHeight: 30
        font.pixelSize: 12
        font.family: "monospace"
        topPadding: 0
        bottomPadding: 0
        leftPadding: 28
        rightPadding: 28

        background: Rectangle {
            radius: win.smallRadius
            color: spin.enabled ? "#1c1c23" : "#131318"
            border.width: 1
            border.color: spin.activeFocus ? theme.accent
                        : (spin.hovered && spin.enabled ? "#424254" : (spin.enabled ? win.borderColor : "#20202a"))
        }

        contentItem: TextInput {
            text: spin.displayText
            font: spin.font
            color: spin.enabled ? "#f0f0f5" : "#5e5e6c"
            selectionColor: theme.accent
            selectedTextColor: theme.accentForeground
            horizontalAlignment: Qt.AlignHCenter
            verticalAlignment: Qt.AlignVCenter
            readOnly: !spin.editable || !spin.enabled
            validator: spin.validator
            inputMethodHints: Qt.ImhFormattedNumbersOnly
            selectByMouse: spin.enabled
            clip: true
        }

        down.indicator: Rectangle {
            x: spin.mirrored ? spin.width - width - 1 : 1
            y: 1
            width: 26
            height: spin.height - 2
            radius: Math.max(0, win.smallRadius - 1)
            color: spin.down.pressed && spin.enabled ? "#30303e"
                 : (spin.down.hovered && spin.enabled ? "#262632" : "transparent")

            Rectangle {
                anchors.right: spin.mirrored ? undefined : parent.right
                anchors.left: spin.mirrored ? parent.left : undefined
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 4
                anchors.bottomMargin: 4
                width: 1
                color: spin.enabled ? win.borderColor : "#20202a"
            }

            Text {
                anchors.centerIn: parent
                text: "−"
                font.pixelSize: 15
                font.weight: Font.Medium
                color: (spin.enabled && spin.value > spin.from) ? "#e8e8f2" : "#4a4a58"
            }
        }

        up.indicator: Rectangle {
            x: spin.mirrored ? 1 : spin.width - width - 1
            y: 1
            width: 26
            height: spin.height - 2
            radius: Math.max(0, win.smallRadius - 1)
            color: spin.up.pressed && spin.enabled ? "#30303e"
                 : (spin.up.hovered && spin.enabled ? "#262632" : "transparent")

            Rectangle {
                anchors.left: spin.mirrored ? undefined : parent.left
                anchors.right: spin.mirrored ? parent.right : undefined
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 4
                anchors.bottomMargin: 4
                width: 1
                color: spin.enabled ? win.borderColor : "#20202a"
            }

            Text {
                anchors.centerIn: parent
                text: "+"
                font.pixelSize: 15
                font.weight: Font.Medium
                color: (spin.enabled && spin.value < spin.to) ? "#e8e8f2" : "#4a4a58"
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
            anchors.margins: 14
            spacing: 12

            // ── Header Bar ───────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 68
                radius: theme.radius
                color: win.surfaceColor
                border.width: 1
                border.color: win.borderColor

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 10
                    spacing: 6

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

                            StatusBadge {
                                visible: backend.remoteHost.length > 0
                                label: "ssh:" + backend.remoteHost
                                kind: "accent"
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

                            StatusBadge {
                                visible: backend.dirty
                                label: qsTr("Unsaved")
                                kind: "warn"
                                tip: qsTr("You have unsaved changes (Ctrl+S to save)")
                            }

                            StatusBadge {
                                visible: backend.needsRestart
                                label: qsTr("Restart Needed")
                                kind: "warn"
                                tip: qsTr("Running server differs on: %1").arg(backend.restartReason)
                            }
                        }

                        // Live telemetry pills when running, or concise ready status when stopped
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                visible: !win.serverActive || (backend.liveFreeVram.length === 0 && backend.liveCachedExperts.length === 0)
                                text: backend.runningSummary.length > 0 && win.serverActive
                                      ? backend.runningSummary
                                      : qsTr("Ready · %1 · %2").arg(backend.currentModelLabel).arg(backend.apiUrl)
                                color: win.mutedText
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            StatusBadge {
                                visible: win.serverActive && backend.liveFreeVram.length > 0
                                label: qsTr("Free VRAM: %1").arg(backend.liveFreeVram)
                                kind: "ok"
                            }
                            StatusBadge {
                                visible: win.serverActive && backend.liveCachedExperts.length > 0
                                label: qsTr("Cache: %1").arg(backend.liveCachedExperts)
                                kind: "info"
                            }
                            StatusBadge {
                                visible: win.serverActive && backend.liveLastDecodeTps.length > 0
                                label: qsTr("Last: %1").arg(backend.liveLastDecodeTps)
                                kind: "accent"
                            }
                            StatusBadge {
                                visible: backend.testResult.length > 0
                                label: backend.testResult
                                kind: backend.testingConnection ? "info" : (backend.testResultOk ? "ok" : "danger")
                            }
                            Item {
                                visible: win.serverActive && (backend.liveFreeVram.length > 0 || backend.liveCachedExperts.length > 0)
                                Layout.fillWidth: true
                            }
                        }
                    }

                    Button {
                        text: qsTr("Copy URL")
                        flat: true
                        implicitHeight: 32
                        font.pixelSize: 11
                        Material.roundedScale: theme.radius
                        ToolTip.visible: hovered
                        ToolTip.delay: 350
                        ToolTip.text: qsTr("Copy OpenAI-compatible API endpoint (%1)").arg(backend.apiUrl)
                        onClicked: backend.copyApiUrl()
                    }

                    Button {
                        text: backend.testingConnection ? qsTr("Testing…") : qsTr("Test")
                        enabled: backend.serverState === "running" && !backend.testingConnection && !backend.busy
                        flat: true
                        implicitHeight: 32
                        font.pixelSize: 11
                        Material.roundedScale: theme.radius
                        ToolTip.visible: hovered
                        ToolTip.delay: 350
                        ToolTip.text: qsTr("Send a quick test request to verify the API responds")
                        onClicked: backend.testConnection()
                    }

                    Button {
                        text: qsTr("Save")
                        enabled: backend.dirty && !backend.busy
                        flat: true
                        Material.roundedScale: theme.radius
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: qsTr("Save settings to disk without restarting the server (Ctrl+S)")
                        onClicked: backend.save()
                    }

                    Button {
                        text: win.serverActive ? qsTr("Stop") : qsTr("Start")
                        enabled: !backend.busy
                        Material.roundedScale: theme.radius
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: win.serverActive ? qsTr("Stop the running model server (S)")
                                                       : qsTr("Start the model server with saved settings (S)")
                        onClicked: {
                            if (win.serverActive)
                                backend.stopServer()
                            else
                                backend.startServer()
                        }
                    }

                    Button {
                        text: backend.busy ? qsTr("Working…")
                            : (win.serverActive ? qsTr("Apply && Restart") : qsTr("Save && Start"))
                        enabled: !backend.busy
                        highlighted: true
                        Material.roundedScale: theme.radius
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: qsTr("Save your changes and launch the server with them (Space / Ctrl+R)")
                        onClicked: backend.applyAndRestart()
                    }

                    ToolButton {
                        text: "?"
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        ToolTip.visible: hovered
                        ToolTip.delay: 400
                        ToolTip.text: qsTr("Keyboard shortcuts (?)")
                        onClicked: win.helpVisible = !win.helpVisible
                    }
                }
            }

            // ── Main Content Split ───────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 14

                // ── Left Sidebar: 1. Model  →  2. Preset ─────────────────────────
                Flickable {
                    Layout.preferredWidth: Math.min(340, Math.max(270, Math.round(win.width * 0.32)))
                    Layout.minimumWidth: 260
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: leftColumn.implicitHeight + 6
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: leftColumn
                        width: parent.width
                        spacing: 10

                        // Step 1: Model
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: qsTr("1. Model")
                                color: "#f0f0f5"
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            Item { Layout.fillWidth: true }
                            Button {
                                text: qsTr("Rescan")
                                flat: true
                                implicitHeight: 26
                                font.pixelSize: 11
                                Material.roundedScale: theme.radius
                                onClicked: backend.refreshModels()
                            }
                        }

                        Repeater {
                            model: backend.modelFamilies
                            delegate: Rectangle {
                                id: familyCard
                                required property var modelData
                                readonly property bool selected: backend.activeModelFamily === modelData.id
                                readonly property var variants: modelData.variants || []
                                readonly property string activeVariantDesc: {
                                    for (var i = 0; i < variants.length; ++i) {
                                        if (variants[i].id === backend.model)
                                            return variants[i].description || ""
                                    }
                                    return ""
                                }

                                Layout.fillWidth: true
                                implicitHeight: familyCol.implicitHeight + 18
                                radius: theme.radius
                                color: selected ? "#1d2029" : (familyHover.hovered ? "#1a1a21" : win.surfaceColor)
                                border.width: selected ? 2 : 1
                                border.color: selected ? theme.accent : win.borderColor

                                ColumnLayout {
                                    id: familyCol
                                    anchors.fill: parent
                                    anchors.margins: 9
                                    spacing: 8

                                    // Clickable model family header
                                    Item {
                                        Layout.fillWidth: true
                                        implicitHeight: familyHeaderCol.implicitHeight

                                        ColumnLayout {
                                            id: familyHeaderCol
                                            anchors.fill: parent
                                            spacing: 3

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Rectangle {
                                                    width: 10
                                                    height: 10
                                                    radius: 5
                                                    color: familyCard.selected ? theme.accent : "transparent"
                                                    border.width: 2
                                                    border.color: familyCard.selected ? theme.accent : "#5a5a68"
                                                }

                                                Text {
                                                    text: familyCard.modelData.name
                                                    color: "#f4f4f8"
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }

                                                StatusBadge {
                                                    visible: familyCard.variants.length > 1
                                                    label: qsTr("%1 variants").arg(familyCard.variants.length)
                                                    kind: familyCard.selected ? "accent" : "muted"
                                                }
                                            }

                                            Text {
                                                text: familyCard.modelData.tagline || ""
                                                color: familyCard.selected ? "#c8c8d8" : win.mutedText
                                                font.pixelSize: 11
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                                Layout.leftMargin: 18
                                            }
                                        }

                                        HoverHandler {
                                            id: familyHover
                                            cursorShape: Qt.PointingHandCursor
                                        }
                                        TapHandler {
                                            onTapped: backend.selectModelFamily(familyCard.modelData.id)
                                        }
                                    }

                                    // Inline variant selector notch (shown only for the selected model)
                                    Rectangle {
                                        visible: familyCard.selected && familyCard.variants.length > 1
                                        Layout.fillWidth: true
                                        implicitHeight: variantNotchCol.implicitHeight + 14
                                        radius: win.smallRadius
                                        color: "#121319"
                                        border.width: 1
                                        border.color: win.borderColor

                                        ColumnLayout {
                                            id: variantNotchCol
                                            anchors.fill: parent
                                            anchors.margins: 7
                                            spacing: 6

                                            Text {
                                                text: qsTr("Variant")
                                                color: win.mutedText
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 5

                                                Repeater {
                                                    model: familyCard.variants
                                                    delegate: OptionChip {
                                                        required property var modelData
                                                        label: modelData.shortLabel || modelData.label
                                                        implicitHeight: 26
                                                        active: backend.model === modelData.id
                                                        tip: modelData.description || ""
                                                        onClicked: backend.model = modelData.id
                                                    }
                                                }
                                            }

                                            Text {
                                                visible: familyCard.activeVariantDesc.length > 0
                                                text: familyCard.activeVariantDesc
                                                color: "#a8aab8"
                                                font.pixelSize: 11
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Step 2: Preset
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 6
                            spacing: 6
                            Text {
                                text: qsTr("2. Preset")
                                color: "#f0f0f5"
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            StatusBadge {
                                visible: backend.activePreset === "custom"
                                label: qsTr("Custom")
                                kind: "accent"
                            }
                            Item { Layout.fillWidth: true }
                            Button {
                                text: qsTr("+ Save")
                                flat: true
                                implicitHeight: 26
                                font.pixelSize: 11
                                Material.roundedScale: theme.radius
                                ToolTip.visible: hovered
                                ToolTip.delay: 350
                                ToolTip.text: qsTr("Save current settings as a reusable custom preset")
                                onClicked: {
                                    presetNameInput.text = ""
                                    win.savePresetOpen = true
                                    presetNameInput.forceActiveFocus()
                                }
                            }
                        }

                        Repeater {
                            model: backend.presets
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: backend.activePreset === modelData.id

                                Layout.fillWidth: true
                                implicitHeight: presetCol.implicitHeight + 16
                                radius: theme.radius
                                color: selected ? "#1d2029" : (presetHover.hovered ? "#1a1a21" : win.surfaceColor)
                                border.width: selected ? 2 : 1
                                border.color: selected ? theme.accent : win.borderColor

                                ColumnLayout {
                                    id: presetCol
                                    anchors.fill: parent
                                    anchors.margins: 8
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

                                        StatusBadge {
                                            label: modelData.badge
                                            kind: selected ? "accent" : "muted"
                                        }
                                    }

                                    Text {
                                        text: modelData.subtitle
                                        color: "#d4d4e2"
                                        font.pixelSize: 11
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
                                }

                                HoverHandler {
                                    id: presetHover
                                    cursorShape: Qt.PointingHandCursor
                                }
                                TapHandler { onTapped: backend.applyPreset(modelData.id) }
                            }
                        }

                        // Saved Custom User Presets
                        Repeater {
                            model: backend.userPresets
                            delegate: Rectangle {
                                id: userPresetCard
                                required property var modelData
                                readonly property bool selected: backend.activePreset === modelData.id

                                Layout.fillWidth: true
                                implicitHeight: upCol.implicitHeight + 16
                                radius: theme.radius
                                color: selected ? "#1d2029" : (upHover.hovered ? "#1a1a21" : win.surfaceColor)
                                border.width: selected ? 2 : 1
                                border.color: selected ? theme.accent : win.borderColor

                                ColumnLayout {
                                    id: upCol
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Text {
                                            text: userPresetCard.modelData.name
                                            color: "#f4f4f8"
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        StatusBadge {
                                            label: qsTr("Saved")
                                            kind: userPresetCard.selected ? "accent" : "info"
                                        }

                                        Rectangle {
                                            width: 20
                                            height: 20
                                            radius: win.smallRadius
                                            color: delHover.hovered ? "#3a1e22" : "transparent"
                                            Text {
                                                anchors.centerIn: parent
                                                text: "×"
                                                color: delHover.hovered ? "#ff8890" : win.mutedText
                                                font.pixelSize: 13
                                                font.weight: Font.Bold
                                            }
                                            HoverHandler {
                                                id: delHover
                                                cursorShape: Qt.PointingHandCursor
                                            }
                                            TapHandler {
                                                onTapped: backend.deleteUserPreset(userPresetCard.modelData.id)
                                            }
                                            ToolTip.visible: delHover.hovered
                                            ToolTip.text: qsTr("Delete saved preset")
                                        }
                                    }

                                    Text {
                                        text: userPresetCard.modelData.summary || ""
                                        color: win.mutedText
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                HoverHandler {
                                    id: upHover
                                    cursorShape: Qt.PointingHandCursor
                                }
                                TapHandler {
                                    onTapped: backend.applyPreset(userPresetCard.modelData.id)
                                }
                            }
                        }
                    }
                }

                // ── Right Panel: Summary + Warnings + 3 Clean Tabs ──────────────
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    // Tab Bar
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        OptionChip {
                            label: qsTr("Quick Settings")
                            active: win.activeTab === 0
                            onClicked: {
                                win.activeTab = 0
                                win.lastSettingsTab = 0
                            }
                        }
                        OptionChip {
                            label: qsTr("Advanced")
                            active: win.activeTab === 1
                            onClicked: {
                                win.activeTab = 1
                                win.lastSettingsTab = 1
                            }
                        }
                        OptionChip {
                            label: qsTr("Server Log")
                            active: win.activeTab === 2
                            onClicked: {
                                win.activeTab = 2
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

                    // Live Plain-English Summary of Current Configuration
                    Rectangle {
                        visible: win.activeTab !== 2
                        Layout.fillWidth: true
                        implicitHeight: summaryCol.implicitHeight + 16
                        radius: theme.radius
                        color: "#14161c"
                        border.width: 1
                        border.color: (backend.dirty || backend.needsRestart) ? "#8a5f22"
                                    : (backend.vramFitLevel === "oom" ? "#b83b44" : win.borderColor)

                        ColumnLayout {
                            id: summaryCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Text {
                                    text: qsTr("Active Setup:")
                                    color: win.mutedText
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    topPadding: 3
                                }

                                StatusBadge {
                                    label: backend.currentModelLabel
                                    kind: "accent"
                                }
                                StatusBadge {
                                    label: qsTr("%1 ctx").arg(win.formatTokens(backend.ctx))
                                    kind: "muted"
                                }

                                // 8 GB VRAM Fit Gauge
                                StatusBadge {
                                    label: backend.vramFitLabel
                                    kind: backend.vramFitLevel === "oom" ? "danger"
                                        : (backend.vramFitLevel === "tight" ? "warn" : "ok")
                                    tip: backend.vramFitDetail
                                }

                                // Qwen4 summary tags
                                StatusBadge {
                                    visible: backend.isQwen4
                                    label: qsTr("Thinking: %1").arg(win.qwen4EffortLabel(backend.qwen4Effort))
                                    kind: backend.qwen4Effort === "off" ? "muted" : "info"
                                }
                                StatusBadge {
                                    visible: backend.isQwen4
                                    label: qsTr("Speed: %1").arg(win.qwen4DrafterLabel(backend.effectiveQwen4Drafter))
                                    kind: backend.effectiveQwen4Drafter === "off" ? "muted" : "ok"
                                }
                                StatusBadge {
                                    visible: backend.isQwen4 && backend.qwen4Basin
                                    label: "BasinQSA"
                                    kind: "info"
                                }
                                StatusBadge {
                                    visible: backend.isQwen4 && backend.qwen4PiLora && backend.hasPiLora
                                    label: "Pi LoRA"
                                    kind: "ok"
                                }
                                StatusBadge {
                                    visible: backend.isQwen4 && backend.qwen4Loop4hc && backend.hasLoop4hc
                                    label: qsTr("Loop4-HC (T=%1)").arg(backend.qwen4Loop4hcPasses)
                                    kind: "info"
                                }
                                StatusBadge {
                                    visible: backend.isQwen4 && backend.qwen4PrefixDir.length > 0
                                    label: qsTr("SSD Cache")
                                    kind: "ok"
                                    tip: backend.qwen4PrefixDir
                                }

                                // Squid5090 summary tags
                                StatusBadge {
                                    visible: !backend.isQwen4
                                    label: backend.basin ? "BasinKV" : qsTr("Dense %1").arg(backend.kv)
                                    kind: "info"
                                }
                                StatusBadge {
                                    visible: !backend.isQwen4
                                    label: backend.fast ? qsTr("Hybrid CPU+GPU") : qsTr("GPU-Only")
                                    kind: backend.fast ? "ok" : "muted"
                                }
                                StatusBadge {
                                    visible: !backend.isQwen4 && backend.mtp > 0
                                    label: qsTr("MTP %1").arg(backend.mtp)
                                    kind: "ok"
                                }
                                StatusBadge {
                                    visible: !backend.isQwen4 && backend.uncensor && backend.currentModelHasUncensor
                                    label: qsTr("Uncensor On")
                                    kind: "ok"
                                }

                                StatusBadge {
                                    label: backend.vision ? qsTr("Vision On") : qsTr("Vision Off")
                                    kind: backend.vision ? "ok" : "muted"
                                }
                            }

                            Text {
                                visible: backend.dirty || backend.needsRestart
                                text: backend.dirty
                                      ? (win.serverActive
                                         ? qsTr("Unsaved changes — click Apply & Restart in the top-right to update the running server.")
                                         : qsTr("Unsaved changes — click Save & Start to launch with these settings."))
                                      : qsTr("Running server is still using older settings (%1) — click Apply & Restart to activate.").arg(backend.restartReason)
                                color: "#f5be67"
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // Live Warnings & Conflict Callouts (with one-click fixes)
                    ColumnLayout {
                        visible: win.activeTab !== 2 && backend.configWarnings.length > 0
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: backend.configWarnings
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool isWarn: modelData.severity === "warning"

                                Layout.fillWidth: true
                                implicitHeight: warnRow.implicitHeight + 12
                                radius: win.smallRadius
                                color: isWarn ? "#2c1e14" : "#152233"
                                border.width: 1
                                border.color: isWarn ? "#a86d24" : "#346096"

                                RowLayout {
                                    id: warnRow
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    Text {
                                        text: isWarn ? "⚠" : "ℹ"
                                        color: isWarn ? "#f5be67" : "#8cc4ff"
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                    }

                                    Text {
                                        text: modelData.text
                                        color: isWarn ? "#fbe2b8" : "#d0e6ff"
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }

                                    OptionChip {
                                        visible: (modelData.fixId || "").length > 0
                                        label: modelData.fixLabel || ""
                                        active: true
                                        onClicked: backend.applyQuickFix(modelData.fixId)
                                    }
                                }
                            }
                        }
                    }

                    // ═════════════════════════════════════════════════════════════
                    // TAB 0: QUICK SETTINGS (Everyday controls in plain English)
                    // ═════════════════════════════════════════════════════════════
                    Flickable {
                        visible: win.activeTab === 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: quickCol.implicitHeight + 8
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        ColumnLayout {
                            id: quickCol
                            width: parent.width
                            spacing: 12

                            // ── QWEN4 QUICK SETTINGS ─────────────────────────────

                            SectionCard {
                                visible: backend.isQwen4
                                title: qsTr("Memory & Context")
                                subtitle: qsTr("How much text the model remembers and how long replies can be")

                                // Context Length
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Context Window")
                                        description: qsTr("128K fits directly in GPU memory. 256K–512K uses RAM spillover (BasinQSA).")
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
                                            from: 4096; to: 1048576; stepSize: 4096
                                            value: backend.ctx
                                            implicitWidth: 132
                                            onValueModified: backend.ctx = value
                                        }
                                    }
                                }

                                Divider {}

                                // Max Reply Length
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Max Reply Length")
                                        description: qsTr("Maximum tokens per answer (includes thinking + final reply).")
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: "8K"; active: backend.maxOut === 8192; onClicked: backend.maxOut = 8192 }
                                        OptionChip { label: "16K"; active: backend.maxOut === 16384; onClicked: backend.maxOut = 16384 }
                                        OptionChip { label: "32K"; active: backend.maxOut === 32768; onClicked: backend.maxOut = 32768 }
                                        OptionChip { label: "64K"; active: backend.maxOut === 65536; onClicked: backend.maxOut = 65536 }
                                        CompactSpinBox {
                                            from: 1024; to: 131072; stepSize: 4096
                                            value: backend.maxOut
                                            implicitWidth: 132
                                            onValueModified: backend.maxOut = value
                                        }
                                    }
                                }

                                Divider {}

                                // Long-Context RAM Spillover (BasinQSA)
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Long-Context RAM Spillover (BasinQSA)")
                                        description: qsTr("Keep Off up to 128K for fastest speed. Turn On for 256K–1M sessions.")
                                        statusText: backend.ctx > 131072
                                                    ? (backend.qwen4Basin ? qsTr("Active (required for >128K)") : qsTr("Needed for >128K"))
                                                    : (backend.qwen4Basin ? qsTr("On") : qsTr("Off"))
                                        statusKind: backend.ctx > 131072
                                                    ? (backend.qwen4Basin ? "ok" : "warn")
                                                    : (backend.qwen4Basin ? "info" : "muted")
                                    }
                                    Switch {
                                        checked: backend.qwen4Basin
                                        onToggled: backend.qwen4Basin = checked
                                    }
                                }
                            }

                            SectionCard {
                                visible: backend.isQwen4
                                title: qsTr("Thinking & Response Style")
                                subtitle: qsTr("Control how deeply the model reasons before replying")

                                // Thinking Effort
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Thinking Effort")
                                        description: qsTr("Higher effort improves complex reasoning but takes longer before the answer starts.")
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: qsTr("Off (Instant)"); active: backend.qwen4Effort === "off"; onClicked: backend.qwen4Effort = "off" }
                                        OptionChip { label: qsTr("Low"); active: backend.qwen4Effort === "low"; onClicked: backend.qwen4Effort = "low" }
                                        OptionChip { label: qsTr("High"); active: backend.qwen4Effort === "high"; onClicked: backend.qwen4Effort = "high" }
                                        OptionChip { label: qsTr("Max (xhigh)"); active: backend.qwen4Effort === "xhigh"; onClicked: backend.qwen4Effort = "xhigh" }
                                    }
                                }

                                Divider {}

                                // Thinking Token Cap
                                ColumnLayout {
                                    id: thinkCapBlock
                                    readonly property bool thinkingEnabled: backend.qwen4Effort !== "off"
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Thinking Token Limit")
                                        description: thinkCapBlock.thinkingEnabled
                                                     ? qsTr("Caps runaway thinking loops. Auto uses safe limits (2K low / 12K high / 24K max).")
                                                     : qsTr("Not used while Thinking Effort is set to Off.")
                                        statusText: thinkCapBlock.thinkingEnabled ? "" : qsTr("Inactive — Thinking is Off")
                                        statusKind: "muted"
                                        dimmed: !thinkCapBlock.thinkingEnabled
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip {
                                            label: qsTr("Auto")
                                            enabled: thinkCapBlock.thinkingEnabled
                                            active: backend.qwen4MaxThinkTokens === 0
                                            tip: qsTr("Automatically choose a thinking limit based on effort")
                                            onClicked: backend.qwen4MaxThinkTokens = 0
                                        }
                                        OptionChip {
                                            label: "2K"
                                            enabled: thinkCapBlock.thinkingEnabled
                                            active: backend.qwen4MaxThinkTokens === 2048
                                            onClicked: backend.qwen4MaxThinkTokens = 2048
                                        }
                                        OptionChip {
                                            label: "4K"
                                            enabled: thinkCapBlock.thinkingEnabled
                                            active: backend.qwen4MaxThinkTokens === 4096
                                            onClicked: backend.qwen4MaxThinkTokens = 4096
                                        }
                                        OptionChip {
                                            label: qsTr("Unlimited")
                                            enabled: thinkCapBlock.thinkingEnabled
                                            active: backend.qwen4MaxThinkTokens === -1
                                            onClicked: backend.qwen4MaxThinkTokens = -1
                                        }
                                        CompactSpinBox {
                                            from: -1; to: 32768; stepSize: 512
                                            enabled: thinkCapBlock.thinkingEnabled
                                            value: backend.qwen4MaxThinkTokens
                                            implicitWidth: 120
                                            onValueModified: backend.qwen4MaxThinkTokens = value
                                        }
                                    }
                                }

                                Divider {}

                                // Sampling Style Preset
                                ColumnLayout {
                                    id: responseStyleBlock
                                    readonly property bool isBalanced: Math.abs(backend.qwen4Temp - 1.0) < 0.005 && Math.abs(backend.qwen4TopP - 0.95) < 0.005 && Math.abs(backend.qwen4MinP) < 0.005 && backend.qwen4TopK === 20 && Math.abs(backend.qwen4PresencePenalty - 1.0) < 0.005
                                    readonly property bool isFocused: Math.abs(backend.qwen4Temp - 0.7) < 0.005 && Math.abs(backend.qwen4TopP - 0.95) < 0.005 && Math.abs(backend.qwen4MinP - 0.05) < 0.005 && backend.qwen4TopK === 20 && Math.abs(backend.qwen4PresencePenalty - 1.0) < 0.005
                                    readonly property bool isGreedy: Math.abs(backend.qwen4Temp) < 0.005

                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Response Style")
                                        description: qsTr("Quick sampling presets. Fine-tune temperature, top-p, or penalties in Advanced.")
                                        statusText: (!responseStyleBlock.isBalanced && !responseStyleBlock.isFocused && !responseStyleBlock.isGreedy) ? qsTr("Custom in Advanced") : ""
                                        statusKind: "accent"
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip {
                                            label: qsTr("Balanced (Default)")
                                            active: responseStyleBlock.isBalanced
                                            tip: "T=1.0, top_p=0.95, top_k=20, presence_penalty=1.0"
                                            onClicked: {
                                                backend.qwen4Temp = 1.0
                                                backend.qwen4TopP = 0.95
                                                backend.qwen4MinP = 0.0
                                                backend.qwen4TopK = 20
                                                backend.qwen4PresencePenalty = 1.0
                                            }
                                        }
                                        OptionChip {
                                            label: qsTr("Focused")
                                            active: responseStyleBlock.isFocused
                                            tip: "T=0.7, top_p=0.95, min_p=0.05, top_k=20, presence_penalty=1.0"
                                            onClicked: {
                                                backend.qwen4Temp = 0.7
                                                backend.qwen4TopP = 0.95
                                                backend.qwen4MinP = 0.05
                                                backend.qwen4TopK = 20
                                                backend.qwen4PresencePenalty = 1.0
                                            }
                                        }
                                        OptionChip {
                                            label: qsTr("Deterministic (Greedy)")
                                            active: responseStyleBlock.isGreedy
                                            tip: "T=0.0 (always picks top token)"
                                            onClicked: backend.qwen4Temp = 0.0
                                        }
                                    }
                                }
                            }

                            SectionCard {
                                visible: backend.isQwen4
                                title: qsTr("Speed & Add-ons")
                                subtitle: qsTr("Only compatible and installed features can be activated")

                                // Unified Speed Accelerator (DFlash 2 vs MTP vs Off)
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Speculative Speed Accelerator")
                                        description: backend.qwen4Loop4hc
                                                     ? qsTr("Loop4-HC Deep Reasoning is on, so DFlash 2 is unavailable — choose MTP or Off.")
                                                     : qsTr("Drafts multiple tokens at once for much faster replies with identical quality. Only one accelerator runs at a time.")
                                        statusText: backend.effectiveQwen4Drafter === "dflash2" ? qsTr("Active: DFlash 2")
                                                  : backend.effectiveQwen4Drafter === "mtp" ? (backend.qwen4Loop4hc ? qsTr("Active: MTP (Loop4-HC)") : qsTr("Active: MTP"))
                                                  : qsTr("Off")
                                        statusKind: backend.effectiveQwen4Drafter === "off" ? "muted" : "ok"
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip {
                                            label: qsTr("DFlash 2 (Fastest)")
                                            enabled: backend.hasDflash2 && !backend.qwen4Loop4hc
                                            active: backend.effectiveQwen4Drafter === "dflash2"
                                            tip: !backend.hasDflash2
                                                 ? qsTr("Not installed (missing ~/Work/models/qwen4-35b-a3b-dflash2)")
                                                 : backend.qwen4Loop4hc
                                                   ? qsTr("Cannot be used while Loop4-HC Deep Reasoning is active")
                                                   : qsTr("Parallel block-8 drafter (~142–196 tok/s)")
                                            onClicked: backend.selectQwen4Drafter("dflash2")
                                        }
                                        OptionChip {
                                            label: qsTr("MTP (Built-in)")
                                            active: backend.effectiveQwen4Drafter === "mtp"
                                            tip: qsTr("Built-in 1-layer drafter (~103–111 tok/s at k=2–3, compatible with Loop4-HC)")
                                            onClicked: backend.selectQwen4Drafter("mtp")
                                        }
                                        OptionChip {
                                            label: qsTr("Off")
                                            active: backend.effectiveQwen4Drafter === "off"
                                            tip: qsTr("Disable speculative drafting")
                                            onClicked: backend.selectQwen4Drafter("off")
                                        }
                                    }

                                    // Inline MTP step selector (shown whenever MTP is the active drafter)
                                    Flow {
                                        visible: backend.effectiveQwen4Drafter === "mtp"
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 8
                                        spacing: 6
                                        Text {
                                            text: qsTr("MTP Steps:")
                                            color: win.mutedText
                                            font.pixelSize: 11
                                            topPadding: 6
                                        }
                                        OptionChip {
                                            label: qsTr("1-Step")
                                            implicitHeight: 26
                                            active: backend.qwen4Mtp === 1
                                            tip: qsTr("Conservative 1-step drafting (~96 tok/s)")
                                            onClicked: backend.qwen4Mtp = 1
                                        }
                                        OptionChip {
                                            label: qsTr("2-Step (Balanced)")
                                            implicitHeight: 26
                                            active: backend.qwen4Mtp === 2
                                            tip: qsTr("Best all-around with Dec 7 MTP (~103 tok/s · ~59 tok/s w/ Loop4-HC)")
                                            onClicked: backend.qwen4Mtp = 2
                                        }
                                        OptionChip {
                                            label: qsTr("3-Step (Max)")
                                            implicitHeight: 26
                                            active: backend.qwen4Mtp === 3
                                            tip: qsTr("Fastest peak with Dec 7 MTP (~111 tok/s median, up to 121 tok/s)")
                                            onClicked: backend.qwen4Mtp = 3
                                        }
                                    }
                                }

                                Divider {}

                                // Pi Coding Agent LoRA
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Pi Coding Agent LoRA")
                                        description: backend.hasPiLora
                                                     ? qsTr("Improves terminal & coding agent performance (+0.4 MiB VRAM).")
                                                     : qsTr("Adapter not found in ~/Work/models/qwen4-pi-lora.")
                                        statusText: !backend.hasPiLora ? qsTr("Not installed")
                                                  : (backend.qwen4PiLora ? qsTr("Active") : qsTr("Off"))
                                        statusKind: !backend.hasPiLora ? "warn"
                                                  : (backend.qwen4PiLora ? "ok" : "muted")
                                        dimmed: !backend.hasPiLora
                                    }
                                    Switch {
                                        enabled: backend.hasPiLora
                                        checked: backend.qwen4PiLora && backend.hasPiLora
                                        onToggled: backend.qwen4PiLora = checked
                                    }
                                }

                                Divider {}

                                // Loop4-HC Deep Reasoning
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        SettingHeader {
                                            title: qsTr("Loop4-HC Deep Reasoning")
                                            description: backend.hasLoop4hc
                                                         ? qsTr("Re-runs middle layers for deeper reasoning (+0.75 GB VRAM). Automatically replaces DFlash 2 with MTP.")
                                                         : qsTr("Checkpoint not found in ~/Work/models/loop4hc.")
                                            statusText: !backend.hasLoop4hc ? qsTr("Not installed")
                                                      : (backend.qwen4Loop4hc ? qsTr("Active · uses MTP") : qsTr("Off"))
                                            statusKind: !backend.hasLoop4hc ? "warn"
                                                      : (backend.qwen4Loop4hc ? "info" : "muted")
                                            dimmed: !backend.hasLoop4hc
                                        }
                                        Switch {
                                            enabled: backend.hasLoop4hc
                                            checked: backend.qwen4Loop4hc && backend.hasLoop4hc
                                            onToggled: backend.qwen4Loop4hc = checked
                                        }
                                    }

                                    // Sub-options only shown when Loop4-HC is actually on and installed
                                    Flow {
                                        visible: backend.qwen4Loop4hc && backend.hasLoop4hc
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: qsTr("Prompt-Split"); active: backend.qwen4Loop4hcSplit; onClicked: backend.qwen4Loop4hcSplit = true }
                                        OptionChip { label: qsTr("Uniform"); active: !backend.qwen4Loop4hcSplit; onClicked: backend.qwen4Loop4hcSplit = false }
                                        OptionChip { label: qsTr("2 Passes"); active: backend.qwen4Loop4hcPasses === 2; onClicked: backend.qwen4Loop4hcPasses = 2 }
                                        OptionChip { label: qsTr("3 Passes"); active: backend.qwen4Loop4hcPasses === 3; onClicked: backend.qwen4Loop4hcPasses = 3 }
                                        OptionChip { label: qsTr("CD Off"); active: Math.abs(backend.qwen4Loop4hcCd) < 0.01; onClicked: backend.qwen4Loop4hcCd = 0.0 }
                                        OptionChip { label: "CD 0.15"; active: Math.abs(backend.qwen4Loop4hcCd - 0.15) < 0.01; onClicked: backend.qwen4Loop4hcCd = 0.15 }
                                        OptionChip {
                                            label: qsTr("MTP Adapter")
                                            enabled: backend.hasLoop4hcMtpAdapter && backend.qwen4Mtp > 0
                                            active: backend.qwen4Loop4hcMtpAdapter && backend.hasLoop4hcMtpAdapter && backend.qwen4Mtp > 0
                                            tip: !backend.hasLoop4hcMtpAdapter
                                                 ? qsTr("loop4hc_mtp_adapter.safetensors not installed")
                                                 : backend.qwen4Mtp === 0
                                                   ? qsTr("Enable MTP above to use the Loop4-HC MTP adapter")
                                                   : qsTr("Use the Loop4-HC tuned MTP draft adapter")
                                            onClicked: backend.qwen4Loop4hcMtpAdapter = !backend.qwen4Loop4hcMtpAdapter
                                        }
                                    }
                                }

                                Divider {}

                                // Vision
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Vision (Image Input)")
                                        description: qsTr("Allow sending screenshots and photos to the model.")
                                        statusText: backend.vision ? qsTr("Active") : qsTr("Off")
                                        statusKind: backend.vision ? "ok" : "muted"
                                    }
                                    Switch {
                                        checked: backend.vision
                                        onToggled: backend.vision = checked
                                    }
                                }

                                Divider {}

                                // SSD Prefix Cache (quick access right in Quick Settings)
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("SSD Prefix Cache")
                                        description: backend.qwen4PrefixDir.length > 0
                                                     ? backend.qwen4PrefixDir
                                                     : qsTr("Save warm prompt caches on SSD so multi-turn sessions stay instant after restarts.")
                                        statusText: backend.qwen4PrefixDir.length > 0 ? qsTr("Active (SSD)") : qsTr("RAM-only")
                                        statusKind: backend.qwen4PrefixDir.length > 0 ? "ok" : "muted"
                                    }
                                    OptionChip {
                                        label: backend.qwen4PrefixDir.length > 0 ? qsTr("Change…") : qsTr("Choose Folder…")
                                        enabled: backend.remoteHost.length === 0
                                        active: backend.qwen4PrefixDir.length === 0
                                        tip: backend.remoteHost.length > 0
                                             ? qsTr("Type the remote cache path in Advanced when connected via SSH")
                                             : qsTr("Pick a folder on your SSD for persistent prefix caches")
                                        onClicked: {
                                            prefixDirDialog.currentFolder = backend.folderUrlForPath(backend.qwen4PrefixDir)
                                            prefixDirDialog.open()
                                        }
                                    }
                                    OptionChip {
                                        visible: backend.qwen4PrefixDir.length > 0
                                        label: qsTr("Off")
                                        tip: qsTr("Clear SSD folder and use RAM-only prefix cache")
                                        onClicked: backend.qwen4PrefixDir = ""
                                    }
                                }
                            }

                            // ── SQUID5090 (2-MINI) QUICK SETTINGS ────────────────

                            SectionCard {
                                visible: !backend.isQwen4
                                title: qsTr("Memory & Context")
                                subtitle: qsTr("Choose how much conversation fits and how GPU memory is managed")

                                // Context Length
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Context Window")
                                        description: qsTr("128K is the daily default. 256K requires BasinKV.")
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: "32K"; active: backend.ctx === 32768; onClicked: backend.ctx = 32768 }
                                        OptionChip { label: "64K"; active: backend.ctx === 65536; onClicked: backend.ctx = 65536 }
                                        OptionChip { label: "128K"; active: backend.ctx === 131072; onClicked: backend.ctx = 131072 }
                                        OptionChip { label: "256K"; active: backend.ctx === 262144; onClicked: { backend.ctx = 262144; backend.basin = true } }
                                        CompactSpinBox {
                                            from: 4096; to: 262144; stepSize: 4096
                                            value: backend.ctx
                                            implicitWidth: 132
                                            onValueModified: backend.ctx = value
                                        }
                                    }
                                }

                                Divider {}

                                // Max Reply Length
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Max Reply Length")
                                        description: qsTr("Maximum tokens per reply (thinking + answer).")
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: "8K"; active: backend.maxOut === 8192; onClicked: backend.maxOut = 8192 }
                                        OptionChip { label: "16K"; active: backend.maxOut === 16384; onClicked: backend.maxOut = 16384 }
                                        OptionChip { label: "32K"; active: backend.maxOut === 32768; onClicked: backend.maxOut = 32768 }
                                        OptionChip { label: "64K"; active: backend.maxOut === 65536; onClicked: backend.maxOut = 65536 }
                                        CompactSpinBox {
                                            from: 1024; to: 131072; stepSize: 4096
                                            value: backend.maxOut
                                            implicitWidth: 132
                                            onValueModified: backend.maxOut = value
                                        }
                                    }
                                }

                                Divider {}

                                // Unified KV Memory Mode (BasinKV vs Dense VRAM)
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Global KV Memory Mode")
                                        description: backend.basin
                                                     ? qsTr("BasinKV keeps sparse bulk memory in RAM for best speed and up to 256K context.")
                                                     : qsTr("Dense VRAM stores full uncompressed-pattern KV in GPU memory (choose format below).")
                                        statusText: backend.basin ? qsTr("Active: BasinKV") : qsTr("Active: Dense %1").arg(backend.kv)
                                        statusKind: "ok"
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip {
                                            label: qsTr("BasinKV (Recommended)")
                                            active: backend.basin
                                            onClicked: backend.basin = true
                                        }
                                        OptionChip {
                                            label: qsTr("Dense VRAM")
                                            active: !backend.basin
                                            tip: qsTr("No sparsity; up to 128K context")
                                            onClicked: backend.basin = false
                                        }
                                    }

                                    // Dense KV precision chips ONLY shown when Dense VRAM mode is active!
                                    ColumnLayout {
                                        visible: !backend.basin
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 8
                                        spacing: 6
                                        Text {
                                            text: qsTr("Dense KV Format (wht_q4 is recommended — 2× more accurate than plain q4)")
                                            color: win.mutedText
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            OptionChip { label: "wht_q4"; active: backend.kv === "wht_q4"; onClicked: backend.kv = "wht_q4" }
                                            OptionChip { label: "fp8"; active: backend.kv === "fp8"; onClicked: backend.kv = "fp8" }
                                            OptionChip { label: "bf16"; active: backend.kv === "bf16"; onClicked: backend.kv = "bf16" }
                                            OptionChip { label: "q4"; active: backend.kv === "q4"; onClicked: backend.kv = "q4" }
                                        }
                                    }
                                }

                                Divider {}

                                // Local Window Quality (LOCAL_KV)
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Local Window Quality")
                                        description: qsTr("Precision for recent sliding-window tokens. WHT-Q4 is fast and near-lossless; BF16 is exact.")
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: qsTr("WHT-Q4 (Recommended)"); active: backend.localKv === "wht_q4"; onClicked: backend.localKv = "wht_q4" }
                                        OptionChip { label: qsTr("BF16 (Exact)"); active: backend.localKv === "bf16"; onClicked: backend.localKv = "bf16" }
                                        OptionChip { label: "FP8"; active: backend.localKv === "fp8"; onClicked: backend.localKv = "fp8" }
                                        OptionChip { label: qsTr("Q4 (Avoid)"); warning: true; active: backend.localKv === "q4"; onClicked: backend.localKv = "q4" }
                                    }
                                }
                            }

                            SectionCard {
                                visible: !backend.isQwen4
                                title: qsTr("Performance & Model Features")
                                subtitle: qsTr("Speed optimizations and checkpoint add-ons")

                                // Uncensor LoRA
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Uncensor LoRA Projection")
                                        description: backend.currentModelHasUncensor
                                                     ? qsTr("Applies AtomicChat runtime uncensor projection.")
                                                     : qsTr("This checkpoint folder does not include uncensor.safetensors.")
                                        statusText: !backend.currentModelHasUncensor ? qsTr("Not available for this model")
                                                  : (backend.uncensor ? qsTr("Active") : qsTr("Off"))
                                        statusKind: !backend.currentModelHasUncensor ? "muted"
                                                  : (backend.uncensor ? "ok" : "muted")
                                        dimmed: !backend.currentModelHasUncensor
                                    }
                                    Switch {
                                        enabled: backend.currentModelHasUncensor
                                        checked: backend.uncensor && backend.currentModelHasUncensor
                                        onToggled: backend.uncensor = checked
                                    }
                                }

                                Divider {}

                                // Hybrid Mode (FAST)
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("CPU + GPU Hybrid Mode")
                                        description: qsTr("Uses CPU threads for RAM experts (~4× faster than GPU-only). Recommended On.")
                                        statusText: backend.fast ? qsTr("Active (~80–90 tok/s)") : qsTr("GPU-Only (~12 tok/s)")
                                        statusKind: backend.fast ? "ok" : "warn"
                                    }
                                    Switch {
                                        checked: backend.fast
                                        onToggled: backend.fast = checked
                                    }
                                }

                                Divider {}

                                // Speculative Drafter (MTP)
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Speculative Drafting (MTP)")
                                        description: backend.fast
                                                     ? qsTr("Predicts up to 7 tokens per step for higher generation speed.")
                                                     : qsTr("Keep Off in GPU-only mode — drafting is slower without Hybrid Mode.")
                                        statusText: !backend.fast && backend.mtp > 0 ? qsTr("Slower in GPU-Only mode")
                                                  : (backend.mtp > 0 ? qsTr("Active (%1)").arg(backend.mtp) : qsTr("Off"))
                                        statusKind: !backend.fast && backend.mtp > 0 ? "warn"
                                                  : (backend.mtp > 0 ? "ok" : "muted")
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: qsTr("Off (0)"); active: backend.mtp === 0; onClicked: backend.mtp = 0 }
                                        OptionChip { label: qsTr("Max (7)"); active: backend.mtp === 7; onClicked: backend.mtp = 7 }
                                        CompactSpinBox {
                                            from: 0; to: 7
                                            value: backend.mtp
                                            implicitWidth: 112
                                            onValueModified: backend.mtp = value
                                        }
                                    }
                                }

                                Divider {}

                                // Vision
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Vision (Image Input)")
                                        description: qsTr("Allow sending screenshots and photos to the model.")
                                        statusText: backend.vision ? qsTr("Active") : qsTr("Off")
                                        statusKind: backend.vision ? "ok" : "muted"
                                    }
                                    Switch {
                                        checked: backend.vision
                                        onToggled: backend.vision = checked
                                    }
                                }

                                Divider {}

                                // SSD Prefix Cache (quick access right in Quick Settings)
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("SSD Prefix Cache")
                                        description: backend.qwen4PrefixDir.length > 0
                                                     ? backend.qwen4PrefixDir
                                                     : qsTr("Save warm prompt caches on SSD so multi-turn sessions stay instant after restarts.")
                                        statusText: backend.qwen4PrefixDir.length > 0 ? qsTr("Active (SSD)") : qsTr("RAM-only")
                                        statusKind: backend.qwen4PrefixDir.length > 0 ? "ok" : "muted"
                                    }
                                    OptionChip {
                                        label: backend.qwen4PrefixDir.length > 0 ? qsTr("Change…") : qsTr("Choose Folder…")
                                        enabled: backend.remoteHost.length === 0
                                        active: backend.qwen4PrefixDir.length === 0
                                        tip: backend.remoteHost.length > 0
                                             ? qsTr("Type the remote cache path in Advanced when connected via SSH")
                                             : qsTr("Pick a folder on your SSD for persistent prefix caches")
                                        onClicked: {
                                            prefixDirDialog.currentFolder = backend.folderUrlForPath(backend.qwen4PrefixDir)
                                            prefixDirDialog.open()
                                        }
                                    }
                                    OptionChip {
                                        visible: backend.qwen4PrefixDir.length > 0
                                        label: qsTr("Off")
                                        tip: qsTr("Clear SSD folder and use RAM-only prefix cache")
                                        onClicked: backend.qwen4PrefixDir = ""
                                    }
                                }
                            }
                        }
                    }

                    // ═════════════════════════════════════════════════════════════
                    // TAB 1: ADVANCED (Power-user engine knobs & launch command)
                    // ═════════════════════════════════════════════════════════════
                    Flickable {
                        visible: win.activeTab === 1
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: advTabCol.implicitHeight + 8
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        ColumnLayout {
                            id: advTabCol
                            width: parent.width
                            spacing: 12

                            // Advanced Search / Filter Bar
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                TextField {
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("Search advanced settings… (e.g. ssd, kv, mtp, temp, port, prior)")
                                    text: win.advFilter
                                    font.pixelSize: 12
                                    onTextChanged: win.advFilter = text
                                }
                                OptionChip {
                                    visible: win.advFilter.length > 0
                                    label: qsTr("Clear")
                                    onClicked: win.advFilter = ""
                                }
                            }

                            // ── QWEN4 ADVANCED ───────────────────────────────────

                            SectionCard {
                                id: q4PrecCard
                                visible: backend.isQwen4 && win.advMatches("precision gpu memory dense weight nvfp4 fp8 exact qwen4_mode qsa kv cache q4 bf16 qwen4_kv prefill tensor core qwen4_prefill_fp8 nvme ple embedding qwen4_ple moe spec cpu budget turbo qwen4_moe_spec_budget vram layers expert placement qwen4_vram_layers")
                                title: qsTr("Precision & GPU Memory")
                                subtitle: qsTr("Low-level quantization, KV format, and expert placement")

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Dense Weight Precision")
                                        envVar: "QWEN4_MODE"
                                        description: qsTr("nvfp4 (smallest & fastest) · fp8 (higher precision) · exact (BF16)")
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: "nvfp4"; active: backend.qwen4Mode === "nvfp4"; onClicked: backend.qwen4Mode = "nvfp4" }
                                        OptionChip { label: "fp8"; active: backend.qwen4Mode === "fp8"; onClicked: backend.qwen4Mode = "fp8" }
                                        OptionChip { label: "exact"; active: backend.qwen4Mode === "exact"; onClicked: backend.qwen4Mode = "exact" }
                                    }
                                }

                                Divider {}

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("QSA KV Cache Precision")
                                        envVar: "QWEN4_KV"
                                        description: qsTr("q4 fits 128K in 680 MiB VRAM · fp8 · bf16 (best up to 64K)")
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: "q4"; active: backend.qwen4Kv === "q4"; onClicked: backend.qwen4Kv = "q4" }
                                        OptionChip { label: "fp8"; active: backend.qwen4Kv === "fp8"; onClicked: backend.qwen4Kv = "fp8" }
                                        OptionChip { label: "bf16"; active: backend.qwen4Kv === "bf16"; onClicked: backend.qwen4Kv = "bf16" }
                                    }
                                }

                                Divider {}

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("FP8 Tensor Core Prefill")
                                        envVar: "QWEN4_PREFILL_FP8"
                                        description: qsTr("Faster prompt reading on Ada GPUs with zero extra VRAM.")
                                    }
                                    Switch {
                                        checked: backend.qwen4PrefillFp8
                                        onToggled: backend.qwen4PrefillFp8 = checked
                                    }
                                }

                                Divider {}

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("NVMe Per-Layer Embeddings")
                                        envVar: "QWEN4_PLE"
                                        description: qsTr("Streams the 19 GB embedding table directly from NVMe (0 VRAM). Keep On.")
                                    }
                                    Switch {
                                        checked: backend.qwen4Ple
                                        onToggled: backend.qwen4Ple = checked
                                    }
                                }

                                Divider {}

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("MoE-Spec CPU Expert Budget")
                                        envVar: "QWEN4_MOE_SPEC_BUDGET"
                                        description: qsTr("0 = exact (0% quality loss) · 12 = coding turbo · 8 = aggressive speed")
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: qsTr("Exact (0)"); active: backend.qwen4MoeSpecBudget === 0; onClicked: backend.qwen4MoeSpecBudget = 0 }
                                        OptionChip { label: qsTr("Coding (12)"); active: backend.qwen4MoeSpecBudget === 12; onClicked: backend.qwen4MoeSpecBudget = 12 }
                                        OptionChip { label: qsTr("Turbo (8)"); active: backend.qwen4MoeSpecBudget === 8; onClicked: backend.qwen4MoeSpecBudget = 8 }
                                        CompactSpinBox {
                                            from: 0; to: 64
                                            value: backend.qwen4MoeSpecBudget
                                            implicitWidth: 112
                                            onValueModified: backend.qwen4MoeSpecBudget = value
                                        }
                                    }
                                }

                                Divider {}

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("VRAM Expert Placement")
                                        envVar: "QWEN4_VRAM_LAYERS"
                                        description: qsTr("0 = automatic dynamic Top-K cache (recommended) · 1–12 = pin whole layers")
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: qsTr("Auto Top-K (0)"); active: backend.qwen4VramLayers === 0; onClicked: backend.qwen4VramLayers = 0 }
                                        OptionChip { label: "10L"; active: backend.qwen4VramLayers === 10; onClicked: backend.qwen4VramLayers = 10 }
                                        CompactSpinBox {
                                            from: 0; to: 12
                                            value: backend.qwen4VramLayers
                                            implicitWidth: 112
                                            onValueModified: backend.qwen4VramLayers = value
                                        }
                                    }
                                }
                            }

                            SectionCard {
                                id: q4DraftCard
                                visible: backend.isQwen4 && win.advMatches("drafting caching routing dflash2 precision mode qwen4_dflash2_mode mtp depth steps vocab qwen4_mtp qwen4_mtp_vocab lookup ngram qwen4_lookup prefix ram cache qwen4_prefix_ram_mb ssd disk folder dir qwen4_prefix_dir prior decode cache")
                                title: qsTr("Drafting, Caching & Routing")
                                subtitle: qsTr("Only settings for the active drafter are editable")

                                // DFlash 2 Precision (only active when effectiveQwen4Drafter == dflash2)
                                ColumnLayout {
                                    id: dfAdvBlock
                                    readonly property bool dfActive: backend.effectiveQwen4Drafter === "dflash2"
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("DFlash 2 Draft Precision")
                                        envVar: "QWEN4_DFLASH2_MODE"
                                        description: dfAdvBlock.dfActive
                                                     ? qsTr("Precision of the DFlash 2 block-8 drafter.")
                                                     : qsTr("Switch Speed Accelerator to DFlash 2 in Quick Settings to change this.")
                                        statusText: dfAdvBlock.dfActive ? "" : qsTr("Inactive — DFlash 2 is not active")
                                        statusKind: "muted"
                                        dimmed: !dfAdvBlock.dfActive
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip { label: "NVFP4 (159M)"; enabled: dfAdvBlock.dfActive; active: backend.qwen4Dflash2Mode === "nvfp4"; onClicked: backend.qwen4Dflash2Mode = "nvfp4" }
                                        OptionChip { label: "FP8 (271M)"; enabled: dfAdvBlock.dfActive; active: backend.qwen4Dflash2Mode === "fp8"; onClicked: backend.qwen4Dflash2Mode = "fp8" }
                                        OptionChip { label: "Exact BF16 (526M)"; enabled: dfAdvBlock.dfActive; active: backend.qwen4Dflash2Mode === "exact"; onClicked: backend.qwen4Dflash2Mode = "exact" }
                                    }
                                }

                                Divider {}

                                // MTP Depth & Vocab (only active when effectiveQwen4Drafter == mtp)
                                ColumnLayout {
                                    id: mtpAdvBlock
                                    readonly property bool mtpActive: backend.effectiveQwen4Drafter === "mtp"
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("MTP Draft Depth & Vocab")
                                        envVar: "QWEN4_MTP / QWEN4_MTP_VOCAB"
                                        description: mtpAdvBlock.mtpActive
                                                     ? qsTr("Number of draft steps and pruned vocabulary size for built-in MTP.")
                                                     : (backend.effectiveQwen4Drafter === "dflash2"
                                                        ? qsTr("Not used while DFlash 2 is active.")
                                                        : qsTr("Switch Speed Accelerator to MTP in Quick Settings to enable."))
                                        statusText: mtpAdvBlock.mtpActive ? "" : (backend.effectiveQwen4Drafter === "dflash2" ? qsTr("Inactive — DFlash 2 is active") : qsTr("Inactive — MTP is Off"))
                                        statusKind: "muted"
                                        dimmed: !mtpAdvBlock.mtpActive
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        OptionChip { label: qsTr("1-Step"); enabled: mtpAdvBlock.mtpActive; active: backend.qwen4Mtp === 1; onClicked: backend.qwen4Mtp = 1 }
                                        OptionChip { label: qsTr("2-Step"); enabled: mtpAdvBlock.mtpActive; active: backend.qwen4Mtp === 2; onClicked: backend.qwen4Mtp = 2 }
                                        OptionChip { label: qsTr("3-Step"); enabled: mtpAdvBlock.mtpActive; active: backend.qwen4Mtp === 3; onClicked: backend.qwen4Mtp = 3 }
                                        CompactSpinBox {
                                            from: 1; to: 7
                                            enabled: mtpAdvBlock.mtpActive
                                            value: Math.max(1, backend.qwen4Mtp)
                                            implicitWidth: 108
                                            onValueModified: backend.qwen4Mtp = value
                                        }
                                        CompactSpinBox {
                                            from: 0; to: 248320; stepSize: 16384
                                            enabled: mtpAdvBlock.mtpActive
                                            value: backend.qwen4MtpVocab
                                            implicitWidth: 132
                                            ToolTip.visible: hovered
                                            ToolTip.text: qsTr("MTP draft vocabulary size (QWEN4_MTP_VOCAB)")
                                            onValueModified: backend.qwen4MtpVocab = value
                                        }
                                    }
                                }

                                Divider {}

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Prompt Lookup N-Gram Drafting")
                                        envVar: "QWEN4_LOOKUP"
                                        description: qsTr("Zero-VRAM n-gram matcher that stacks with DFlash 2 & MTP for code edits.")
                                    }
                                    Switch {
                                        checked: backend.qwen4Lookup
                                        onToggled: backend.qwen4Lookup = checked
                                    }
                                }

                                Divider {}

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Prefix Cache RAM (MiB)")
                                        envVar: "QWEN4_PREFIX_RAM_MB"
                                        description: qsTr("Caches repeated prompt prefixes in RAM for instant follow-up turns (0 = off).")
                                    }
                                    CompactSpinBox {
                                        from: 0; to: 65536; stepSize: 512
                                        value: backend.qwen4PrefixRamMb
                                        implicitWidth: 124
                                        onValueModified: backend.qwen4PrefixRamMb = value
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("SSD Prefix Cache Folder")
                                        envVar: "QWEN4_PREFIX_DIR"
                                        description: qsTr("Optional folder on SSD to save warm prompt caches across restarts (empty = RAM-only).")
                                        statusText: backend.qwen4PrefixDir.length > 0 ? qsTr("Active (SSD)") : qsTr("RAM-only")
                                        statusKind: backend.qwen4PrefixDir.length > 0 ? "ok" : "muted"
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        TextField {
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Not set (RAM-only) — click Choose Folder… or type a path")
                                            text: backend.qwen4PrefixDir
                                            font.pixelSize: 12
                                            font.family: "monospace"
                                            onEditingFinished: backend.qwen4PrefixDir = text
                                        }
                                        OptionChip {
                                            label: qsTr("Choose Folder…")
                                            enabled: backend.remoteHost.length === 0
                                            active: true
                                            tip: backend.remoteHost.length > 0
                                                 ? qsTr("Folder picker is available in local mode only — type the remote path directly")
                                                 : qsTr("Open file explorer to pick an SSD cache directory")
                                            onClicked: {
                                                prefixDirDialog.currentFolder = backend.folderUrlForPath(backend.qwen4PrefixDir)
                                                prefixDirDialog.open()
                                            }
                                        }
                                        OptionChip {
                                            visible: backend.qwen4PrefixDir.length > 0
                                            label: qsTr("Clear")
                                            tip: qsTr("Clear SSD cache folder and use RAM-only cache")
                                            onClicked: backend.qwen4PrefixDir = ""
                                        }
                                    }
                                }

                                Divider {}

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Decode-Cache Routing Prior")
                                        envVar: "PRIOR"
                                        description: qsTr("Pre-warms the expert cache on startup. Auto picks the matching prior.")
                                    }
                                    ComboBox {
                                        implicitWidth: 230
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

                            SectionCard {
                                id: q4SampCard
                                visible: backend.isQwen4 && win.advMatches("fine-grained sampling temperature temp qwen4_temp top-p top_p qwen4_top_p min-p min_p qwen4_min_p top-k top_k qwen4_top_k presence penalty qwen4_presence_penalty")
                                title: qsTr("Fine-Grained Sampling")
                                subtitle: qsTr("Default sampling values sent when API clients don't specify their own")

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: win.width >= 1060 ? 2 : 1
                                    columnSpacing: 16
                                    rowSpacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Temperature"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 0; to: 200; stepSize: 5
                                            value: Math.round(backend.qwen4Temp * 100)
                                            textFromValue: function(v) { return (v / 100.0).toFixed(2) }
                                            valueFromText: function(t) { return Math.round(parseFloat(t) * 100) }
                                            onValueModified: backend.qwen4Temp = value / 100.0
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Top-P"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 5; to: 100; stepSize: 5
                                            value: Math.round(backend.qwen4TopP * 100)
                                            textFromValue: function(v) { return (v / 100.0).toFixed(2) }
                                            valueFromText: function(t) { return Math.round(parseFloat(t) * 100) }
                                            onValueModified: backend.qwen4TopP = value / 100.0
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Min-P"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 0; to: 100; stepSize: 1
                                            value: Math.round(backend.qwen4MinP * 100)
                                            textFromValue: function(v) { return (v / 100.0).toFixed(2) }
                                            valueFromText: function(t) { return Math.round(parseFloat(t) * 100) }
                                            onValueModified: backend.qwen4MinP = value / 100.0
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Top-K"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 0; to: 200; stepSize: 5
                                            value: backend.qwen4TopK
                                            onValueModified: backend.qwen4TopK = value
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Presence Penalty"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 0; to: 300; stepSize: 10
                                            value: Math.round(backend.qwen4PresencePenalty * 100)
                                            textFromValue: function(v) { return (v / 100.0).toFixed(2) }
                                            valueFromText: function(t) { return Math.round(parseFloat(t) * 100) }
                                            onValueModified: backend.qwen4PresencePenalty = value / 100.0
                                        }
                                    }
                                }
                            }

                            // ── SQUID5090 (2-MINI) ADVANCED ──────────────────────

                            SectionCard {
                                id: s5CacheCard
                                visible: !backend.isQwen4 && win.advMatches("expert cache placement bank-b decode slots n2 demoted vram experts demote routing prior")
                                title: qsTr("Expert Cache & Placement")
                                subtitle: qsTr("Controls how hot experts are cached in VRAM during Hybrid Mode")

                                // Bank-B Slots (N2)
                                ColumnLayout {
                                    id: n2AdvBlock
                                    readonly property bool n2Active: backend.basin && backend.fast
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SettingHeader {
                                        title: qsTr("Bank-B Decode Cache Slots")
                                        envVar: "N2"
                                        description: n2AdvBlock.n2Active
                                                     ? qsTr("Effective: %1 slots · Auto picks 96 (≤128K) or 80 (256K). 110 is max speed.").arg(backend.effectiveN2)
                                                     : (!backend.fast ? qsTr("Not used in GPU-Only mode (effective: 0).")
                                                                      : qsTr("Not used when BasinKV is off (effective: 0)."))
                                        statusText: n2AdvBlock.n2Active ? qsTr("Active (%1)").arg(backend.effectiveN2)
                                                  : (!backend.fast ? qsTr("Inactive — needs Hybrid Mode") : qsTr("Inactive — needs BasinKV"))
                                        statusKind: n2AdvBlock.n2Active ? "ok" : "muted"
                                        dimmed: !n2AdvBlock.n2Active
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        OptionChip {
                                            label: qsTr("Auto")
                                            enabled: n2AdvBlock.n2Active
                                            active: backend.n2Auto
                                            onClicked: backend.n2Auto = !backend.n2Auto
                                        }
                                        OptionChip {
                                            label: "110"
                                            enabled: n2AdvBlock.n2Active
                                            active: !backend.n2Auto && backend.n2Value === 110
                                            onClicked: {
                                                backend.n2Auto = false
                                                backend.n2Value = 110
                                            }
                                        }
                                        CompactSpinBox {
                                            from: 0; to: 256; stepSize: 4
                                            enabled: n2AdvBlock.n2Active && !backend.n2Auto
                                            value: backend.n2Auto ? backend.effectiveN2 : backend.n2Value
                                            implicitWidth: 120
                                            onValueModified: backend.n2Value = value
                                        }
                                    }
                                }

                                Divider {}

                                // Demoted VRAM Experts
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Demoted VRAM Experts")
                                        envVar: "DEMOTE"
                                        description: backend.fast
                                                     ? qsTr("Coldest VRAM experts moved to CPU to make room for hotter RAM experts.")
                                                     : qsTr("Only used when CPU + GPU Hybrid Mode is on.")
                                        statusText: backend.fast ? "" : qsTr("Inactive — needs Hybrid Mode")
                                        statusKind: "muted"
                                        dimmed: !backend.fast
                                    }
                                    CompactSpinBox {
                                        from: 0; to: 600; stepSize: 25
                                        enabled: backend.fast
                                        value: backend.demote
                                        implicitWidth: 120
                                        onValueModified: backend.demote = value
                                    }
                                }

                                Divider {}

                                // Routing Prior
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Decode-Cache Routing Prior")
                                        envVar: "PRIOR"
                                        description: qsTr("Pre-warms the expert cache on startup. Auto picks the matching prior.")
                                    }
                                    ComboBox {
                                        implicitWidth: 230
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

                            SectionCard {
                                id: s5BasinCard
                                visible: !backend.isQwen4 && win.advMatches("basinkv tuning resident tokens fetch cap decay alpha co-fetch cofetch squid_basin")
                                title: qsTr("BasinKV Tuning")
                                subtitle: backend.basin
                                          ? qsTr("Fine-tune sparse bulk KV eviction and prefetching")
                                          : qsTr("Enable BasinKV in Quick Settings to adjust these values")
                                badgeText: backend.basin ? qsTr("Active") : qsTr("Inactive — BasinKV is Off")
                                badgeKind: backend.basin ? "ok" : "muted"

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: win.width >= 1060 ? 2 : 1
                                    columnSpacing: 16
                                    rowSpacing: 10
                                    opacity: backend.basin ? 1.0 : 0.55

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Resident Tokens"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 512; to: 8192; stepSize: 256
                                            enabled: backend.basin
                                            value: backend.basinResident
                                            onValueModified: backend.basinResident = value
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Fetch Cap"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 1; to: 8
                                            enabled: backend.basin
                                            value: backend.basinCap
                                            onValueModified: backend.basinCap = value
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Decay Alpha"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 0; to: 100; stepSize: 5
                                            enabled: backend.basin
                                            value: Math.round(backend.basinAlpha * 100)
                                            textFromValue: function(v) { return (v / 100.0).toFixed(2) }
                                            valueFromText: function(t) { return Math.round(parseFloat(t) * 100) }
                                            onValueModified: backend.basinAlpha = value / 100.0
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Co-Fetch"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        Switch {
                                            enabled: backend.basin
                                            checked: backend.basinCofetch
                                            onToggled: backend.basinCofetch = checked
                                        }
                                    }
                                }
                            }

                            SectionCard {
                                id: s5DraftCard
                                visible: !backend.isQwen4 && win.advMatches("drafter prefix cache dspark ring draft vocab store ram disk ssd squid_prefix squid_dspark")
                                title: qsTr("Drafter & Prefix Cache")

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: win.width >= 1060 ? 2 : 1
                                    columnSpacing: 16
                                    rowSpacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("DSpark Ring Size"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 0; to: 262144; stepSize: 4096
                                            value: backend.dsparkRing
                                            implicitWidth: 132
                                            onValueModified: backend.dsparkRing = value
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Text { text: qsTr("Draft Vocab"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        OptionChip { label: "auto"; active: backend.draftVocab === "auto"; onClicked: backend.draftVocab = "auto" }
                                        OptionChip { label: "full"; active: backend.draftVocab === "full"; onClicked: backend.draftVocab = "full" }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Prefix Cache Store"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        Switch {
                                            checked: backend.prefixStore
                                            onToggled: backend.prefixStore = checked
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        opacity: backend.prefixStore ? 1.0 : 0.55
                                        Text { text: qsTr("Prefix RAM (MiB)"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 0; to: 65536; stepSize: 512
                                            enabled: backend.prefixStore
                                            value: backend.prefixCacheRamMb
                                            onValueModified: backend.prefixCacheRamMb = value
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        opacity: backend.prefixStore ? 1.0 : 0.55
                                        Text { text: qsTr("Prefix Disk (MiB)"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 0; to: 262144; stepSize: 1024
                                            enabled: backend.prefixStore
                                            value: backend.prefixCacheDiskMb
                                            implicitWidth: 132
                                            onValueModified: backend.prefixCacheDiskMb = value
                                        }
                                    }
                                }
                            }

                            // ── SHARED SERVER, VISION & LAUNCH COMMAND ───────────

                            SectionCard {
                                id: sharedServerCard
                                visible: win.advMatches("vision server image tokens squid_image_max_tokens api port network http receive send timeout")
                                title: qsTr("Vision & Server")

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("Max Tokens per Image")
                                        envVar: "SQUID_IMAGE_MAX_TOKENS"
                                        description: backend.vision
                                                     ? qsTr("Higher values keep more image detail at the cost of context space.")
                                                     : qsTr("Turn Vision on in Quick Settings to configure image detail.")
                                        statusText: backend.vision ? "" : qsTr("Inactive — Vision is Off")
                                        statusKind: "muted"
                                        dimmed: !backend.vision
                                    }
                                    CompactSpinBox {
                                        from: 64; to: 4096; stepSize: 100
                                        enabled: backend.vision
                                        value: backend.imageMaxTokens
                                        onValueModified: backend.imageMaxTokens = value
                                    }
                                }

                                Divider {}

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    SettingHeader {
                                        title: qsTr("API Port")
                                        envVar: "PORT"
                                        description: "http://127.0.0.1:" + backend.port + "/v1"
                                    }
                                    CompactSpinBox {
                                        from: 1024; to: 65535
                                        value: backend.port
                                        onValueModified: backend.port = value
                                    }
                                }

                                Divider { visible: !backend.isQwen4 }

                                GridLayout {
                                    visible: !backend.isQwen4
                                    Layout.fillWidth: true
                                    columns: win.width >= 1060 ? 2 : 1
                                    columnSpacing: 16
                                    rowSpacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("HTTP Receive Timeout (s)"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 1; to: 3600; stepSize: 5
                                            value: backend.httpRecvTimeoutS
                                            onValueModified: backend.httpRecvTimeoutS = value
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("HTTP Send Timeout (s)"); color: "#e0e0ec"; font.pixelSize: 12; Layout.fillWidth: true }
                                        CompactSpinBox {
                                            from: 1; to: 3600; stepSize: 5
                                            value: backend.httpSendTimeoutS
                                            onValueModified: backend.httpSendTimeoutS = value
                                        }
                                    }
                                }
                            }

                            // Launch Command Preview (kept tidy in Advanced)
                            SectionCard {
                                id: cmdPreviewCard
                                visible: win.advMatches("effective launch command cli env run-squid copy bash")
                                title: qsTr("Effective Launch Command")

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        text: qsTr("Exact command equivalent of your current settings")
                                        color: win.mutedText
                                        font.pixelSize: 11
                                        Layout.fillWidth: true
                                    }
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

                            // Empty search state
                            Rectangle {
                                visible: win.advFilter.trim().length > 0
                                         && !q4PrecCard.visible && !q4DraftCard.visible && !q4SampCard.visible
                                         && !s5CacheCard.visible && !s5BasinCard.visible && !s5DraftCard.visible
                                         && !sharedServerCard.visible && !cmdPreviewCard.visible
                                Layout.fillWidth: true
                                implicitHeight: emptySearchRow.implicitHeight + 28
                                radius: theme.radius
                                color: win.surfaceColor
                                border.width: 1
                                border.color: win.borderColor

                                RowLayout {
                                    id: emptySearchRow
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 10
                                    Text {
                                        text: qsTr("No advanced settings match \"%1\".").arg(win.advFilter.trim())
                                        color: win.mutedText
                                        font.pixelSize: 12
                                        Layout.fillWidth: true
                                    }
                                    OptionChip {
                                        label: qsTr("Clear Search")
                                        active: true
                                        onClicked: win.advFilter = ""
                                    }
                                }
                            }
                        }
                    }

                    // ═════════════════════════════════════════════════════════════
                    // TAB 2: SERVER LOG
                    // ═════════════════════════════════════════════════════════════
                    Rectangle {
                        visible: win.activeTab === 2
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
                                spacing: 6
                                Text {
                                    text: backend.remoteHost.length > 0
                                        ? qsTr("Live Server Log (%1:~/Work/models/squid-server.log)").arg(backend.remoteHost)
                                        : qsTr("Live Server Log (~/Work/models/squid-server.log)")
                                    color: win.mutedText
                                    font.pixelSize: 12
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }
                                OptionChip {
                                    label: qsTr("Auto-scroll")
                                    implicitHeight: 26
                                    active: win.logAutoScroll
                                    tip: qsTr("Keep scrolled to the newest log lines")
                                    onClicked: {
                                        win.logAutoScroll = !win.logAutoScroll
                                        if (win.logAutoScroll && logFlick.contentHeight > logFlick.height)
                                            logFlick.contentY = logFlick.contentHeight - logFlick.height
                                    }
                                }
                                Button {
                                    text: qsTr("Copy Log")
                                    enabled: backend.serverLog.length > 0
                                    flat: true
                                    implicitHeight: 28
                                    font.pixelSize: 11
                                    Material.roundedScale: theme.radius
                                    onClicked: backend.copyServerLog()
                                }
                                Button {
                                    text: qsTr("Refresh")
                                    flat: true
                                    implicitHeight: 28
                                    font.pixelSize: 11
                                    Material.roundedScale: theme.radius
                                    onClicked: backend.refreshStatus()
                                }
                            }

                            Flickable {
                                id: logFlick
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                contentWidth: width
                                contentHeight: Math.max(height, logView.implicitHeight + 8)
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds

                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                TextEdit {
                                    id: logView
                                    width: logFlick.width - 8
                                    readOnly: true
                                    selectByMouse: true
                                    textFormat: backend.serverLogHtml.length > 0 ? TextEdit.RichText : TextEdit.PlainText
                                    text: backend.serverLogHtml.length > 0 ? backend.serverLogHtml : qsTr("No server log output yet.")
                                    color: "#cfd4df"
                                    font.family: "monospace"
                                    font.pixelSize: 11
                                    wrapMode: TextEdit.WrapAnywhere
                                    selectionColor: theme.accent
                                    selectedTextColor: theme.accentForeground

                                    onImplicitHeightChanged: {
                                        if (win.logAutoScroll && logFlick.contentHeight > logFlick.height)
                                            logFlick.contentY = logFlick.contentHeight - logFlick.height
                                    }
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
                          : qsTr("Pick a model & preset on the left, adjust Quick Settings, then press Space to Apply & Restart")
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
                    Layout.maximumWidth: 300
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
                        Text { text: qsTr("Save and start/restart active model engine"); color: "#e4e4ec"; font.pixelSize: 12 }

                        Text { text: "Ctrl+S"; color: theme.accent; font.family: "monospace"; font.pixelSize: 12; font.weight: Font.Bold }
                        Text { text: qsTr("Save config to ~/.config/squidctl/env"); color: "#e4e4ec"; font.pixelSize: 12 }

                        Text { text: "S"; color: theme.accent; font.family: "monospace"; font.pixelSize: 12; font.weight: Font.Bold }
                        Text { text: qsTr("Start or stop active model engine"); color: "#e4e4ec"; font.pixelSize: 12 }

                        Text { text: "L"; color: theme.accent; font.family: "monospace"; font.pixelSize: 12; font.weight: Font.Bold }
                        Text { text: qsTr("Toggle Server Log view"); color: "#e4e4ec"; font.pixelSize: 12 }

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

        // ── Save Custom Preset Overlay ───────────────────────────────────────────
        Rectangle {
            visible: win.savePresetOpen
            anchors.fill: parent
            color: "#b0000000"

            TapHandler { onTapped: win.savePresetOpen = false }

            Rectangle {
                anchors.centerIn: parent
                width: Math.min(420, parent.width - 48)
                height: savePresetCol.implicitHeight + 36
                radius: theme.radius
                color: win.surfaceColor
                border.width: 1
                border.color: theme.accent

                TapHandler {}

                ColumnLayout {
                    id: savePresetCol
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 12

                    Text {
                        text: qsTr("Save Custom Preset")
                        color: "#f4f4f8"
                        font.pixelSize: 16
                        font.weight: Font.Bold
                    }
                    Text {
                        text: qsTr("Save your current %1 settings so you can switch back to them in one click.")
                              .arg(backend.isQwen4 ? "Qwen4" : "Inkling")
                        color: win.mutedText
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    TextField {
                        id: presetNameInput
                        Layout.fillWidth: true
                        placeholderText: qsTr("e.g. Pi Coding + SSD Cache")
                        font.pixelSize: 13
                        onAccepted: {
                            if (text.trim().length > 0 && backend.saveUserPreset(text))
                                win.savePresetOpen = false
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Item { Layout.fillWidth: true }
                        Button {
                            text: qsTr("Cancel")
                            flat: true
                            Material.roundedScale: theme.radius
                            onClicked: win.savePresetOpen = false
                        }
                        Button {
                            text: qsTr("Save Preset")
                            highlighted: true
                            enabled: presetNameInput.text.trim().length > 0
                            Material.roundedScale: theme.radius
                            onClicked: {
                                if (backend.saveUserPreset(presetNameInput.text))
                                    win.savePresetOpen = false
                            }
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
                        text: qsTr("Your settings have not been saved to ~/.config/squidctl/env yet.")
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
