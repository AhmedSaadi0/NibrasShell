// windows/bottomlauncher/BottomLauncher.qml
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland

import "root:/themes"
import "root:/components"
import "root:/components/app_launcher"
import "root:/config"
import "root:/config/EventNames.js" as Events
import "root:/config/ConstValues.js" as Consts

PanelWindow {
    id: root

    readonly property bool isShown: BottomLauncherState.isShown
    readonly property bool hasContent: isShown && !!root.screen && BottomLauncherState.targetScreenName === root.screen.name
    property bool closeResetPending: false
    property real dockWidth: 0
    readonly property int dockHeight: App.dockIconSize + 32
    readonly property int slideDistance: 600 + dockHeight
    readonly property int panelHeight: slideDistance - 10
    readonly property int panelWidth: Math.max(root.dockWidth, App.bottomLauncherWidth)
    readonly property int launcherBottomMargin: (App.hasWindowsOnWorkspace ? 0 : 12) + Consts.DOCK_BOTTOM_MARGIN + dockHeight
    readonly property bool isDockMonitor: !!root.screen && !!Hyprland.focusedMonitor && root.screen.name === Hyprland.focusedMonitor.name
    readonly property bool dockExcluded: App.showDock && isDockMonitor
    readonly property int dockCutoutX: Math.round((root.width - root.dockWidth) / 2)
    readonly property int dockCutoutY: root.height - root.dockHeight - Consts.DOCK_BOTTOM_MARGIN
    readonly property int dockCutoutWidth: root.dockExcluded ? root.dockWidth : 0
    readonly property int dockCutoutHeight: root.dockExcluded ? root.dockHeight : 0

    color: "transparent"
    visible: false
    focusable: root.hasContent

    exclusionMode: ExclusionMode.Ignore

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    mask: root.hasContent ? launcherMaskRegion : emptyMaskRegion

    Region {
        id: emptyMaskRegion
    }

    Region {
        id: launcherMaskRegion
        width: root.width
        height: root.height

        Region {
            x: root.dockCutoutX
            y: root.dockCutoutY
            width: root.dockCutoutWidth
            height: root.dockCutoutHeight
            intersection: Intersection.Subtract
        }
    }

    function toggle() {
        BottomLauncherState.toggle();
    }

    function show() {
        BottomLauncherState.show();
    }

    function hide() {
        BottomLauncherState.hide();
    }

    onIsShownChanged: {
        if (isShown) {
            hideResetTimer.stop();
            if (closeResetPending) {
                launcherContent.baseLauncher.resetState();
                closeResetPending = false;
            }
            launcherContent.resetInputMode();

            const showContent = isShown && !!root.screen && BottomLauncherState.targetScreenName === root.screen.name;
            if (!showContent) {
                contentContainer.state = "hidden";
                contentContainer.opacity = 0;
                root.visible = false;
                return;
            }

            if (root.visible && contentContainer.opacity > 0) {
                contentContainer.state = "visible";
                launcherContent.baseLauncher.ensureCommandSelection();
                launcherContent.baseLauncher.ensureAppSelection();
                Qt.callLater(launcherContent.baseLauncher.doGainFocus);
                return;
            }

            contentContainer.y = root.slideDistance;
            contentContainer.opacity = 0;

            root.visible = true;
            startOpenAnimTimer.restart();
        } else {
            startOpenAnimTimer.stop();
            launcherContent.closeContextMenu();
            closeResetPending = true;
            hideResetTimer.restart();
            contentContainer.state = "hidden";
        }
    }

    Component.onCompleted: {
        EventBus.on(Events.DOCK_WIDTH_CHANGED, w => {
            root.dockWidth = w;
        }, root);
    }

    Timer {
        id: startOpenAnimTimer
        interval: 0
        repeat: false
        onTriggered: {
            if (root.isShown && root.hasContent) {
                contentContainer.state = "visible";
                launcherContent.baseLauncher.ensureCommandSelection();
                launcherContent.baseLauncher.ensureAppSelection();
                launcherContent.baseLauncher.doGainFocus();
            }
        }
    }

    Timer {
        id: hideResetTimer
        interval: 210
        repeat: false
        onTriggered: {
            if (!root.isShown) {
                launcherContent.baseLauncher.resetState();
                root.closeResetPending = false;
                root.visible = false;
            }
        }
    }

    MouseArea {
        id: backgroundClickArea
        anchors.fill: parent
        enabled: root.hasContent
        z: -1
        onClicked: mouse => {
            if (root.hasContent) {
                const p = contentContainer.mapFromItem(backgroundClickArea, mouse.x, mouse.y);
                if (p.x >= 0 && p.x <= contentContainer.width && p.y >= 0 && p.y <= contentContainer.height)
                    return;
            }
            root.hide();
        }
    }

    Item {
        id: panelHolder
        width: root.panelWidth
        height: Math.min(root.panelHeight, Math.max(0, root.height - root.launcherBottomMargin - 10))
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.launcherBottomMargin + 10
        clip: true

        Rectangle {
            id: contentContainer

            width: parent.width
            height: parent.height
            y: root.slideDistance
            opacity: 0
            state: "hidden"

            radius: ThemeManager.selectedTheme.dimensions.elementRadius * 1.5
            color: ThemeManager.selectedTheme.colors.surface
            border.color: ThemeManager.selectedTheme.colors.primary.alpha(0.5)
            border.width: 2

            layer.enabled: root.visible && opacity < 1
            layer.smooth: true

            Rectangle {
                id: shadowRect
                anchors.fill: parent
                anchors.margins: -2
                z: -1
                radius: parent.radius + 2
                color: "transparent"
                border.color: Qt.darker(ThemeManager.selectedTheme.colors.surface, 1.4).alpha(0.3)
                border.width: 4
                visible: false
            }

            AppLauncherBase {
                id: launcherContent
                anchors.fill: parent
                anchors.margins: ThemeManager.selectedTheme.dimensions.menuWidgetsMargin
                hostShown: root.isShown

                onAppLaunchedCallback: function () {
                    root.hide();
                }
                onCloseRequested: root.hide()
            }

            states: [
                State {
                    name: "visible"
                    PropertyChanges {
                        target: contentContainer
                        y: 0
                        opacity: 1.0
                    }
                },
                State {
                    name: "hidden"
                    PropertyChanges {
                        target: contentContainer
                        y: root.slideDistance
                        opacity: 0.0
                    }
                }
            ]

            transitions: [
                Transition {
                    from: "hidden"
                    to: "visible"
                    ParallelAnimation {
                        NumberAnimation {
                            target: contentContainer
                            property: "y"
                            duration: 280
                            easing.type: Easing.OutCubic
                        }
                        NumberAnimation {
                            target: contentContainer
                            property: "opacity"
                            duration: 200
                            easing.type: Easing.OutQuad
                        }
                    }
                },
                Transition {
                    from: "visible"
                    to: "hidden"
                    SequentialAnimation {
                        ParallelAnimation {
                            NumberAnimation {
                                property: "y"
                                duration: 200
                                easing.type: Easing.InCubic
                            }
                            NumberAnimation {
                                property: "opacity"
                                duration: 160
                                easing.type: Easing.InQuad
                            }
                        }
                        ScriptAction {
                            script: root.visible = false
                        }
                    }
                }
            ]
        }
    }
}
