import QtQuick
import QtQuick.Layouts
import Quickshell
// import QtQuick.Controls
// import QtQuick.Controls.Material
// import QtQuick.Shapes 1.15

import "root:/themes"
import "root:/services"
import "root:/components"
import "root:/windows/smart_capsule/logic"

Item {
    id: root

    // ============================================================
    //  1. CONFIGURATION (Style from ThemeManager)
    // ============================================================
    QtObject {
        id: uiStyle

        // الثيم قد لا يكون جاهزاً أثناء الإقلاع/إعادة التحميل؛ نمنع تمرير undefined
        // إلى خصائص color/string (كان يسبب تحذيرات Unable to assign [undefined])
        readonly property bool themeColorsReady: !!(ThemeManager.selectedTheme && ThemeManager.selectedTheme.colors)

        property color textPrimary: {
            if (!themeColorsReady)
                return "transparent";
            const c = CapsuleManager.fgColor;
            return (c !== undefined) ? c : ThemeManager.selectedTheme.colors.onPrimary;
        }
        property color textSecondary: textPrimary.alpha(0.7)
        property color bgSurface: textPrimary.alpha(0.1)
        property color bgHover: textPrimary.alpha(0.2)
        property color bgActive: textPrimary.alpha(0.3)

        property string iconFont: {
            const t = ThemeManager.selectedTheme;
            const f = (t && t.typography) ? t.typography.iconFont : "";
            return (f && typeof f === "string") ? f : "";
        }
        property int fontSizeTitle: 15
        property int fontSizeSub: 13
        property int fontSizeTiny: 10
        property real radius: {
            const t = ThemeManager.selectedTheme;
            return (t && t.dimensions) ? t.dimensions.elementRadius : 0;
        }
    }

    // ============================================================
    //  2. LOGIC & STATE (Bound to MusicService)
    // ============================================================

    readonly property bool hasPlayer: MusicService.hasPlayer
    readonly property bool isPlaying: MusicService.isPlaying
    readonly property string title: MusicService.title
    readonly property string artist: MusicService.artist
    readonly property string coverArt: MusicService.coverArt
    readonly property string identity: MusicService.activePlayer ? MusicService.activePlayer.identity : "Media Player"

    property var player: MusicService.activePlayer

    readonly property double progress: MusicService.progress
    readonly property double position: MusicService.position
    readonly property double length: MusicService.length

    property bool isScrubbing: seekSlider.pressed

    // --- قائمة اختيار المشغّلات (عرض داخلي inline — بلا Popup/Menu) ---
    property bool playerListOpen: false
    readonly property bool hasMultiplePlayers: MusicService.players.length > 1

    // نقطة الإغلاق الوحيدة؛ تُستدعى أيضاً من ExpandedCard عند طيّ الكبسولة
    // (لأن visible هنا لا يتغيّر عند إخفاء الأب).
    function closePlayerList() {
        playerListOpen = false;
    }

    // إغلاق تلقائي عند إخفاء/إغلاق MediaExpanded (تغيير التبويب مثلاً)
    onVisibleChanged: {
        if (!visible)
            closePlayerList();
    }

    // إغلاق تلقائي إذا بقي مشغّل واحد أو أقل (أُغلق التبويب/المشغّل الإضافي)
    Connections {
        target: MusicService
        function onPlayersChanged() {
            if (MusicService.players.length <= 1)
                closePlayerList();
            root.refreshPlayerIcons();
        }
    }

    // اسم أيقونة المشغّل: من DesktopEntry إن وُجد (مثل نمط Dock)،
    // وإلا desktopEntry نفسه (عادة يطابق اسم أيقونة الثيم)، ثم identity.
    function playerIconName(p) {
        if (!p)
            return "application-x-executable";
        const de = (p.desktopEntry || "").trim();
        if (de && typeof DesktopEntries !== "undefined" && DesktopEntries) {
            let entry = DesktopEntries.byId(de);
            if (!entry && de.indexOf(".desktop") === -1)
                entry = DesktopEntries.byId(de + ".desktop");
            if (!entry) {
                const apps = DesktopEntries.applications.values;
                const lower = de.toLowerCase();
                for (let i = 0; i < apps.length; i++) {
                    if (apps[i] && apps[i].id && apps[i].id.toLowerCase() === lower) {
                        entry = apps[i];
                        break;
                    }
                }
            }
            if (entry && entry.icon)
                return entry.icon;
        }
        if (de)
            return de;
        const ident = (p.identity || "").trim().toLowerCase();
        return ident !== "" ? ident : "application-x-executable";
    }

    // طلب حلّ أيقونات كل المشغّلين الحاليين من IconService (ثم يتحدّث عبر iconUpdateTrigger).
    function refreshPlayerIcons() {
        const ps = MusicService.players;
        if (!ps || ps.length === 0)
            return;
        const names = [];
        for (let i = 0; i < ps.length; i++) {
            const n = root.playerIconName(ps[i]);
            if (n && names.indexOf(n) === -1)
                names.push(n);
        }
        if (names.length > 0)
            IconService.requestResolve(names);
    }

    Component.onCompleted: refreshPlayerIcons()

    // مسار النقر على صف مشغّل: اختيار يدوي + إغلاق القائمة.
    function onPlayerRowClicked(p) {
        MusicService.selectPlayerManually(p);
        closePlayerList();
    }

    // تدوير الاختيار يدوياً بدون فتح القائمة: +1 التالي، -1 السابق.
    function cyclePlayer(step) {
        const ps = MusicService.players;
        if (!ps || ps.length <= 1)
            return;
        let idx = -1;
        for (let i = 0; i < ps.length; i++) {
            if (MusicService.playerKey(ps[i]) === MusicService.activeKey) {
                idx = i;
                break;
            }
        }
        if (idx === -1)
            idx = step > 0 ? -1 : 0;
        const nextIdx = (idx + step + ps.length) % ps.length;
        MusicService.selectPlayerManually(ps[nextIdx]);
    }

    implicitHeight: 170
    implicitWidth: 300

    Timer {
        interval: 1000
        running: root.isPlaying && !root.isScrubbing
        repeat: true
        onTriggered: if (root.player)
            root.player.positionChanged()
    }

    function formatTime(seconds) {
        if (!seconds || seconds <= 0)
            return "0:00";
        let m = Math.floor(seconds / 60);
        let s = Math.floor(seconds % 60);
        return m + ":" + (s < 10 ? "0" + s : s);
    }

    // ============================================================
    //  3. COMPONENTS (Local Components)
    // ============================================================

    // --- مكون النص المتحرك (Queue Text) ---
    component QueueText: Item {
        property string text: ""
        property font font
        property color color
        property bool fontBold: false
        property int pixelSize: 12
        property var capitalization: Font.MixedCase
        property real opacityValue: 1.0

        Layout.fillWidth: true
        implicitHeight: currentText.implicitHeight
        clip: true

        Item {
            id: slideContainer
            height: parent.height
            width: parent.width * 2
            x: 0

            Text {
                id: currentText
                width: parent.width / 2
                height: parent.height
                text: parent.parent.text
                font: parent.parent.font
                color: parent.parent.color
                elide: Text.ElideRight
                // font.bold: parent.parent.fontBold
                // font.pixelSize: parent.parent.pixelSize
                // font.capitalization: parent.parent.capitalization
                verticalAlignment: Text.AlignVCenter
                opacity: parent.parent.opacityValue
            }

            Text {
                id: nextText
                x: parent.width / 2
                width: parent.width / 2
                height: parent.height
                font: currentText.font
                color: currentText.color
                elide: currentText.elide
                // font.bold: currentText.font.bold
                // font.pixelSize: currentText.font.pixelSize
                // font.capitalization: currentText.font.capitalization
                verticalAlignment: Text.AlignVCenter
                opacity: currentText.opacity
            }

            NumberAnimation {
                id: slideAnim
                target: slideContainer
                property: "x"
                to: -root.width
                duration: 400
                easing.type: Easing.OutCirc
                onFinished: {
                    currentText.text = nextText.text;
                    slideContainer.x = 0;
                }
            }
        }

        onTextChanged: {
            if (currentText.text !== text) {
                nextText.text = text;
                slideAnim.to = -width;
                slideAnim.start();
            }
        }
    }

    // --- زر التشغيل المتحول (Morphing Play Button) ---
    component MorphPlayButton: MouseArea {
        property bool playing: false
        property color iconColor: (ThemeManager.selectedTheme && ThemeManager.selectedTheme.colors) ? ThemeManager.selectedTheme.colors.onSurface : "transparent"

        implicitWidth: 50
        implicitHeight: 40
        hoverEnabled: true

        Rectangle {
            anchors.fill: parent
            color: parent.pressed ? uiStyle.bgActive : (parent.containsMouse ? uiStyle.bgHover : uiStyle.bgSurface)
            radius: uiStyle.radius
            Behavior on color {
                ColorAnimation {
                    duration: 150
                }
            }
        }

        Item {
            anchors.centerIn: parent
            width: 20
            height: 20
            clip: true

            // Pause Icon
            Item {
                anchors.fill: parent
                opacity: playing ? 1 : 0
                rotation: playing ? 0 : -90
                Behavior on opacity {
                    NumberAnimation {
                        duration: 250
                    }
                }
                Behavior on rotation {
                    NumberAnimation {
                        duration: 400
                        easing.type: Easing.OutBack
                    }
                }

                Rectangle {
                    x: 5
                    height: 16
                    width: 4
                    y: 2
                    color: iconColor
                    radius: 1
                }
                Rectangle {
                    x: 13
                    height: 16
                    width: 4
                    y: 2
                    color: iconColor
                    radius: 1
                }
            }

            // Play Icon
            Text {
                anchors.centerIn: parent
                text: ""
                font.family: uiStyle.iconFont
                font.pixelSize: 20
                color: iconColor
                opacity: playing ? 0 : 1
                rotation: playing ? 90 : 0
                Behavior on opacity {
                    NumberAnimation {
                        duration: 250
                    }
                }
                Behavior on rotation {
                    NumberAnimation {
                        duration: 400
                        easing.type: Easing.OutBack
                    }
                }
            }
        }
    }

    // ============================================================
    //  4. VISUAL LAYOUT
    // ============================================================

    RowLayout {
        anchors.fill: parent
        anchors.margins: 15
        spacing: 15

        // --- Cover Art ---
        Rectangle {
            Layout.preferredHeight: 130
            Layout.preferredWidth: 130
            Layout.alignment: Qt.AlignVCenter
            radius: uiStyle.radius
            color: uiStyle.bgSurface
            clip: true

            Image {
                id: albumImage
                anchors.fill: parent
                source: root.coverArt
                fillMode: Image.PreserveAspectCrop

                onSourceChanged: {
                    scale = 1.1;
                    opacity = 0;
                }
                onStatusChanged: {
                    if (status === Image.Ready)
                        imageAppearAnim.start();
                }

                ParallelAnimation {
                    id: imageAppearAnim
                    NumberAnimation {
                        target: albumImage
                        property: "opacity"
                        to: 1
                        duration: 500
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: albumImage
                        property: "scale"
                        to: 1.0
                        duration: 500
                        easing.type: Easing.OutCubic
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                visible: albumImage.status !== Image.Ready || root.coverArt === ""
                text: "󰝚"
                font.family: uiStyle.iconFont
                font.pixelSize: 40
                color: uiStyle.textPrimary
                opacity: 0.5
            }
        }

        // --- Right Section (Info & Controls) ---
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 0

            // 1. Info Block: اسم المشغّل + الأزرار في سطر واحد، ثم العنوان والفنان بعرض كامل
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                // الأزرار تأخذ عرضها من سطر اسم المشغّل فقط
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    QueueText {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: root.identity
                        pixelSize: 9
                        color: uiStyle.textSecondary
                        opacityValue: 0.8
                        fontBold: true
                        capitalization: Font.AllUppercase
                    }

                    // مجموعة أزرار المشغّلات: [السابق] [فتح القائمة] [التالي]
                    Row {
                        id: playerSwitcher
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                        spacing: 1
                        visible: root.hasMultiplePlayers

                        // السابق
                        MButton {
                            width: 20
                            height: 26
                            text: "󰒮"
                            font.family: uiStyle.iconFont
                            font.pixelSize: 13
                            normalBackground: "transparent"
                            normalForeground: uiStyle.textSecondary
                            onClicked: root.cyclePlayer(-1)
                        }

                        // الوسط: فتح قائمة المشغّلات + شارة العدد
                        Item {
                            width: 26
                            height: 26

                            MButton {
                                id: playerSwitcherButton
                                anchors.centerIn: parent
                                width: 24
                                height: 24
                                text: "󰌳"
                                font.family: uiStyle.iconFont
                                font.pixelSize: 14
                                normalBackground: "transparent"
                                normalForeground: uiStyle.textSecondary
                                onClicked: root.playerListOpen = !root.playerListOpen
                            }

                            // شارة عدد المشغّلات (زاوية الزر — بلا MouseArea فلا تحجب نقره)
                            Rectangle {
                                anchors.right: parent.right
                                anchors.top: parent.top
                                height: 13
                                width: switcherCountText.implicitWidth + 7
                                radius: 6.5
                                color: uiStyle.bgActive
                                visible: root.hasMultiplePlayers

                                Text {
                                    id: switcherCountText
                                    anchors.centerIn: parent
                                    text: MusicService.players.length
                                    font.pixelSize: 8
                                    font.bold: true
                                    color: uiStyle.textPrimary
                                }
                            }
                        }

                        // التالي
                        MButton {
                            width: 20
                            height: 26
                            text: "󰒭"
                            font.family: uiStyle.iconFont
                            font.pixelSize: 13
                            normalBackground: "transparent"
                            normalForeground: uiStyle.textSecondary
                            onClicked: root.cyclePlayer(1)
                        }
                    }
                }

                // العنوان والفنان بعرض ككامل الكتلة (يمتدان تحت الأزرار)
                QueueText {
                    Layout.fillWidth: true
                    text: root.title
                    fontBold: true
                    pixelSize: 14
                    color: uiStyle.textPrimary
                }

                QueueText {
                    Layout.fillWidth: true
                    text: root.artist
                    pixelSize: 12
                    color: uiStyle.textSecondary
                }
            }

            // Spacer
            Item {
                Layout.fillHeight: true
            }

            // 2. Progress Slider
            ColumnLayout {
                Layout.fillWidth: true
                spacing: -5

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: root.formatTime(root.position)
                        font.pixelSize: 9
                        color: uiStyle.textSecondary
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                    Text {
                        text: root.formatTime(root.length)
                        font.pixelSize: 9
                        color: uiStyle.textSecondary
                    }
                }

                FlatSlider {
                    id: seekSlider
                    Layout.fillWidth: true
                    Layout.preferredHeight: 10

                    value: (!pressed) ? root.progress : value
                    enableChangeOnWheel: false

                    onMoved: {
                        if (root.player && root.player.canSeek) {
                            if (root.player.positionSupported)
                                root.player.position = value * root.player.length;
                            else
                                root.player.seek((value * root.player.length) - root.player.position);
                            root.player.positionChanged();
                        }
                    }

                    activeColor: uiStyle.textPrimary
                    inactiveColor: uiStyle.bgSurface
                    lineWidth: 4
                }
            }

            // 3. Controls (Media Buttons & Volume)
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 5
                spacing: 10

                // Media Buttons
                RowLayout {
                    spacing: 15

                    MButton {
                        text: ""
                        font.family: uiStyle.iconFont
                        font.pixelSize: 18
                        implicitWidth: 30
                        implicitHeight: 30
                        normalBackground: "transparent"
                        normalForeground: uiStyle.textPrimary
                        // enabled: root.player && root.player.canGoPrevious
                        opacity: enabled ? 1 : 0.5
                        onClicked: MusicService.previous()
                    }

                    MorphPlayButton {
                        playing: root.isPlaying
                        iconColor: uiStyle.textPrimary
                        // enabled: root.player && root.player.canTogglePlaying
                        onClicked: MusicService.toggle()
                    }

                    MButton {
                        text: ""
                        font.family: uiStyle.iconFont
                        font.pixelSize: 18
                        implicitWidth: 30
                        implicitHeight: 30
                        normalBackground: "transparent"
                        normalForeground: uiStyle.textPrimary
                        // enabled: root.player && root.player.canGoNext
                        opacity: enabled ? 1 : 0.5
                        onClicked: MusicService.next()
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                // Volume Control (Using SystemService)
                RowLayout {
                    spacing: 10

                    Text {
                        text: Audio.muted ? "" : (Audio.volume > 0.5 ? "" : "")
                        font.family: uiStyle.iconFont
                        font.pixelSize: 14
                        color: uiStyle.textSecondary
                        MouseArea {
                            anchors.fill: parent
                            onClicked: Audio.toggleMute()
                        }
                    }

                    FlatSlider {
                        id: volSlider
                        Layout.preferredWidth: 50
                        Layout.preferredHeight: 20

                        Component.onCompleted: volSlider.value = Audio.volume
                        Connections {
                            target: Audio
                            function onVolumeChanged() {
                                if (!volSlider.pressed && Math.abs(volSlider.value - Audio.volume) > 0.01) {
                                    volSlider.value = Audio.volume;
                                }
                            }
                        }
                        // مصدر الكتابة الوحيد: نية صريحة من المستخدم أثناء السحب.
                        // لا تستدعِ setVolume من onValueChanged — فهو يُطلق أيضاً عند
                        // الإخطارات الآتية من PipeWire، فينشأ binding loop.
                        onMoved: Audio.setVolume(value)
                        activeColor: uiStyle.textSecondary
                        inactiveColor: uiStyle.bgSurface
                        lineWidth: 4
                    }
                }
            }
        }
    }

    // ============================================================
    //  5. قائمة اختيار المشغّلات — عرض داخلي يغطي محتوى البطاقة
    //     (بلا Popup/Menu تجنّباً لقصّ المحتوى وتعارض focus/hover في Wayland)
    // ============================================================
    Rectangle {
        id: playerListOverlay
        anchors.fill: parent
        anchors.margins: 6
        z: 30
        radius: uiStyle.radius
        color: CapsuleManager.bgColor1.alpha(0.96)
        border.color: uiStyle.textPrimary.alpha(0.15)
        border.width: 1
        opacity: root.playerListOpen ? 1 : 0
        visible: opacity > 0
        clip: true

        Behavior on opacity {
            NumberAnimation {
                duration: 160
            }
        }

        // حاجز خلفي: يمنع تسرّب النقر/العجلة إلى عناصر التحكم تحت القائمة
        // (الزر، المؤشّر، الصوت)، والنقر على الفراغ يغلق القائمة.
        MouseArea {
            anchors.fill: parent
            enabled: root.playerListOpen
            acceptedButtons: Qt.AllButtons
            onClicked: root.closePlayerList()
            onWheel: event => {
                event.accepted = true;
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 8

            // الترويسة: العنوان + زر الإغلاق
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    text: "Players"
                    font.pixelSize: 11
                    font.bold: true
                    color: uiStyle.textSecondary
                }

                Item {
                    Layout.fillWidth: true
                }

                MButton {
                    implicitWidth: 20
                    implicitHeight: 20
                    text: "✕"
                    font.pixelSize: 11
                    normalBackground: "transparent"
                    normalForeground: uiStyle.textSecondary
                    onClicked: root.closePlayerList()
                }
            }

            // قائمة المشغّلات (قابلة للتمرير عند العدد الكبير)
            Flickable {
                id: playerListFlick
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: playerListColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                Column {
                    id: playerListColumn
                    width: playerListFlick.width
                    spacing: 3

                    Repeater {
                        model: MusicService.players

                        delegate: Rectangle {
                            id: playerRow
                            width: playerListColumn.width
                            // 44 = 3 علوي + 20 عنوان + 2 فاصل + 16 فرعي + 3 سفلي
                            height: 44
                            radius: uiStyle.radius
                            readonly property string rowKey: MusicService.playerKey(modelData)
                            readonly property string iconName: root.playerIconName(modelData)
                            readonly property bool isActiveRow: MusicService.activeKey === rowKey
                            onIconNameChanged: {
                                if (iconName)
                                    IconService.requestResolve([iconName]);
                            }
                            color: rowHover.containsMouse ? uiStyle.bgHover : (isActiveRow ? uiStyle.bgActive : "transparent")

                            Behavior on color {
                                ColorAnimation {
                                    duration: 120
                                }
                            }

                            // شريط جانبي يميز المشغّل النشط
                            Rectangle {
                                visible: playerRow.isActiveRow
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.topMargin: 6
                                anchors.bottomMargin: 6
                                width: 3
                                radius: 1.5
                                color: uiStyle.textPrimary
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 6

                                // أيقونة التطبيق (تُحلّ عبر IconService مع fallback آمن)
                                IconImage {
                                    iconSize: 18
                                    Layout.preferredWidth: 18
                                    Layout.preferredHeight: 18
                                    Layout.alignment: Qt.AlignVCenter
                                    source: {
                                        let trigger = IconService.iconUpdateTrigger;
                                        return IconService.getCached(playerRow.iconName);
                                    }
                                }

                                // مؤشّر التشغيل (للمشغّلات التي تعمل الآن)
                                // opacity بدل visible: يحفظ مكان العنصر في التخطيط دائماً
                                // (توسيط رأسي مضمون وتصطفّف العناوين بثبات)
                                Text {
                                    opacity: modelData.isPlaying === true ? 1 : 0
                                    text: "󰐊"
                                    font.family: uiStyle.iconFont
                                    font.pixelSize: 11
                                    color: uiStyle.textPrimary
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                // الكتلة موسّطة رأسياً: هامش علوي = هامش سفلي تلقائياً
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        text: (modelData.identity && modelData.identity !== "") ? modelData.identity
                                              : ((modelData.desktopEntry && modelData.desktopEntry !== "") ? modelData.desktopEntry : "Player")
                                        font.pixelSize: 11
                                        color: uiStyle.textPrimary
                                        elide: Text.ElideRight
                                    }

                                    // عنوان المقطع الحالي — يميّز تبويبات المتصفح متشابهة الاسم
                                    Text {
                                        Layout.fillWidth: true
                                        visible: (modelData.trackTitle || "") !== ""
                                        text: modelData.trackTitle || ""
                                        font.pixelSize: 9
                                        color: uiStyle.textSecondary
                                        elide: Text.ElideRight
                                    }
                                }

                                // علامة النشط الحالي
                                Text {
                                    opacity: playerRow.isActiveRow ? 1 : 0
                                    text: "󰄬"
                                    font.family: uiStyle.iconFont
                                    font.pixelSize: 12
                                    color: uiStyle.textPrimary
                                    Layout.alignment: Qt.AlignVCenter
                                }
                            }

                            MouseArea {
                                id: rowHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.onPlayerRowClicked(modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
