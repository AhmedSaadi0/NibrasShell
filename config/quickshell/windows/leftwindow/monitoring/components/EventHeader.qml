// windows/leftwindow/monitoring/components/EventHeader.qml

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "root:/themes"
import "root:/config/ConstValues.js" as C

Item {
    id: root

    property string eventType
    property string aiSource: ""
    property string eventTitle: ""
    property string eventValue
    property string eventSeverity
    property string eventTime
    property bool isExpanded: false
    property color stateColor

    readonly property var theme: ThemeManager.selectedTheme

    // أيقونة حسب نوع الحدث: فشل الطلبات تأخذ أيقونة المصدر، وغيره أيقونته الخاصة
    readonly property string eventGlyph: {
        if (eventType === "CPU")
            return "";
        if (eventType === "RAM")
            return "";
        if (eventType === "TEMP")
            return "";
        if (eventType === "AI")
            return aiFailureGlyph;
        return "";
    }

    // أيقونة فشل الطلب حسب المصدر (preset أو requestId)
    readonly property string aiFailureGlyph: {
        const kind = C.aiSourceKind(root.aiSource);
        if (kind === "weather")
            return "󰅟";
        if (kind === "todo")
            return "󰅎";
        if (kind === "boot_analysis" || kind === "boot_solutions")
            return "";
        if (kind === "action")
            return "󱁤";
        if (kind === "music")
            return "";
        if (kind === "idle_responses")
            return "󱚡";
        return "";
    }

    implicitHeight: headerRow.implicitHeight

    RowLayout {
        id: headerRow
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 12

        // Icon Box
        Rectangle {
            Layout.preferredWidth: 40
            Layout.preferredHeight: 40
            radius: theme.dimensions.elementRadius
            color: theme.colors.surfaceContainerHigh
            border.width: 1
            border.color: Qt.rgba(theme.colors.onSurfaceVariant.r, theme.colors.onSurfaceVariant.g, theme.colors.onSurfaceVariant.b, 0.12)
            Text {
                anchors.centerIn: parent
                text: root.eventGlyph
                font.family: theme.typography.iconFont
                font.pixelSize: 18
                color: stateColor
            }
        }

        // Text Info
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            RowLayout {
                spacing: 8
                Layout.fillWidth: true

                Text {
                    text: eventTitle !== "" ? eventTitle : (eventType + " Spike")
                    color: theme.colors.secondary
                    font.family: theme.typography.bodyFont
                    font.pixelSize: theme.typography.small + 2
                    font.bold: true
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Rectangle {
                    visible: eventSeverity === "CRITICAL"
                    height: 18
                    radius: theme.dimensions.shapeSmall
                    color: Qt.rgba(theme.colors.error.r, theme.colors.error.g, theme.colors.error.b, 0.18)
                    border.color: Qt.rgba(theme.colors.error.r, theme.colors.error.g, theme.colors.error.b, 0.5)
                    border.width: 1
                    Layout.preferredWidth: 54
                    Text {
                        anchors.centerIn: parent
                        text: "CRITICAL"
                        color: theme.colors.error
                        font.pixelSize: 9
                        font.bold: true
                    }
                }
            }

            Text {
                text: eventType === "AI" ? eventValue : (qsTr("Value") + ": " + eventValue)
                color: theme.colors.onSurfaceVariant
                font.family: theme.typography.bodyFont
                font.pixelSize: theme.typography.small + 1
                wrapMode: Text.WordWrap
            }
        }

        // Time and Expand Icon
        ColumnLayout {
            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
            spacing: 4

            Text {
                Layout.alignment: Qt.AlignRight
                text: eventTime
                color: theme.colors.onSurfaceVariant
                font.family: "Monospace"
                font.pixelSize: theme.typography.small
            }
            Text {
                Layout.alignment: Qt.AlignRight
                text: ""
                font.family: theme.typography.iconFont
                font.pixelSize: 16
                color: isExpanded ? theme.colors.primary : theme.colors.onSurfaceVariant
                rotation: isExpanded ? 180 : 0
                Behavior on rotation {
                    NumberAnimation {
                        duration: 250
                    }
                }
            }
        }
    }
}
