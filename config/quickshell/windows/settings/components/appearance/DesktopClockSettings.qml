// windows/settings/DesktopClockSettings.qml

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Qt.labs.platform

import "root:/components"
import "root:/components/settings"
import "root:/config"
import "root:/themes"
import "root:/windows/settings/components"

BaseThemeSettings {
    id: root

    // --- Header ---
    title: qsTr("Desktop & Clock Settings")
    icon: ""

    // --- Local State ---
    property bool localEnabled: true
    property string localFont: ""
    property string localFormat: ""
    property string localLocale: ""

    property bool localUseThemeColor: true
    property color localColor: ThemeManager.selectedTheme.colors.primary
    property bool localGlowEnabled: false
    property color localGlowColor: "#FFFFFF"
    property real localGlowIntensity: 0.65
    // توافقية — إبقاء الأسماء القديمة كـ alias للكاش القديم
    property alias localShadowEnabled: root.localGlowEnabled
    property alias localShadowColor: root.localGlowColor

    property bool localDepthEnabled: false
    property string localDepthModel: "u2net"
    property string localOverlayPath: ""

    property bool alphaMatting: false
    property int foregroundThreshold: 240
    property int backgroundThreshold: 10
    property int erodeSize: 10
    property bool isCreatingOverlayImage: false

    // نص الساعة الفعلي (نفس التنسيق واللغة المختارين) لعرضه في معاينة منتقي الخطوط
    property string clockPreviewText: {
        try {
            return new Date().toLocaleString(Qt.locale(root.localLocale), root.localFormat);
        } catch (e) {
            return "12:00";
        }
    }

    signal createOverlayImageButtonClicked(var data)

    function clearUnusedCache() {
        if (!App.pathsReady || App.pythonPath === "") {
            console.warn("[DesktopClockSettings] Skipping cache cleanup: paths not ready or python missing");
            return;
        }
        ThemeManager.cleardUnusedOverlayImages();
    }

    function syncFromTheme() {
        // General
        localEnabled = theme._desktopClockEnabled;
        localFont = theme._desktopClockFont;
        localFormat = theme._desktopClockFormat;
        localLocale = theme._desktopClockLocal;

        // Appearance
        localUseThemeColor = theme._desktopClockUseThemeColor;
        localColor = theme._desktopClockColor !== undefined ? theme._desktopClockColor : theme.colors.primary;
        // توهج — مع fallback للظل القديم
        localGlowEnabled = theme._desktopClockGlowEnabled ?? theme._desktopClockShadowEnabled ?? false;
        localGlowColor = theme._desktopClockGlowColor ?? theme._desktopClockShadowColor ?? "#FFFFFF";
        if (localGlowColor !== undefined && typeof localGlowColor === 'string') localGlowColor = localGlowColor;
        localGlowIntensity = theme._desktopClockGlowIntensity ?? 0.65;

        // Depth
        localDepthEnabled = theme._desktopClockDepthEffectEnabled;
        localDepthModel = theme._desktopClockDepthModel;
        localOverlayPath = theme._desktopClockDepthOverlayPath;
    }

    function serializeData() {
        return {
            "_desktopClockEnabled": localEnabled,
            "_desktopClockFont": localFont,
            "_desktopClockFormat": localFormat,
            "_desktopClockLocal": localLocale,
            "_desktopClockUseThemeColor": localUseThemeColor,
            "_desktopClockColor": localColor.toString(),
            "_desktopClockGlowEnabled": localGlowEnabled,
            "_desktopClockGlowColor": localGlowColor.toString(),
            "_desktopClockGlowIntensity": localGlowIntensity,
            "_desktopClockDepthEffectEnabled": localDepthEnabled,
            "_desktopClockDepthModel": localDepthModel,
            "_desktopClockDepthOverlayPath": localOverlayPath
        };
    }

    Connections {
        target: ThemeManager
        function onSelectedThemeUpdated() {
            if (!root.isLoading)
                refresh(false);
        }

        function onCreatingOverlayImageStarted() {
            depthEffectUi.enabled = false;
        }
        function onCreatingOverlayImageFinished(newPath) {
            depthEffectUi.enabled = true;
            refresh();
        }
    }

    // --- Dialogs ---
    FontPickerDialog {
        id: fontPicker
        property string snapshotFont: ""
        previewText: root.clockPreviewText

        // أثناء فتح المنتقي: معاينة فورية لخط الساعة (دون مؤقت/أنيميشن)
        onOpened: {
            console.info("[Settings] picker opened -> previewing ON");
            ThemeManager.setClockFontPreviewing(true);
        }
        onClosed: {
            console.info("[Settings] picker closed -> previewing OFF");
            ThemeManager.setClockFontPreviewing(false);
        }

        // معاينة حية: ربط مباشر بخط الساعة + تحديث الذاكرة فقط — لا نظام، لا M3، لا وولبيبر، لا حفظ
        onFontPreviewed: family => {
            console.info("[Settings] onFontPreviewed ->", family);
            if (root.isLoading)
                return;
            root.localFont = family;
            ThemeManager.setClockPreviewFont(family);
            ThemeManager.updateThemePropertyOnly({"_desktopClockFont": family}, false);
        }

        // الحفظ النهائي يحدث فقط عند الضغط على Apply
        onFontSelected: family => {
            if (root.isLoading)
                return;
            root.localFont = family;
            ThemeManager.updateThemePropertyOnly({"_desktopClockFont": family}, true);
        }

        // الإلغاء: إرجاع الخط السابق في الذاكرة (دون حفظ)
        onCanceled: {
            if (root.isLoading)
                return;
            ThemeManager.updateThemePropertyOnly({"_desktopClockFont": fontPicker.snapshotFont}, false);
        }
    }

    ColorDialog {
        id: colorDialog
        property string target: "main"
        onAccepted: {
            if (target === "main") {
                root.localColor = color;
                root.applySingleProperty("_desktopClockColor", color.toString());
            } else if (target === "glow") {
                root.localGlowColor = color;
                root.applySingleProperty("_desktopClockGlowColor", color.toString());
            }
        }
    }

    FileDialog {
        id: fileDialog
        nameFilters: ["Images (*.png *.jpg *.jpeg)"]
        onAccepted: {
            var path = file.toString();
            if (path.startsWith("file://"))
                path = path.substring(7);
            if (!App.pathsReady) {
                console.warn("[DesktopClockSettings] Skipping overlay path apply: paths not ready");
                return;
            }
            root.localOverlayPath = path;
            root.applySingleProperty("_desktopClockDepthOverlayPath", path);
        }
    }

    // --- Content ---
    ColumnLayout {
        Layout.preferredWidth: 590
        spacing: 15

        // --- Enable Switch (kept separate, not in SectionCard) ---
        SettingSwitch {
            id: _clockEnabledSwitch
            label: qsTr("Enable Desktop Clock")
            isChecked: root.localEnabled
            font.bold: true
            font.pixelSize: root.typ("heading3Size", 18)
            onIsCheckedChanged: {
                if (root.isLoading)
                    return;
                root.localEnabled = isChecked;
                root.applySingleProperty("_desktopClockEnabled", isChecked);
            }
        }

        Controls.Label {
            text: qsTr("Display a customizable clock on the desktop.")
            font.pixelSize: root.typ("small", 12)
            color: root.theme.colors.onSurfaceVariant
            wrapMode: Text.WordWrap
            Layout.preferredWidth: 500
        }

        // --- Depth Effect Section ---
        SectionCard {
            id: depthEffectUi
            title: qsTr("Depth Effect")
            Layout.fillWidth: true
            enabled: root.localEnabled

            SettingSwitch {
                label: qsTr("Enable depth effect")
                isChecked: root.localDepthEnabled
                font.bold: true
                onIsCheckedChanged: {
                    if (root.isLoading)
                        return;
                    root.localDepthEnabled = isChecked;
                    root.applySingleProperty("_desktopClockDepthEffectEnabled", isChecked);
                }
            }

            ColumnLayout {
                enabled: root.localDepthEnabled
                Layout.fillWidth: true

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 15

                    ColumnLayout {
                        Layout.fillWidth: true
                        Controls.Label {
                            text: qsTr("Model")
                            font.bold: true
                        }
                        SettingsComboBox {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30
                            model: ["u2net", "isnet-general-use"]
                            Component.onCompleted: currentIndex = find(root.localDepthModel)
                            onCurrentTextChanged: {
                                if (root.isLoading)
                                    return;
                                root.localDepthModel = currentText;
                                root.applySingleProperty("_desktopClockDepthModel", currentText);
                            }
                        }
                    }

                    MButton {
                        Layout.preferredHeight: 30
                        Layout.preferredWidth: 180
                        Layout.alignment: Qt.AlignBottom
                        text: "Create Overlay Image"
                        iconText: "󰙴"
                        enabled: !root.isCreatingOverlayImage
                        highlighted: true
                        textPreferredWidth: 4
                        iconPreferredWidth: 1
                        onClicked: {
                            if (!App.pathsReady || App.pythonPath === "") {
                                console.warn("[DesktopClockSettings] Skipping overlay creation: paths not ready or python missing");
                                return;
                            }
                            const wallpaper = ThemeManager.currentWallpaper;

                            const data = {
                                wallpaper: wallpaper,
                                model: root.localDepthModel,
                                alphaMatting: root.alphaMatting,
                                foregroundThreshold: root.foregroundThreshold,
                                backgroundThreshold: root.backgroundThreshold,
                                erodeSize: root.erodeSize
                            };
                            root.createOverlayImageButtonClicked(data);
                            ThemeManager.requestCreateOverlayImage(data);
                        }
                    }
                }

                SettingSwitch {
                    id: _alphaMattingSwitch
                    label: "Alpha Matting"
                    isChecked: root.alphaMatting
                    Layout.topMargin: 10
                    onIsCheckedChanged: root.alphaMatting = isChecked
                }

                ColumnLayout {
                    enabled: _alphaMattingSwitch.isChecked
                    Layout.fillWidth: true
                    Layout.leftMargin: 10
                    Layout.rightMargin: 10
                    spacing: 10

                    SliderWithLabel {
                        label: qsTr("Background Threshold")
                        from: 0
                        to: 255
                        stepSize: 1
                        decimals: 0
                        value: root.backgroundThreshold
                        onEditingFinished: val => root.backgroundThreshold = parseInt(val)
                    }

                    SliderWithLabel {
                        label: qsTr("Foreground Threshold")
                        from: 0
                        to: 255
                        stepSize: 1
                        decimals: 0
                        value: root.foregroundThreshold
                        onEditingFinished: val => root.foregroundThreshold = parseInt(val)
                    }

                    SliderWithLabel {
                        label: qsTr("Erode Size")
                        from: 0
                        to: 50
                        stepSize: 1
                        decimals: 0
                        value: root.erodeSize
                        onEditingFinished: val => root.erodeSize = parseInt(val)
                    }
                }

                // Overlay Path
                Controls.Label {
                    text: qsTr("Overlay image path")
                    font.bold: true
                    Layout.topMargin: 10
                }
                RowLayout {
                    Layout.fillWidth: true
                    EditableField {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        Layout.minimumWidth: 50
                        text: root.localOverlayPath
                        selectedTheme: root.theme
                        onEditingFinished: {
                            if (root.isLoading)
                                return;
                            if (!App.pathsReady) {
                                console.warn("[DesktopClockSettings] Skipping overlay path apply: paths not ready");
                                return;
                            }
                            root.localOverlayPath = text;
                            root.applySingleProperty("_desktopClockDepthOverlayPath", text);
                        }
                    }
                    MButton {
                        text: ""
                        Layout.preferredHeight: 30
                        Layout.preferredWidth: 40
                        font.family: root.theme ? root.theme.typography.iconFont : ""
                        onClicked: fileDialog.open()
                    }
                }
            }
        }

        // --- General Section ---
        SectionCard {
            title: qsTr("General")
            Layout.fillWidth: true
            enabled: root.localEnabled

            // Font
            Controls.Label {
                text: qsTr("Font")
                font.bold: true
            }
            RowLayout {
                Layout.fillWidth: true
                EditableField {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    Layout.minimumWidth: 50
                    text: root.localFont
                    selectedTheme: root.theme
                    onEditingFinished: {
                        if (root.isLoading)
                            return;
                        root.localFont = text;
                        ThemeManager.updateThemePropertyOnly({"_desktopClockFont": text}, true);
                    }
                }
                MButton {
                    text: ""
                    Layout.preferredHeight: 30
                    Layout.preferredWidth: 40
                    font.family: root.theme ? root.theme.typography.iconFont : ""
                    onClicked: {
                        fontPicker.snapshotFont = root.localFont;
                        fontPicker.currentFont = root.localFont;
                        fontPicker.open();
                    }
                }
            }

            // Format
            Controls.Label {
                text: qsTr("Format")
                font.bold: true
                Layout.topMargin: 10
            }
            EditableField {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                Layout.minimumWidth: 50
                text: root.localFormat
                selectedTheme: root.theme
                onEditingFinished: {
                    if (root.isLoading)
                        return;
                    root.localFormat = text;
                    root.applySingleProperty("_desktopClockFormat", text);
                }
            }

            // Locale
            Controls.Label {
                text: qsTr("Locale")
                font.bold: true
                Layout.topMargin: 10
            }
            EditableField {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                Layout.minimumWidth: 50
                text: root.localLocale
                selectedTheme: root.theme
                onEditingFinished: {
                    if (root.isLoading)
                        return;
                    root.localLocale = text;
                    root.applySingleProperty("_desktopClockLocal", text);
                }
            }
        }

        // --- Appearance Section ---
        SectionCard {
            title: qsTr("Appearance")
            Layout.fillWidth: true
            enabled: root.localEnabled

            RowLayout {
                Layout.fillWidth: true
                spacing: 20

                // Color Settings
                ColumnLayout {
                    Layout.fillWidth: true

                    SettingSwitch {
                        label: qsTr("Use theme color")
                        isChecked: root.localUseThemeColor
                        font.bold: true
                        onIsCheckedChanged: {
                            if (root.isLoading)
                                return;
                            root.localUseThemeColor = isChecked;
                            root.applySingleProperty("_desktopClockUseThemeColor", isChecked);
                        }
                    }

                    ColumnLayout {
                        enabled: !root.localUseThemeColor
                        Layout.fillWidth: true

                        Controls.Label {
                            text: qsTr("Clock Color")
                            font.bold: true
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            EditableField {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                Layout.minimumWidth: 50
                                text: root.localColor.toString()
                                selectedTheme: root.theme
                                onEditingFinished: {
                                    if (root.isLoading)
                                        return;
                                    root.localColor = text;
                                    root.applySingleProperty("_desktopClockColor", text);
                                }
                            }
                            Rectangle {
                                Layout.preferredWidth: 35
                                Layout.preferredHeight: 30
                                color: root.localColor
                                border.color: root.theme.colors.onSurfaceVariant
                                border.width: 1
                                radius: root.theme.dimensions.shapeExtraSmall
                            }
                            MButton {
                                text: "󰃉"
                                Layout.preferredWidth: 35
                                Layout.preferredHeight: 30
                                onClicked: {
                                    colorDialog.target = "main";
                                    colorDialog.currentColor = root.localColor;
                                    colorDialog.open();
                                }
                            }
                        }
                    }
                }

                // Glow Settings
                ColumnLayout {
                    Layout.fillWidth: true

                    SettingSwitch {
                        label: qsTr("Enable glow")
                        isChecked: root.localGlowEnabled
                        font.bold: true
                        onIsCheckedChanged: {
                            if (root.isLoading)
                                return;
                            root.localGlowEnabled = isChecked;
                            root.applySingleProperty("_desktopClockGlowEnabled", isChecked);
                        }
                    }

                    ColumnLayout {
                        enabled: root.localGlowEnabled
                        Layout.fillWidth: true
                        spacing: 10

                        Controls.Label {
                            text: qsTr("Glow Color")
                            font.bold: true
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            EditableField {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                Layout.minimumWidth: 50
                                text: root.localGlowColor.toString()
                                selectedTheme: root.theme
                                onEditingFinished: {
                                    if (root.isLoading)
                                        return;
                                    root.localGlowColor = text;
                                    root.applySingleProperty("_desktopClockGlowColor", text);
                                }
                            }
                            Rectangle {
                                Layout.preferredWidth: 35
                                Layout.preferredHeight: 30
                                color: root.localGlowColor
                                border.color: root.theme.colors.onSurfaceVariant
                                border.width: 1
                                radius: root.theme.dimensions.shapeExtraSmall
                            }
                            MButton {
                                text: "󰃉"
                                Layout.preferredWidth: 35
                                Layout.preferredHeight: 30
                                onClicked: {
                                    colorDialog.target = "glow";
                                    colorDialog.currentColor = root.localGlowColor;
                                    colorDialog.open();
                                }
                            }
                        }

                        Controls.Label {
                            text: qsTr("Glow Intensity")
                            font.bold: true
                            Layout.topMargin: 8
                        }
                        SliderWithLabel {
                            label: qsTr("Intensity")
                            from: 0.0
                            to: 1.0
                            stepSize: 0.05
                            decimals: 2
                            value: root.localGlowIntensity
                            onEditingFinished: val => {
                                root.localGlowIntensity = parseFloat(val);
                                root.applySingleProperty("_desktopClockGlowIntensity", parseFloat(val));
                            }
                        }
                    }
                }
            }
        }

        // Spacer to push footer down if needed
        Item {
            Layout.fillHeight: true
            width: 1
        }
    }
}
