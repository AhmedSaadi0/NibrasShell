// components/app_launcher/AppContextMenu.qml
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import "root:/themes"
import "root:/config/ConstValues.js" as Consts

Popup {
    id: root

    property var appData: null
    property bool isFavorite: false
    property bool isPinnedToDock: false
    property int highlightedIndex: 0

    readonly property var colors: ThemeManager.selectedTheme.colors
    readonly property var dims: ThemeManager.selectedTheme.dimensions

    signal openRequested()
    signal openWithDefaultLocaleRequested()
    signal favoriteToggleRequested()
    signal pinToggleRequested()
    signal menuClosed()

    width: Consts.CONTEXT_MENU_WIDTH
    padding: 6
    modal: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    focus: true
    transformOrigin: Item.TopLeft

    Overlay.modal: Rectangle {
        color: "transparent"
    }

    onOpened: {
        if (root.parent) {
            const maxY = root.parent.height - root.height - 4;
            if (root.y > maxY)
                root.y = Math.max(4, maxY);
        }
        highlightedIndex = 0;
        menuColumn.forceActiveFocus();
    }

    onClosed: root.menuClosed()

    function activateAction(index) {
        root.close();
        if (index === 0)
            root.openRequested();
        else if (index === 1)
            root.openWithDefaultLocaleRequested();
        else if (index === 2)
            root.favoriteToggleRequested();
        else if (index === 3)
            root.pinToggleRequested();
    }

    function activateHighlighted() {
        root.activateAction(root.highlightedIndex);
    }

    function moveHighlight(direction) {
        root.highlightedIndex = (root.highlightedIndex + direction + 4) % 4;
    }

    background: Rectangle {
        radius: root.dims.elementRadius
        color: root.colors.surfaceContainerHigh
        border.color: root.colors.primary.alpha(0.3)
        border.width: 1
    }

    enter: Transition {
        ParallelAnimation {
            NumberAnimation {
                property: "opacity"
                from: 0.0
                to: 1.0
                duration: 150
                easing.type: Easing.OutQuad
            }
            NumberAnimation {
                property: "scale"
                from: 0.8
                to: 1.0
                duration: 200
                easing.type: Easing.OutBack
            }
        }
    }

    exit: Transition {
        ParallelAnimation {
            NumberAnimation {
                property: "opacity"
                from: 1.0
                to: 0.0
                duration: 120
                easing.type: Easing.InQuad
            }
            NumberAnimation {
                property: "scale"
                from: 1.0
                to: 0.9
                duration: 120
                easing.type: Easing.InQuad
            }
        }
    }

    contentItem: ColumnLayout {
        id: menuColumn
        spacing: 4
        focus: true

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Down) {
                root.moveHighlight(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Up) {
                root.moveHighlight(-1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.activateHighlighted();
                event.accepted = true;
            }
        }

        ContextMenuItem {
            iconText: "󰐊"
            label: qsTr("Open")
            isActive: root.highlightedIndex === 0
            onHovered: root.highlightedIndex = 0
            onClicked: root.activateAction(0)
        }

        ContextMenuItem {
            iconText: "󰗊"
            label: qsTr("Open with C locale")
            isActive: root.highlightedIndex === 1
            onHovered: root.highlightedIndex = 1
            onClicked: root.activateAction(1)
        }

        ContextMenuItem { showDivider: true }

        ContextMenuItem {
            iconText: "󰦢"
            label: root.isFavorite ? qsTr("Remove from favorites") : qsTr("Add to favorites")
            isHighlighted: root.isFavorite
            isActive: root.highlightedIndex === 2
            onHovered: root.highlightedIndex = 2
            onClicked: root.activateAction(2)
        }

        ContextMenuItem {
            iconText: "󰋜"
            label: root.isPinnedToDock ? qsTr("Unpin from Dock") : qsTr("Pin to Dock")
            isHighlighted: root.isPinnedToDock
            isActive: root.highlightedIndex === 3
            onHovered: root.highlightedIndex = 3
            onClicked: root.activateAction(3)
        }
    }
}
