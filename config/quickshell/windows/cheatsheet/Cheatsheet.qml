import QtQuick
import Quickshell
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Io
import Quickshell.Wayland
import "root:/themes"
import "root:/config/EventNames.js" as Events
import "root:/config"
import "root:/services"
import "root:/components"

// TODO: -> Improve this and seprat in into several files
PanelWindow {
    id: root
    visible: false
    implicitWidth: 1400
    implicitHeight: 900
    color: "transparent"
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Process {
        id: getBindings
        command: ["hyprctl", "binds", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const response = JSON.parse(data);
                    hyprBinds = response;
                } catch (e) {
                    console.error("Wifi Action JSON Parse Error:", e);
                    root.loadingBssid = "";
                }
            }
        }

        stderr: SplitParser {
            onRead: data => {
                console.error("Wifi Action Stderr:", data);
                root.loadingBssid = "";
            }
        }

        function startAction(fullCommand) {
            this.running = true;
        }
    }

    Component.onCompleted: {
        root.rebuildCategories();
        root.rebuildAiCategories();
        getBindings.startAction();
        EventBus.on(Events.OPEN_CHEATSHEET, function () {
            root.visible = !root.visible;
        }, root);
    }

    NibrasShellShortcut {
        id: openCheatsheet
        name: "openCheatsheet"
        onPressed: root.visible = !root.visible
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.visible
        onActivated: root.visible = false
    }

    property var hyprBinds: []
    property string activeTab: "shortcuts"
    property var aiCategories: []
    property int aiResponseCount: 0

    // Convert modmask to a readable name
    // TODO: -> make sure to cover all modmask
    function getModmaskName(modmask) {
        switch (modmask) {
        case 0:
            return qsTr("No Modifier");
        case 1:
            return qsTr("Shift");
        case 4:
            return qsTr("Ctrl");
        case 8:
            return qsTr("Alt");
        case 64:
            return qsTr("Super");
        case 65:
            return qsTr("Super + Shift");
        case 68:
            return qsTr("Super + Ctrl");
        case 72:
            return qsTr("Super + Alt");
        case 9:
            return qsTr("Ctrl + Alt");
        default:
            return qsTr("Modifier %1").arg(modmask);
        }
    }

    // Map modmask to a distinct color using theme colors
    function getModmaskColor(modmask) {
        var theme = ThemeManager.selectedTheme;
        switch (modmask) {
        case 0:
            return theme.colors.onSurfaceVariant;
        case 64:
            return theme.colors.primary;
        case 65:
            return Qt.lighter(theme.colors.primary, 1.2);
        case 68:
            return Qt.darker(theme.colors.primary, 1.1);
        case 72:
            return theme.colors.surfaceContainerHigh;
        case 9:
            return theme.colors.primaryContainer;
        default:
            return theme.colors.secondary;
        }
    }

    function getModmaskTextColor(modmask) {
        var theme = ThemeManager.selectedTheme;
        switch (modmask) {
        case 0:
            return theme.colors.onSurface;
        case 64:
        case 65:
        case 68:
            return theme.colors.onPrimary;
        case 72:
            return theme.colors.onSurfaceVariant;
        case 9:
            return theme.colors.onPrimaryContainer;
        default:
            return theme.colors.onSecondary;
        }
    }

    // Group data (computed whenever binds change)
    property var categorizedShortcuts: []

    function rebuildCategories() {
        var categories = {};
        var filtered = hyprBinds;

        filtered.forEach(function (bind) {
            if (!categories[bind.modmask]) {
                categories[bind.modmask] = [];
            }
            categories[bind.modmask].push(bind);
        });

        var result = [];
        for (var modmask in categories) {
            if (categories.hasOwnProperty(modmask)) {
                result.push({
                    modmaskValue: parseInt(modmask),
                    modmaskName: getModmaskName(parseInt(modmask)),
                    shortcuts: categories[modmask],
                    color: getModmaskColor(parseInt(modmask))
                });
            }
        }
        root.categorizedShortcuts = result;
    }

    onHyprBindsChanged: rebuildCategories()
    onVisibleChanged: if (visible) root.rebuildAiCategories()

    function formatLabel(formatId) {
        switch (formatId) {
        case "observation": return qsTr("Observation");
        case "question": return qsTr("Question");
        case "fake_log": return qsTr("Log");
        case "confession": return qsTr("Confession");
        case "comparison": return qsTr("Comparison");
        case "verdict": return qsTr("Verdict");
        case "understatement": return qsTr("Understatement");
        case "dialogue": return qsTr("Dialogue");
        case "one_liner": return qsTr("One-liner");
        case "diagnosis": return qsTr("Diagnosis");
        case "patience": return qsTr("Patience");
        case "countdown": return qsTr("Countdown");
        case "escalation": return qsTr("Escalation");
        case "bargaining": return qsTr("Bargaining");
        case "resignation": return qsTr("Resignation");
        case "sarcasm": return qsTr("Sarcasm");
        case "concern": return qsTr("Concern");
        case "overheard": return qsTr("Overheard");
        default: return formatId || "-";
        }
    }

    function singleLabel(key) {
        switch (key) {
        case "shutdown": return qsTr("Shut Down");
        case "reboot": return qsTr("Restart");
        case "suspend": return qsTr("Suspend");
        case "logout": return qsTr("Log Out");
        case "power_performance": return qsTr("Performance Mode");
        case "power_balanced": return qsTr("Balanced Mode");
        case "power_powersaver": return qsTr("Power Saver");
        default: return key;
        }
    }

    function rebuildAiCategories() {
        const data = SystemService.systemActionResponses;
        const result = [];
        if (!data || typeof data !== "object") {
            root.aiCategories = [];
            root.aiResponseCount = 0;
            return;
        }

        const colors = ThemeManager.selectedTheme.colors;
        // Mirrors SINGLE_KEYS / BATTERY_LEVELS in
        // config/quickshell/scripts/python/ai/prompts/system_action.py
        const singleKeys = [
            "shutdown", "reboot", "suspend", "logout",
            "power_performance", "power_balanced", "power_powersaver"
        ];
        const batteryLevels = [40, 30, 23, 22, 21, 20, 15, 10, 8, 7, 6, 5, 4, 3];
        let entries = [];

        singleKeys.forEach(key => {
            const item = data[key];
            if (item && item.text) {
                entries.push({
                    key: key,
                    index: -1,
                    text: item.text,
                    emotion: item.emotion || "",
                    context: singleLabel(key),
                    warning: false
                });
            }
        });
        if (entries.length > 0) {
            result.push({
                label: qsTr("System Actions"),
                accent: colors.primary,
                headerText: colors.onPrimary,
                responses: entries
            });
        }

        entries = [];
        batteryLevels.forEach(level => {
            const key = "battery_" + level;
            const item = data[key];
            if (item && item.text) {
                entries.push({
                    key: key,
                    index: -1,
                    text: item.text,
                    emotion: item.emotion || "",
                    context: level + "%" + ((level === 15 || level === 8 || level === 3) ? " · " + qsTr("Save warning") : ""),
                    warning: level === 15 || level === 8 || level === 3
                });
            }
        });
        if (entries.length > 0) {
            result.push({
                label: qsTr("Battery"),
                accent: colors.secondary,
                headerText: colors.onSecondary,
                responses: entries
            });
        }

        const arrayGroups = [
            { label: qsTr("Charging"), key: "charging", accent: colors.tertiary, headerText: colors.onTertiary },
            { label: qsTr("Discharging"), key: "discharging", accent: colors.primaryContainer, headerText: colors.onPrimaryContainer },
            { label: qsTr("CPU — Early Warning"), key: "cpu_alerts", accent: colors.primary, headerText: colors.onPrimary },
            { label: qsTr("CPU — Sustained"), key: "cpu_alerts_sustained", accent: Qt.darker(colors.primary, 1.15), headerText: colors.onPrimary },
            { label: qsTr("RAM — Early Warning"), key: "ram_alerts", accent: colors.secondary, headerText: colors.onSecondary },
            { label: qsTr("RAM — Sustained"), key: "ram_alerts_sustained", accent: Qt.darker(colors.secondary, 1.15), headerText: colors.onSecondary },
            { label: qsTr("Temperature — Early Warning"), key: "temp_alerts", accent: colors.error, headerText: colors.onError },
            { label: qsTr("Temperature — Sustained"), key: "temp_alerts_sustained", accent: Qt.darker(colors.error, 1.15), headerText: colors.onError }
        ];

        arrayGroups.forEach(group => {
            const items = data[group.key];
            if (!Array.isArray(items))
                return;

            entries = [];
            items.forEach((item, index) => {
                if (item && item.text) {
                    entries.push({
                        key: group.key,
                        index: index,
                        text: item.text,
                        emotion: item.emotion || "",
                        context: formatLabel(item.format) + " · " + index,
                        warning: false
                    });
                }
            });
            if (entries.length > 0) {
                result.push({
                    label: group.label,
                    accent: group.accent,
                    headerText: group.headerText,
                    responses: entries
                });
            }
        });

        root.aiCategories = result;
        root.aiResponseCount = result.reduce((total, group) => total + group.responses.length, 0);
    }

    Connections {
        target: SystemService

        function onSystemActionResponsesChanged() {
            root.rebuildAiCategories();
        }

        function onSystemActionResponsesReadyChanged() {
            root.rebuildAiCategories();
        }
    }

    Rectangle {
        anchors.fill: parent
        color: ThemeManager.selectedTheme.colors.surfaceContainer
        radius: ThemeManager.selectedTheme.dimensions.elementRadius

        MButton {
            id: closeBtn
            anchors {
                top: parent.top
                right: parent.right
                margins: 20
            }
            width: 45
            height: 45
            text: "󰅖"
            cursorShape: Qt.PointingHandCursor
            normalBackground: "transparent"
            hoveredBackground: ThemeManager.selectedTheme.colors.error.alpha(0.5)
            onClicked: root.visible = false
            z: 100 // Keep above everything else
            font: ThemeManager.selectedTheme.typography.iconFont
        }

        // Background effect
        Rectangle {
            anchors.fill: parent
            opacity: 0.03
            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: ThemeManager.selectedTheme.colors.primary
                }
                GradientStop {
                    position: 1.0
                    color: "transparent"
                }
            }
        }

        // Main title
        Text {
            id: title
            text: qsTr("🎯 Hyprland Shortcuts Cheat Sheet")
            font.pixelSize: ThemeManager.selectedTheme.typography.heading1Size
            font.family: ThemeManager.selectedTheme.typography.bodyFont
            font.bold: true
            color: ThemeManager.selectedTheme.colors.primary
            anchors {
                top: parent.top
                topMargin: 30
                horizontalCenter: parent.horizontalCenter
            }
        }

        // Statistics
        Text {
            id: stats
            text: root.activeTab === "shortcuts"
                ? qsTr("📊 %1 shortcuts available • %2 modifier groups").arg(hyprBinds.filter(bind => bind.has_description).length).arg(categorizedShortcuts.length)
                : qsTr("🤖 %1 responses • %2 groups").arg(root.aiResponseCount).arg(root.aiCategories.length)
            font.pixelSize: ThemeManager.selectedTheme.typography.small
            font.family: ThemeManager.selectedTheme.typography.bodyFont
            color: ThemeManager.selectedTheme.colors.onSurfaceVariant
            anchors {
                top: title.bottom
                topMargin: ThemeManager.selectedTheme.dimensions.spacingMedium
                horizontalCenter: parent.horizontalCenter
            }
        }

        Row {
            id: tabBar
            anchors {
                top: stats.bottom
                topMargin: 16
                horizontalCenter: parent.horizontalCenter
            }
            spacing: 10

            Rectangle {
                width: 210
                height: 42
                radius: ThemeManager.selectedTheme.dimensions.elementRadius
                color: root.activeTab === "shortcuts"
                    ? ThemeManager.selectedTheme.colors.primary
                    : ThemeManager.selectedTheme.colors.surfaceContainerHigh
                border.width: 1
                border.color: root.activeTab === "shortcuts"
                    ? ThemeManager.selectedTheme.colors.primary
                    : Qt.rgba(ThemeManager.selectedTheme.colors.primary.r, ThemeManager.selectedTheme.colors.primary.g, ThemeManager.selectedTheme.colors.primary.b, 0.1)

                Text {
                    anchors.centerIn: parent
                    text: qsTr("⌨️ Hyprland Shortcuts")
                    font.pixelSize: ThemeManager.selectedTheme.typography.baseFontSize
                    font.family: ThemeManager.selectedTheme.typography.bodyFont
                    font.bold: true
                    color: root.activeTab === "shortcuts"
                        ? ThemeManager.selectedTheme.colors.onPrimary
                        : ThemeManager.selectedTheme.colors.onSurface
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.activeTab = "shortcuts"
                }
            }

            Rectangle {
                width: 210
                height: 42
                radius: ThemeManager.selectedTheme.dimensions.elementRadius
                color: root.activeTab === "ai"
                    ? ThemeManager.selectedTheme.colors.primary
                    : ThemeManager.selectedTheme.colors.surfaceContainerHigh
                border.width: 1
                border.color: root.activeTab === "ai"
                    ? ThemeManager.selectedTheme.colors.primary
                    : Qt.rgba(ThemeManager.selectedTheme.colors.primary.r, ThemeManager.selectedTheme.colors.primary.g, ThemeManager.selectedTheme.colors.primary.b, 0.1)

                Text {
                    anchors.centerIn: parent
                    text: qsTr("🤖 System Responses")
                    font.pixelSize: ThemeManager.selectedTheme.typography.baseFontSize
                    font.family: ThemeManager.selectedTheme.typography.bodyFont
                    font.bold: true
                    color: root.activeTab === "ai"
                        ? ThemeManager.selectedTheme.colors.onPrimary
                        : ThemeManager.selectedTheme.colors.onSurface
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.activeTab = "ai"
                }
            }
        }

        // Main grid
        Flickable {
            id: mainFlickable
            visible: root.activeTab === "shortcuts"
            anchors {
                top: tabBar.bottom
                topMargin: 20
                bottom: parent.bottom
                bottomMargin: 30
                left: parent.left
                leftMargin: 30
                right: parent.right
                rightMargin: 30
            }
            contentWidth: flow.width
            contentHeight: flow.height
            clip: true

            Flow {
                id: flow
                width: mainFlickable.width
                spacing: 25

                Repeater {
                    model: categorizedShortcuts

                    Rectangle {
                        id: categoryCard
                        width: Math.min(flow.width, 430)
                        height: 500
                        color: ThemeManager.selectedTheme.colors.surfaceContainerHigh
                        radius: ThemeManager.selectedTheme.dimensions.baseRadius
                        border.width: 1
                        border.color: Qt.rgba(ThemeManager.selectedTheme.colors.primary.r, ThemeManager.selectedTheme.colors.primary.g, ThemeManager.selectedTheme.colors.primary.b, 0.1)

                        Column {
                            id: categoryContent
                            width: parent.width - 30
                            anchors.centerIn: parent
                            spacing: ThemeManager.selectedTheme.dimensions.spacingLarge

                            // Section header
                            Rectangle {
                                width: parent.width
                                height: 55
                                color: modelData.color
                                radius: ThemeManager.selectedTheme.dimensions.elementRadius

                                // Gradient effect for section header
                                gradient: Gradient {
                                    GradientStop {
                                        position: 0.0
                                        color: modelData.color
                                    }
                                    GradientStop {
                                        position: 1.0
                                        color: Qt.darker(modelData.color, 1.1)
                                    }
                                }

                                Text {
                                    text: modelData.modmaskName
                                    font.pixelSize: ThemeManager.selectedTheme.typography.heading3Size
                                    font.family: ThemeManager.selectedTheme.typography.bodyFont
                                    font.bold: true
                                    color: getModmaskTextColor(modelData.modmask)
                                    anchors.centerIn: parent
                                }

                                Text {
                                    text: qsTr("%1 shortcuts").arg(modelData.shortcuts.length)
                                    font.pixelSize: ThemeManager.selectedTheme.typography.small
                                    font.family: ThemeManager.selectedTheme.typography.bodyFont
                                    color: getModmaskTextColor(modelData.modmask)
                                    anchors {
                                        right: parent.right
                                        rightMargin: 15
                                        verticalCenter: parent.verticalCenter
                                    }
                                }
                            }

                            // Shortcuts list with inner scrolling
                            ListView {
                                id: shortcutsListView
                                width: parent.width
                                height: 400
                                clip: true
                                spacing: ThemeManager.selectedTheme.dimensions.spacingMedium
                                model: modelData.shortcuts

                                delegate: Rectangle {
                                    width: shortcutsListView.width
                                    height: Math.max(75, shortcutColumn.height + 20)
                                    color: ThemeManager.selectedTheme.colors.surfaceContainer
                                    radius: ThemeManager.selectedTheme.dimensions.elementRadius
                                    border.width: 1
                                    border.color: Qt.rgba(ThemeManager.selectedTheme.colors.primary.r, ThemeManager.selectedTheme.colors.primary.g, ThemeManager.selectedTheme.colors.primary.b, 0.05)

                                    Column {
                                        id: shortcutColumn
                                        width: parent.width - 20
                                        anchors.centerIn: parent
                                        spacing: ThemeManager.selectedTheme.dimensions.spacingSmall

                                        Text {
                                            text: formatKey(modelData)
                                            font.pixelSize: ThemeManager.selectedTheme.typography.medium
                                            font.family: ThemeManager.selectedTheme.typography.bodyFont
                                            font.bold: true
                                            color: ThemeManager.selectedTheme.colors.primary
                                            width: parent.width
                                            wrapMode: Text.Wrap
                                        }

                                        Text {
                                            text: modelData.description ? modelData.description : qsTr("No description — document with { desc = ... } in hyprland.lua")
                                            font.pixelSize: ThemeManager.selectedTheme.typography.baseFontSize
                                            font.family: ThemeManager.selectedTheme.typography.bodyFont
                                            color: ThemeManager.selectedTheme.colors.onSurface
                                            width: parent.width
                                            wrapMode: Text.Wrap
                                            lineHeight: 1.2
                                        }

                                        Row {
                                            width: parent.width
                                            spacing: ThemeManager.selectedTheme.dimensions.spacingMedium
                                            topPadding: 4

                                            Rectangle {
                                                width: dispatcherText.width + 8
                                                height: dispatcherText.height + 4
                                                radius: ThemeManager.selectedTheme.dimensions.shapeExtraSmall
                                                color: Qt.rgba(ThemeManager.selectedTheme.colors.primary.r, ThemeManager.selectedTheme.colors.primary.g, ThemeManager.selectedTheme.colors.primary.b, 0.1)

                                                Text {
                                                    id: dispatcherText
                                                    // On Lua configs Hyprland reports dispatcher="__lua" with a
                                                    // numeric id arg — both meaningless to users, so show the
                                                    // description-first label instead.
                                                    text: modelData.dispatcher === "__lua" ? qsTr("⚡ Lua bind") : "⚡ " + modelData.dispatcher
                                                    font.pixelSize: ThemeManager.selectedTheme.typography.small
                                                    font.family: ThemeManager.selectedTheme.typography.bodyFont
                                                    color: ThemeManager.selectedTheme.colors.primary
                                                    anchors.centerIn: parent
                                                }
                                            }

                                            Text {
                                                width: parent.width - dispatcherText.width - 20
                                                text: (modelData.dispatcher === "__lua" || !modelData.arg) ? "" : "📁 " + (modelData.arg.length > 50 ? modelData.arg.substring(0, 50) + "..." : modelData.arg)
                                                font.pixelSize: ThemeManager.selectedTheme.typography.small
                                                font.family: ThemeManager.selectedTheme.typography.bodyFont
                                                color: ThemeManager.selectedTheme.colors.onSurfaceVariant
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }

                                // Inner scrollbar for the list
                                ScrollBar.vertical: ScrollBar {
                                    policy: ScrollBar.AsNeeded
                                    width: ThemeManager.selectedTheme.dimensions.scrollbarWidth
                                    background: Rectangle {
                                        color: "transparent"
                                        radius: ThemeManager.selectedTheme.dimensions.shapeExtraSmall
                                    }
                                    contentItem: Rectangle {
                                        color: ThemeManager.selectedTheme.colors.onSurfaceVariant
                                        radius: ThemeManager.selectedTheme.dimensions.shapeExtraSmall
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Flickable {
            id: aiFlickable
            visible: root.activeTab === "ai"
            anchors {
                top: tabBar.bottom
                topMargin: 20
                bottom: parent.bottom
                bottomMargin: 30
                left: parent.left
                leftMargin: 30
                right: parent.right
                rightMargin: 30
            }
            contentWidth: aiFlow.width
            contentHeight: aiFlow.height
            clip: true

            Flow {
                id: aiFlow
                width: aiFlickable.width
                spacing: 25

                Repeater {
                    model: root.aiCategories

                    Rectangle {
                        width: Math.min(aiFlow.width, 430)
                        height: 500
                        color: ThemeManager.selectedTheme.colors.surfaceContainerHigh
                        radius: ThemeManager.selectedTheme.dimensions.baseRadius
                        border.width: 1
                        border.color: Qt.rgba(ThemeManager.selectedTheme.colors.primary.r, ThemeManager.selectedTheme.colors.primary.g, ThemeManager.selectedTheme.colors.primary.b, 0.1)

                        Column {
                            width: parent.width - 30
                            anchors.centerIn: parent
                            spacing: ThemeManager.selectedTheme.dimensions.spacingLarge

                            Rectangle {
                                width: parent.width
                                height: 55
                                color: modelData.accent
                                radius: ThemeManager.selectedTheme.dimensions.elementRadius

                                gradient: Gradient {
                                    GradientStop {
                                        position: 0.0
                                        color: modelData.accent
                                    }
                                    GradientStop {
                                        position: 1.0
                                        color: Qt.darker(modelData.accent, 1.1)
                                    }
                                }

                                Text {
                                    text: modelData.label
                                    font.pixelSize: ThemeManager.selectedTheme.typography.heading3Size
                                    font.family: ThemeManager.selectedTheme.typography.bodyFont
                                    font.bold: true
                                    color: modelData.headerText
                                    anchors.centerIn: parent
                                }

                                Text {
                                    text: qsTr("%1 responses").arg(modelData.responses.length)
                                    font.pixelSize: ThemeManager.selectedTheme.typography.small
                                    font.family: ThemeManager.selectedTheme.typography.bodyFont
                                    color: modelData.headerText
                                    anchors {
                                        right: parent.right
                                        rightMargin: 15
                                        verticalCenter: parent.verticalCenter
                                    }
                                }
                            }

                            ListView {
                                width: parent.width
                                height: 400
                                clip: true
                                spacing: ThemeManager.selectedTheme.dimensions.spacingMedium
                                model: modelData.responses

                                delegate: Rectangle {
                                    width: ListView.view.width
                                    height: Math.max(80, aiResponseColumn.height + 16)
                                    color: modelData.warning
                                        ? Qt.rgba(ThemeManager.selectedTheme.colors.error.r, ThemeManager.selectedTheme.colors.error.g, ThemeManager.selectedTheme.colors.error.b, 0.12)
                                        : ThemeManager.selectedTheme.colors.surfaceContainer
                                    radius: ThemeManager.selectedTheme.dimensions.elementRadius
                                    border.width: 1
                                    border.color: modelData.warning
                                        ? ThemeManager.selectedTheme.colors.error
                                        : Qt.rgba(ThemeManager.selectedTheme.colors.primary.r, ThemeManager.selectedTheme.colors.primary.g, ThemeManager.selectedTheme.colors.primary.b, 0.05)

                                    Column {
                                        id: aiResponseColumn
                                        width: parent.width - 20
                                        anchors.centerIn: parent
                                        spacing: 4

                                        Text {
                                            text: modelData.emotion
                                                ? modelData.context + " · " + modelData.emotion
                                                : modelData.context
                                            width: parent.width
                                            font.pixelSize: ThemeManager.selectedTheme.typography.small
                                            font.family: ThemeManager.selectedTheme.typography.bodyFont
                                            color: modelData.warning
                                                ? ThemeManager.selectedTheme.colors.error
                                                : ThemeManager.selectedTheme.colors.primary
                                            horizontalAlignment: Text.AlignRight
                                        }

                                        Text {
                                            text: modelData.text
                                            width: parent.width
                                            wrapMode: Text.Wrap
                                            font.pixelSize: ThemeManager.selectedTheme.typography.baseFontSize
                                            font.family: ThemeManager.selectedTheme.typography.bodyFont
                                            color: ThemeManager.selectedTheme.colors.onSurface
                                            horizontalAlignment: Text.AlignRight
                                            lineHeight: 1.2
                                        }
                                    }
                                }

                                ScrollBar.vertical: ScrollBar {
                                    policy: ScrollBar.AsNeeded
                                    width: ThemeManager.selectedTheme.dimensions.scrollbarWidth
                                    background: Rectangle {
                                        color: "transparent"
                                        radius: ThemeManager.selectedTheme.dimensions.shapeExtraSmall
                                    }
                                    contentItem: Rectangle {
                                        color: ThemeManager.selectedTheme.colors.onSurfaceVariant
                                        radius: ThemeManager.selectedTheme.dimensions.shapeExtraSmall
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Text {
            visible: root.activeTab === "ai" && root.aiCategories.length === 0
            anchors.centerIn: aiFlickable
            width: aiFlickable.width - 80
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: SystemService.systemActionResponsesReady
                ? qsTr("No saved responses")
                : qsTr("Loading system responses...")
            font.pixelSize: ThemeManager.selectedTheme.typography.heading3Size
            font.family: ThemeManager.selectedTheme.typography.bodyFont
            color: ThemeManager.selectedTheme.colors.onSurfaceVariant
        }

        // Main scrollbar

    }

    // Format the key label nicely
    function formatKey(bindData) {
        var key = bindData.key;
        var modmask = bindData.modmask;

        // Format special keys
        if (key.includes("XF86")) {
            key = key.replace("XF86", "").replace(/([A-Z])/g, ' $1').trim();
        }
        if (key.includes("mouse:")) {
            key = key.replace("mouse:", "Mouse ");
        }
        if (key === "mouse_down")
            key = qsTr("Mouse Wheel Down");
        if (key === "mouse_up")
            key = qsTr("Mouse Wheel Up");
        if (key === "mouse:272")
            key = qsTr("Mouse Left");
        if (key === "mouse:273")
            key = qsTr("Mouse Right");

        // Append modifiers
        var modifiers = [];
        if (modmask & 1)
            modifiers.push(qsTr("Shift"));
        if (modmask & 4)
            modifiers.push(qsTr("Ctrl"));
        if (modmask & 8)
            modifiers.push(qsTr("Alt"));
        if (modmask & 64)
            modifiers.push(qsTr("Super"));

        if (modifiers.length > 0) {
            return "🔹 " + modifiers.join(" + ") + " + " + key;
        } else {
            return "🔹 " + key;
        }
    }
}
