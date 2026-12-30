import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import "root:/themes"

Slider {
    id: control

    property color activeColor: ThemeManager.selectedTheme.colors.primary
    property color inactiveColor: ThemeManager.selectedTheme.colors.onSurfaceVariant.alpha(0.35)
    property real lineWidth: 4
    property real scrollStep: 0.05
    property bool enableChangeOnWheel: true

    from: 0.0
    to: 1.0

    handle: Item {
        width: 0
        height: 0
    }

    background: Rectangle {
        x: control.leftPadding
        y: control.topPadding + control.availableHeight / 2 - height / 2
        implicitWidth: 200
        implicitHeight: control.lineWidth
        width: control.availableWidth
        height: implicitHeight
        radius: height / 2
        color: control.inactiveColor

        Rectangle {
            width: control.visualPosition * parent.width
            height: parent.height
            color: control.activeColor
            radius: height / 2
        }
    }

    MouseArea {
        acceptedButtons: Qt.NoButton
        anchors.fill: parent
        enabled: control.enableChangeOnWheel
        onWheel: event => {
            // احفظ القيمة قبل التعديل ثم أطلق moved() فقط إذا تغيّرت فعلياً،
            // حتى تستجيب الواجهات التي تعتمد على onMoved بعد إزالة onValueChanged،
            // ومن دون إخطار زائد عند الحدين from/to.
            const prev = control.value;
            if (event.angleDelta.y > 0) {
                control.value = Math.min(control.to, control.value + control.scrollStep);
            } else {
                control.value = Math.max(control.from, control.value - control.scrollStep);
            }
            if (control.value !== prev)
                control.moved();
        }
    }
}
