// windows/leftwindow/monitoring/components/DiskRow.qml
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

import "root:/themes"

// =============================================================================
//  صف قرص واحد: الماونت ← بروقرس عرضي (كم مستخدم) ← النسبة %
//  مكوّن خاص بكرت الأقراص — لا يستخدم أي مكوّن جدول
// =============================================================================
RowLayout {
    id: root

    // =========================================================================
    //  Public Properties
    // =========================================================================
    property string mount: "/"
    property real percent: 0
    property real usedGb: 0
    property real freeGb: 0
    property real totalGb: 0

    Layout.fillWidth: true
    Layout.preferredHeight: 30

    // لون التعبئة حسب الامتلاء: primary < 85% · secondary 85-93% · error > 93%
    readonly property color fillColor: {
        var colors = ThemeManager.selectedTheme.colors;
        if (root.percent >= 93) return colors.error;
        if (root.percent >= 85) return colors.secondary;
        return colors.primary;
    }

    // =========================================================================
    //  Content
    // =========================================================================

    // --- الماونت ---
    Text {
        Layout.preferredWidth: 100
        Layout.maximumWidth: 110

        text: root.mount
        font.pixelSize: ThemeManager.selectedTheme.typography.small
        color: ThemeManager.selectedTheme.colors.onSurface
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignLeft
    }

    // --- المسار (Track) ---
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 8

        radius: ThemeManager.selectedTheme.dimensions.shapeExtraSmall
        color: ThemeManager.selectedTheme.colors.surfaceContainer

        // --- التعبئة (Fill) ---
        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom

            width: parent.width * Math.min(root.percent / 100, 1)
            radius: parent.radius
            color: root.fillColor
        }
    }

    // --- النسبة المئوية ---
    Text {
        Layout.preferredWidth: 44

        text: Math.round(root.percent) + "%"
        font.pixelSize: ThemeManager.selectedTheme.typography.small
        color: ThemeManager.selectedTheme.colors.onSurfaceVariant
        horizontalAlignment: Text.AlignRight
    }

    // --- المستخدم / الفارغ بالجيجابايت ---
    Text {
        id: sizeText
        Layout.preferredWidth: 100

        text: root.usedGb.toFixed(1) + " / " + root.freeGb.toFixed(1) + " GB"
        font.pixelSize: ThemeManager.selectedTheme.typography.small
        color: ThemeManager.selectedTheme.colors.onSurfaceVariant
        horizontalAlignment: Text.AlignRight

        ToolTip.visible: sizeHover.hovered
        ToolTip.text: qsTr("Used: %1 GB · Free: %2 GB · Total: %3 GB")
            .arg(root.usedGb.toFixed(1))
            .arg(root.freeGb.toFixed(1))
            .arg((root.totalGb > 0 ? root.totalGb : root.usedGb + root.freeGb).toFixed(1))

        HoverHandler {
            id: sizeHover
        }
    }
}
