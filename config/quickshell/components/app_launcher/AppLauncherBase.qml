// components/AppLauncherBase.qml
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell

import "root:/themes"
import "root:/components"
import "root:/components/unified"
import "root:/config"
import "root:/config/ConstValues.js" as Consts
import "root:/utils"

Item {
    id: root

    readonly property var dims: ThemeManager.selectedTheme.dimensions
    readonly property var colors: ThemeManager.selectedTheme.colors
    readonly property int contentPadding: Math.max(6, Math.round(dims.menuWidgetsMargin / 2))
    readonly property int contentSpacing: Math.max(4, Math.round((dims.spacingSmall || 8) / 2))
    readonly property real pointerMoveThreshold: 4

    property string inputMode: "mouse"
    property point pointerBaseline: Qt.point(0, 0)
    property bool pointerBaselineValid: false

    Layout.fillWidth: true
    Layout.fillHeight: true
    implicitHeight: appsHeader.implicitHeight + 320

    // ==========================================================================
    // Callback Hooks
    // ==========================================================================

    property var onAppLaunchedCallback: null
    property var onCommandExecutedCallback: null
    property var onResetStateCallback: null
    property var onRequestFocusCallback: null
    property bool hostShown: true

    signal closeRequested()

    function requestClose() {
        closeRequested();
    }

    function closeContextMenu() {
        if (contextMenu.opened)
            contextMenu.close();
    }

    function isAppListActive() {
        return baseLauncher.activeCommandView === "" && !baseLauncher.isCommandMode;
    }

    function openAppContextMenu(appData, localX, localY) {
        if (!appData)
            return;
        contextMenu.appData = appData;
        contextMenu.isFavorite = baseLauncher.isFavorite(appData);
        contextMenu.isPinnedToDock = baseLauncher.isPinnedToDock(appData);
        contextMenu.x = Math.max(4, Math.min(root.width - Consts.CONTEXT_MENU_WIDTH - 4, localX));
        contextMenu.y = Math.max(4, localY);
        contextMenu.open();
    }

    function openContextMenuAtScene(appData, sceneX, sceneY) {
        const p = root.mapFromItem(null, sceneX, sceneY);
        openAppContextMenu(appData, p.x, p.y);
    }

    function openSelectedContextMenu() {
        const selected = baseLauncher.filteredAppsModel.values[baseLauncher.selectedAppIndex];
        if (!selected || selected.isHeader || !selected.appData)
            return;

        let x = root.width - Consts.CONTEXT_MENU_WIDTH - root.contentPadding;
        let y = appsHeader.height + 4;
        const row = appListView.itemAtIndex(baseLauncher.selectedAppIndex);
        if (row) {
            const p = row.mapToItem(root, Math.max(0, row.width - Consts.CONTEXT_MENU_WIDTH - 12), row.height + 2);
            x = p.x;
            y = p.y;
        }
        openAppContextMenu(selected.appData, x, y);
    }

    function launchAppData(appData) {
        if (!appData)
            return;
        if (typeof appData.execute === "function") {
            appData.execute();
            if (root.onAppLaunchedCallback)
                root.onAppLaunchedCallback();
        } else {
            baseLauncher.launchApp(appData.command, appData.workingDirectory);
        }
    }

    function launchAppDataWithDefaultLocale(appData) {
        if (!appData)
            return;
        const cmd = appData.execString || appData.command;
        if (!cmd) {
            console.warn("[Locale][LauncherBase] لا يوجد execString ولا command - لا يمكن التشغيل");
            return;
        }
        baseLauncher.launchAppWithDefaultLocale(cmd, appData.workingDirectory);
    }

    function handleKey(event) {
        const key = event.key;

        if (key === Qt.Key_Escape) {
            requestClose();
            event.accepted = true;
            return;
        }

        if (key === Qt.Key_Tab || key === Qt.Key_Backtab) {
            if (isAppListActive()) {
                const dir = (key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier)) ? -1 : 1;
                appsHeader.cycleCategory(dir);
                appsHeader.forceSearchFocus();
            }
            event.accepted = true;
            return;
        }

        if (key === Qt.Key_Menu || (key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
            if (isAppListActive())
                openSelectedContextMenu();
            event.accepted = true;
            return;
        }

        if (baseLauncher.activeCommandView !== "")
            return;

        if (key === Qt.Key_Down) {
            enterKeyboardMode();
            baseLauncher.moveSelection(1);
            appsHeader.forceSearchFocus();
            event.accepted = true;
            return;
        }
        if (key === Qt.Key_Up) {
            enterKeyboardMode();
            baseLauncher.moveSelection(-1);
            appsHeader.forceSearchFocus();
            event.accepted = true;
            return;
        }
        if (key === Qt.Key_PageDown || key === Qt.Key_PageUp) {
            enterKeyboardMode();
            baseLauncher.moveSelectionByPage(key === Qt.Key_PageDown ? 1 : -1, root.visiblePageCount());
            appsHeader.forceSearchFocus();
            event.accepted = true;
            return;
        }
        if (key === Qt.Key_Home || key === Qt.Key_End) {
            enterKeyboardMode();
            baseLauncher.selectEdge(key === Qt.Key_End);
            appsHeader.forceSearchFocus();
            event.accepted = true;
            return;
        }
        if (key === Qt.Key_Return || key === Qt.Key_Enter) {
            baseLauncher.activateSelection();
            appsHeader.forceSearchFocus();
            event.accepted = true;
            return;
        }
    }

    function visiblePageCount() {
        if (baseLauncher.isCommandMode) {
            const commands = baseLauncher.filteredCommands;
            return countVisibleSelectable(commandListView, commands, item => item && item.enabled !== false);
        }
        const apps = baseLauncher.filteredAppsModel.values;
        return countVisibleSelectable(appListView, apps, item => item && !item.isHeader);
    }

    function countVisibleSelectable(listView, values, isSelectable) {
        if (!listView || listView.count === 0)
            return 1;
        const top = listView.indexAt(1, listView.contentY + 1);
        const bottom = listView.indexAt(1, listView.contentY + Math.max(1, listView.height - 1));
        if (top < 0 || bottom < 0 || bottom < top)
            return 1;
        let count = 0;
        for (let i = top; i <= bottom; i++) {
            if (isSelectable(values[i]))
                count++;
        }
        return Math.max(1, count);
    }

    function enterKeyboardMode() {
        inputMode = "keyboard";
        pointerBaselineValid = false;
    }

    function resetInputMode() {
        inputMode = "mouse";
        pointerBaselineValid = false;
    }

    function handlePointerMove(localPos, scenePos) {
        if (inputMode !== "keyboard")
            return;
        if (!pointerBaselineValid) {
            pointerBaseline = Qt.point(scenePos.x, scenePos.y);
            pointerBaselineValid = true;
            return;
        }
        if (Math.abs(scenePos.x - pointerBaseline.x) < pointerMoveThreshold && Math.abs(scenePos.y - pointerBaseline.y) < pointerMoveThreshold)
            return;

        inputMode = "mouse";
        pointerBaselineValid = false;
        const idx = appListView.indexAt(localPos.x, localPos.y + appListView.contentY);
        const item = baseLauncher.filteredAppsModel.values[idx];
        if (item && !item.isHeader)
            baseLauncher.selectedAppIndex = idx;
    }

    // Exposed baseLauncher
    property alias baseLauncher: baseLauncher

    // ==========================================================================
    // Base Logic Engine
    // ==========================================================================

    BaseLauncher {
        id: baseLauncher
        selectedCategory: appsHeader.selectedCategory

        onAppLaunchedCallback: function () {
            if (root.onAppLaunchedCallback)
                root.onAppLaunchedCallback();
        }
        onCommandExecutedCallback: function (cmd) {
            if (root.onCommandExecutedCallback)
                root.onCommandExecutedCallback(cmd);
        }
        onResetStateCallback: function () {
            appsHeader.searchText = "";
            appsHeader.selectedCategory = "";
            if (root.onResetStateCallback)
                root.onResetStateCallback();
        }
        onRequestFocusCallback: function () {
            appsHeader.forceSearchFocus();
            if (root.onRequestFocusCallback)
                root.onRequestFocusCallback();
        }
    }

    // ==========================================================================
    // AppsHeader with CategoryFilter + Search
    // ==========================================================================

    AppsHeader {
        id: appsHeader
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: root.contentPadding
        anchors.rightMargin: root.contentPadding

        onSearchTextChanged: {
            baseLauncher.searchText = appsHeader.searchText;
            Qt.callLater(baseLauncher.ensureCommandSelection);
            Qt.callLater(baseLauncher.ensureAppSelection);
        }
        onSelectedCategoryChanged: {
            Qt.callLater(baseLauncher.ensureAppSelection);
            if (root.hostShown)
                Qt.callLater(appsHeader.forceSearchFocus);
        }
        keyHandler: event => root.handleKey(event)
    }

    // ==========================================================================
    // Content Stack (Custom Animated Container replacing SwipeView)
    // ==========================================================================

    Item {
        id: contentStack
        anchors.top: appsHeader.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.topMargin: root.contentSpacing
        anchors.leftMargin: root.contentPadding
        anchors.rightMargin: root.contentPadding
        anchors.bottomMargin: root.contentPadding
        clip: true

        readonly property int currentIndex: baseLauncher.currentViewIndex

        // إعدادات النابض الخاصة بالحركة الهلامية (Jelly Physics)
        readonly property real springStrength: 3.5  // قوة ارتداد النابض
        readonly property real springDamping: 0.63   // مرونة النابض (كلما قلت زاد الاهتزاز الهلامي)
        readonly property real springMass: 0.85      // كتلة العناصر أثناء الحركة

        // Page 0: Apps List
        Item {
            id: page0
            anchors.fill: parent
            visible: opacity > 0.01

            readonly property bool isActive: contentStack.currentIndex === 0

            // ربط الخصائص للحركة الانتقالية
            x: isActive ? 0 : (contentStack.currentIndex < 0 ? parent.width : -parent.width * 0.4)
            opacity: isActive ? 1.0 : 0.0
            scale: isActive ? 1.0 : 0.9

            // سلوك الانميشن الهلامي
            Behavior on x {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on opacity {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }

            ScrollView {
                anchors.fill: parent
                implicitHeight: 0
                clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ScrollBar.vertical.policy: ScrollBar.AsNeeded
                rightPadding: ScrollBar.vertical.visible ? ScrollBar.vertical.width : 0

                ListView {
                    id: appListView
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.rightMargin: 22
                    clip: true
                    model: baseLauncher.filteredAppsModel.values
                    spacing: 4
                    topMargin: 2
                    bottomMargin: root.contentPadding
                    highlightMoveDuration: 120
                    cacheBuffer: 400

                    HoverHandler {
                        id: appListHover
                        onPointChanged: {
                            root.handlePointerMove(point.position, point.scenePosition);
                        }
                    }

                    displaced: Transition {
                        NumberAnimation {
                            properties: "x,y"
                            duration: 200
                            easing.type: Easing.OutCubic
                        }
                    }

                    add: Transition {
                        ParallelAnimation {
                            NumberAnimation {
                                property: "opacity"
                                from: 0.0
                                to: 1.0
                                duration: 200
                            }
                            NumberAnimation {
                                property: "scale"
                                from: 0.8
                                to: 1.0
                                duration: 200
                                easing.type: Easing.OutCubic
                            }
                        }
                    }

                    remove: Transition {
                        ParallelAnimation {
                            NumberAnimation {
                                property: "opacity"
                                to: 0.0
                                duration: 150
                            }
                            NumberAnimation {
                                property: "scale"
                                to: 0.8
                                duration: 150
                            }
                        }
                    }

                    delegate: AppDelegate {
                        entryData: modelData
                        isSelected: baseLauncher.selectedAppIndex === index
                        isHighlighted: baseLauncher.selectedAppIndex >= 0 ? index === baseLauncher.selectedAppIndex : index === baseLauncher.getFirstActualAppIndex()
                        isFavorite: modelData && modelData.appData ? baseLauncher.isFavorite(modelData.appData) : false
                        isPinnedToDock: modelData && modelData.appData ? baseLauncher.isPinnedToDock(modelData.appData) : false

                        onItemClicked: root.launchAppData(modelData && modelData.appData)
                        onHovered: {
                            if (root.inputMode === "mouse" && modelData && !modelData.isHeader) {
                                baseLauncher.selectedAppIndex = index;
                            }
                        }
                        onContextMenuRequested: (sceneX, sceneY) => {
                            if (modelData && modelData.appData)
                                root.openContextMenuAtScene(modelData.appData, sceneX, sceneY);
                        }
                    }

                    Connections {
                        target: baseLauncher
                        function onSelectedAppIndexChanged() {
                            if (baseLauncher.selectedAppIndex >= 0) {
                                appListView.currentIndex = baseLauncher.selectedAppIndex;
                                appListView.positionViewAtIndex(baseLauncher.selectedAppIndex, ListView.Contain);
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: baseLauncher.filteredAppsModel.values.length === 0
                        text: "No applications found"
                        font.pixelSize: 14
                        color: ThemeManager.selectedTheme.colors.onSurfaceVariant
                    }
                }
            }
        }

        // Page 1: Commands List
        Item {
            id: page1
            anchors.fill: parent
            visible: opacity > 0.01

            readonly property bool isActive: contentStack.currentIndex === 1

            x: isActive ? 0 : (contentStack.currentIndex < 1 ? parent.width : -parent.width * 0.4)
            opacity: isActive ? 1.0 : 0.0
            scale: isActive ? 1.0 : 0.9

            Behavior on x {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on opacity {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }

            ScrollView {
                anchors.fill: parent
                implicitHeight: 0
                clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ScrollBar.vertical.policy: ScrollBar.AsNeeded
                rightPadding: ScrollBar.vertical.visible ? ScrollBar.vertical.width : 0

                ListView {
                    id: commandListView
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.rightMargin: 22
                    model: baseLauncher.filteredCommands
                    spacing: 4
                    topMargin: 2
                    bottomMargin: root.contentPadding
                    highlightMoveDuration: 120
                    cacheBuffer: 400

                    displaced: Transition {
                        NumberAnimation {
                            properties: "x,y"
                            duration: 200
                            easing.type: Easing.OutCubic
                        }
                    }

                    add: Transition {
                        ParallelAnimation {
                            NumberAnimation {
                                property: "opacity"
                                from: 0.0
                                to: 1.0
                                duration: 200
                            }
                            NumberAnimation {
                                property: "scale"
                                from: 0.8
                                to: 1.0
                                duration: 200
                                easing.type: Easing.OutCubic
                            }
                        }
                    }

                    delegate: CommandItem {
                        width: commandListView.width
                        commandData: modelData
                        isHighlighted: index === (baseLauncher.selectedCommandIndex >= 0 ? baseLauncher.selectedCommandIndex : 0)
                        onClicked: baseLauncher.executeCommand(commandData)
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: baseLauncher.filteredCommands.length === 0
                        text: "No commands found"
                        font.pixelSize: 14
                        color: ThemeManager.selectedTheme.colors.onSurfaceVariant
                    }
                }
            }
        }

        // Page 2: Wallpaper Selector
        Item {
            id: page2
            anchors.fill: parent
            visible: opacity > 0.01

            readonly property bool isActive: contentStack.currentIndex === 2

            x: isActive ? 0 : (contentStack.currentIndex < 2 ? parent.width : -parent.width * 0.4)
            opacity: isActive ? 1.0 : 0.0
            scale: isActive ? 1.0 : 0.9

            Behavior on x {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on opacity {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }

            WallpaperSelector {
                anchors.fill: parent
                onWallpaperSelected: path => {
                    baseLauncher.activeCommandView = "";
                    appsHeader.searchText = "";
                    baseLauncher.searchText = "";
                    appsHeader.forceSearchFocus();
                    if (root.onAppLaunchedCallback)
                        root.onAppLaunchedCallback();
                }
                onCloseRequested: {
                    baseLauncher.activeCommandView = "";
                    appsHeader.searchText = "";
                    baseLauncher.searchText = "";
                    appsHeader.forceSearchFocus();
                }
            }
        }
    }

    AppContextMenu {
        id: contextMenu

        onOpenRequested: root.launchAppData(contextMenu.appData)
        onOpenWithDefaultLocaleRequested: root.launchAppDataWithDefaultLocale(contextMenu.appData)
        onFavoriteToggleRequested: baseLauncher.toggleFavorite(contextMenu.appData)
        onPinToggleRequested: baseLauncher.togglePinToDock(contextMenu.appData)
        onMenuClosed: {
            if (root.hostShown)
                appsHeader.forceSearchFocus();
        }
    }

    // ==========================================================================
    // Keyboard Handler
    // ==========================================================================

    Keys.onPressed: event => {
        root.handleKey(event);
        if (event.accepted)
            return;

        if (event.text && !appsHeader.activeFocus && baseLauncher.activeCommandView === "") {
            appsHeader.appendText(event.text);
            baseLauncher.searchText = appsHeader.searchText;
            event.accepted = true;
        }
    }

    // ==========================================================================
    // State Management
    // ==========================================================================

    Component.onCompleted: {
        Qt.callLater(baseLauncher.ensureCommandSelection);
        Qt.callLater(baseLauncher.ensureAppSelection);
    }

    // ==========================================================================
    // Mode Change Handler
    // ==========================================================================

    Connections {
        target: baseLauncher
        function onIsCommandModeChanged() {
            if (!baseLauncher.isCommandMode && baseLauncher.activeCommandView !== "") {
                baseLauncher.activeCommandView = "";
            }
            baseLauncher.ensureCommandSelection();
            baseLauncher.ensureAppSelection();
        }

        function onSelectedCommandIndexChanged() {
            if (baseLauncher.selectedCommandIndex >= 0) {
                commandListView.currentIndex = baseLauncher.selectedCommandIndex;
                commandListView.positionViewAtIndex(baseLauncher.selectedCommandIndex, ListView.Contain);
            }
        }
    }
}
