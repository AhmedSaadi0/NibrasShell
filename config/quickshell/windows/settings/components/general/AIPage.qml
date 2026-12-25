// windows/settings/pages/AIPage.qml
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Qt.labs.platform

import "root:/components"
import "root:/components/settings"
import "root:/windows/settings/components"
import "root:/config"

BaseGeneralSettings {
    id: page
    title: qsTr("Intelligence & AI")
    icon: ""

    property var theme: page.selectedTheme

    // =========================================================
    // 1. المتغيرات المحلية
    // =========================================================
    property string localProvider: ""
    property string localLanguage: ""

    // Keys
    property string localMainKey: ""
    property string localWeatherKey: ""
    property string localMusicKey: ""
    property string localSystemKey: ""

    // Models
    property string localWeatherModel: ""
    property string localMusicModel: ""
    property string localSystemModel: ""

    // Personas
    property string localWeatherPersona: ""
    property string localMusicPersona: ""
    property string localSystemPersona: ""
    property string localSystemReactionPersona: ""
    property string localTodoPersona: ""

    // Memory & Context
    property int localWeatherHistoryTurns: 0
    property int localMusicHistoryTurns: 0

    // Toggle Visibility
    property bool showKeys: false

    // =========================================================
    // 2. المزامنة (Read)
    // =========================================================
    function syncFromConfig() {
        localProvider = App.aiProvider;
        localLanguage = App.aiPreferredLanguage;

        localMainKey = App.aiApiKey;
        localWeatherKey = App.weatherAiApiKey;
        localMusicKey = App.musicAiApiKey;
        localSystemKey = App.systemAiApiKey;

        localWeatherModel = App.weatherAiModel;
        localMusicModel = App.musicAiModel;
        localSystemModel = App.systemAiModel;

        localWeatherPersona = App.weatherPersona;
        localMusicPersona = App.musicPersona;
        localSystemPersona = App.systemPersona;
        localSystemReactionPersona = App.systemReactionPersona;
        localTodoPersona = App.todoPersona;

        localWeatherHistoryTurns = App.weatherAiHistoryTurns;
        localMusicHistoryTurns = App.musicAiHistoryTurns;

        // إذا لم تكن هناك موديلات محملة، نحاول التحديث
        if (App.availableGeminiWeatherModels.length === 0)
            App.modelsManager.refreshAll();
    }

    // =========================================================
    // 3. التجهيز للحفظ (Write)
    // =========================================================
    function serializeData() {
        return {
            "aiProvider": localProvider,
            "aiPreferredLanguage": localLanguage,
            "aiApiKey": localMainKey,
            "weatherAiApiKey": localWeatherKey,
            "musicAiApiKey": localMusicKey,
            "systemAiApiKey": localSystemKey,
            "weatherAiModel": localWeatherModel,
            "musicAiModel": localMusicModel,
            "systemAiModel": localSystemModel,
            "weatherPersona": localWeatherPersona,
            "musicPersona": localMusicPersona,
            "systemPersona": localSystemPersona,
            "systemReactionPersona": localSystemReactionPersona,
            "todoPersona": localTodoPersona,
            "weatherAiHistoryTurns": localWeatherHistoryTurns,
            "musicAiHistoryTurns": localMusicHistoryTurns
        };
    }

    // =========================================================
    // 5. مكونات مساعدة
    // =========================================================
    // TextArea مخصص بنفس ستايل الحقول
    component StyledTextArea: Controls.ScrollView {
        id: sv
        property alias text: ta.text
        implicitHeight: 120
        clip: true

        Controls.TextArea {
            id: ta
            wrapMode: TextEdit.Wrap
            font.family: theme.typography.bodyFont
            font.pixelSize: theme.typography.small
            color: theme.colors.onSurfaceVariant
            selectedTextColor: theme.colors.onPrimary
            selectionColor: theme.colors.primary

            background: Rectangle {
                color: theme.colors.surfaceContainerHigh
                radius: theme.dimensions.baseRadius / 2
                border.color: parent.activeFocus ? theme.colors.primary : theme.colors.onSurfaceVariant
                border.width: 1
                opacity: 0.8
            }
        }
    }

    // =========================================================
    // 6. الواجهة
    // =========================================================
    ColumnLayout {
        spacing: theme.dimensions.spacingLarge
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignHCenter

        // --- FORM CONTENT ---
        ColumnLayout {
            Layout.preferredWidth: 580
            Layout.alignment: Qt.AlignHCenter
            spacing: theme.dimensions.spacingMedium

            SectionCard {
                title: qsTr("Provider & Locale")
                subtitle: qsTr("Select your AI provider and preferred language for responses.")

                GridLayout {
                    columns: 2
                    rowSpacing: 16
                    columnSpacing: 20
                    Layout.fillWidth: true

                    Controls.Label {
                        text: qsTr("AI Provider")
                        font.bold: true
                        font.family: theme.typography.bodyFont
                        font.pixelSize: theme.typography.medium
                    }
                    SettingsComboBox {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        model: ["gemini", "openrouter", "ollama", "local"]
                        currentIndex: {
                            var idx = model.indexOf(page.localProvider);
                            return idx !== -1 ? idx : 0;
                        }
                        onActivated: index => page.localProvider = textAt(index)
                    }

                    Controls.Label {
                        text: qsTr("Preferred Language")
                        font.bold: true
                        font.family: theme.typography.bodyFont
                        font.pixelSize: theme.typography.medium
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        EditableField {
                            Layout.fillWidth: true
                            text: page.localLanguage
                            placeholderText: "e.g. English, Arabic"
                            selectedTheme: page.theme
                            onEditingFinished: page.localLanguage = text
                        }
                        MButton {
                            text: page.showKeys ? "" : ""
                            font.family: theme.typography.iconFont
                            Layout.preferredWidth: 30
                            Layout.preferredHeight: 30
                            checkable: true
                            checked: page.showKeys
                            onClicked: page.showKeys = !page.showKeys
                        }
                    }
                }
            }

            SectionCard {
                title: qsTr("API Configuration")
                subtitle: qsTr("Enter your main API key. Leave model-specific keys empty to use this key.")

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 16

                    // Error Message
                    Text {
                        visible: App.modelsManager.lastError !== ""
                        text: "Error: " + App.modelsManager.lastError
                        color: theme.colors.error
                        font.family: theme.typography.bodyFont
                        font.pixelSize: theme.typography.small
                    }

                    RowLayout {
                        Controls.Label {
                            text: qsTr("Main API Key")
                            font.bold: true
                            font.pixelSize: theme.typography.medium
                            Layout.preferredWidth: 140
                        }
                        EditableField {
                            visible: page.localProvider !== "local"
                            Layout.fillWidth: true
                            text: page.localMainKey
                            placeholderText: "sk-..."
                            echoMode: page.showKeys ? TextInput.Normal : TextInput.Password
                            selectedTheme: page.theme
                            onEditingFinished: page.localMainKey = text
                        }
                    }
                }
            }

            SectionCard {
                title: qsTr("Models Selection")
                subtitle: qsTr("Choose the AI model for each assistant. Click refresh to update the list.")

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 16

                    MButton {
                        text: App.modelsManager.isLoading ? "Loading..." : "Refresh Models"
                        iconText: ""
                        enabled: !App.modelsManager.isLoading
                        Layout.alignment: Qt.AlignRight
                        Layout.preferredHeight: 30
                        Layout.preferredWidth: 140
                        onClicked: App.modelsManager.refreshAll()
                        visible: page.localProvider === "gemini"
                    }

                    // Weather Model
                    RowLayout {
                        Controls.Label {
                            text: qsTr("Weather")
                            font.bold: true
                            font.pixelSize: theme.typography.small
                            Layout.preferredWidth: 140
                        }
                        StackLayout {
                            Layout.fillWidth: true
                            currentIndex: page.localProvider === "gemini" ? 0 : 1
                            SettingsComboBox {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                model: App.availableGeminiWeatherModels
                                currentIndex: model.indexOf(page.localWeatherModel)
                                displayText: currentIndex === -1 ? (page.localWeatherModel || "Select Model") : currentText
                                onActivated: index => page.localWeatherModel = textAt(index)
                            }
                            EditableField {
                                Layout.fillWidth: true
                                placeholderText: "e.g. qwen/qwen-2-7b:free"
                                text: page.localWeatherModel
                                selectedTheme: page.theme
                                onEditingFinished: page.localWeatherModel = text
                            }
                        }
                    }

                    // Music Model
                    RowLayout {
                        Controls.Label {
                            text: qsTr("Music")
                            font.bold: true
                            font.pixelSize: theme.typography.small
                            Layout.preferredWidth: 140
                        }
                        StackLayout {
                            Layout.fillWidth: true
                            currentIndex: page.localProvider === "gemini" ? 0 : 1
                            SettingsComboBox {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                model: App.availableGeminiMusicModels
                                currentIndex: model.indexOf(page.localMusicModel)
                                displayText: currentIndex === -1 ? (page.localMusicModel || "Select Model") : currentText
                                onActivated: index => page.localMusicModel = textAt(index)
                            }
                            EditableField {
                                Layout.fillWidth: true
                                placeholderText: "e.g. anthropic/claude-3-haiku"
                                text: page.localMusicModel
                                selectedTheme: page.theme
                                onEditingFinished: page.localMusicModel = text
                            }
                        }
                    }

                    // System Model
                    RowLayout {
                        Controls.Label {
                            text: qsTr("System")
                            font.bold: true
                            font.pixelSize: theme.typography.small
                            Layout.preferredWidth: 140
                        }
                        StackLayout {
                            Layout.fillWidth: true
                            currentIndex: page.localProvider === "gemini" ? 0 : 1
                            SettingsComboBox {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                model: App.availableGeminiWeatherModels
                                currentIndex: model.indexOf(page.localSystemModel)
                                displayText: currentIndex === -1 ? (page.localSystemModel || "Select Model") : currentText
                                onActivated: index => page.localSystemModel = textAt(index)
                            }
                            EditableField {
                                Layout.fillWidth: true
                                placeholderText: "e.g. gemini-flash-lite-latest"
                                text: page.localSystemModel
                                selectedTheme: page.theme
                                onEditingFinished: page.localSystemModel = text
                            }
                        }
                    }
                }
            }

            SectionCard {
                title: qsTr("Memory & Context")
                subtitle: qsTr("How many past turns the Weather and Music AIs keep in mind. 0 disables memory; higher values give them more continuity but cost more tokens.")

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    SliderWithLabel {
                        id: memorySlider
                        Layout.fillWidth: true
                        label: qsTr("Weather AI conversation turns")
                        from: 0
                        to: 30
                        stepSize: 1
                        decimals: 0
                        value: page.localWeatherHistoryTurns
                        onEditingFinished: finalValue => {
                            page.localWeatherHistoryTurns = Math.round(finalValue);
                        }
                    }

                    SliderWithLabel {
                        id: musicMemorySlider
                        Layout.fillWidth: true
                        label: qsTr("Music AI conversation turns")
                        from: 0
                        to: 10
                        stepSize: 1
                        decimals: 0
                        value: page.localMusicHistoryTurns
                        onEditingFinished: finalValue => {
                            page.localMusicHistoryTurns = Math.round(finalValue);
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Item {
                            Layout.fillWidth: true
                        }
                        MButton {
                            text: qsTr("Reset Default (10)")
                            Layout.preferredHeight: 24
                            Layout.preferredWidth: 140
                            flat: true
                            onClicked: {
                                page.localWeatherHistoryTurns = App.defaultValue("weatherAiHistoryTurns");
                                page.localMusicHistoryTurns = App.defaultValue("musicAiHistoryTurns");
                            }
                        }
                    }
                }
            }

            SectionCard {
                title: qsTr("System Personas")
                subtitle: qsTr("Customize the behavior and tone of each AI assistant.")

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 16

                    // Weather Persona
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        RowLayout {
                            Controls.Label {
                                text: qsTr("Weather Assistant")
                                font.bold: true
                                font.pixelSize: theme.typography.medium
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            MButton {
                                text: "Reset Default"
                                Layout.preferredHeight: 24
                                Layout.preferredWidth: 120
                                flat: true
                                onClicked: page.localWeatherPersona = App.defaultValue("weatherPersona")
                            }
                        }
                        StyledTextArea {
                            Layout.fillWidth: true
                            text: page.localWeatherPersona
                            onTextChanged: page.localWeatherPersona = text
                        }
                        Controls.Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.pixelSize: theme.typography.small
                            opacity: 0.7
                            text: qsTr("Tone, humor, length, sentence count and pacing all come from this persona. Edit the LENGTH & RHYTHM line to control them.")
                        }
                    }

                    // Music Persona
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        RowLayout {
                            Controls.Label {
                                text: qsTr("Music Assistant")
                                font.bold: true
                                font.pixelSize: theme.typography.medium
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            MButton {
                                text: "Reset Default"
                                Layout.preferredHeight: 24
                                Layout.preferredWidth: 120
                                flat: true
                                onClicked: page.localMusicPersona = App.defaultValue("musicPersona")
                            }
                        }
                        StyledTextArea {
                            Layout.fillWidth: true
                            text: page.localMusicPersona
                            onTextChanged: page.localMusicPersona = text
                        }
                        Controls.Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.pixelSize: theme.typography.small
                            opacity: 0.7
                            text: qsTr("Tone, humor, length, sentence count and pacing all come from this persona. Edit the LENGTH & RHYTHM line to control them.")
                        }
                    }

                    // System Persona
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        RowLayout {
                            Controls.Label {
                                text: qsTr("System Analyst")
                                font.bold: true
                                font.pixelSize: theme.typography.medium
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            MButton {
                                text: "Reset Default"
                                Layout.preferredHeight: 24
                                Layout.preferredWidth: 120
                                flat: true
                                onClicked: page.localSystemPersona = App.defaultValue("systemPersona")
                            }
                        }
                        StyledTextArea {
                            Layout.fillWidth: true
                            text: page.localSystemPersona
                            onTextChanged: page.localSystemPersona = text
                        }
                        Controls.Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.pixelSize: theme.typography.small
                            opacity: 0.7
                            text: qsTr("Tone, humor, length, sentence count and pacing all come from this persona. Edit the LENGTH & RHYTHM line to control them.")
                        }
                    }

                    // System Reactions Persona
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        RowLayout {
                            Controls.Label {
                                text: qsTr("System Reactions")
                                font.bold: true
                                font.pixelSize: theme.typography.medium
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            MButton {
                                text: "Reset Default"
                                Layout.preferredHeight: 24
                                Layout.preferredWidth: 120
                                flat: true
                                onClicked: page.localSystemReactionPersona = App.defaultValue("systemReactionPersona")
                            }
                        }
                        StyledTextArea {
                            Layout.fillWidth: true
                            text: page.localSystemReactionPersona
                            onTextChanged: page.localSystemReactionPersona = text
                        }
                        Controls.Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.pixelSize: theme.typography.small
                            opacity: 0.7
                            text: qsTr("Tone, humor, length, sentence count and pacing all come from this persona. Edit the LENGTH & RHYTHM line to control them.")
                        }
                    }

                    // Todo Persona
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        RowLayout {
                            Controls.Label {
                                text: qsTr("Todo Assistant")
                                font.bold: true
                                font.pixelSize: theme.typography.medium
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            MButton {
                                text: "Reset Default"
                                Layout.preferredHeight: 24
                                Layout.preferredWidth: 120
                                flat: true
                                onClicked: page.localTodoPersona = App.defaultValue("todoPersona")
                            }
                        }
                        StyledTextArea {
                            Layout.fillWidth: true
                            text: page.localTodoPersona
                            onTextChanged: page.localTodoPersona = text
                        }
                        Controls.Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.pixelSize: theme.typography.small
                            opacity: 0.7
                            text: qsTr("Tone, humor, length, sentence count and pacing all come from this persona. Edit the LENGTH & RHYTHM line to control them.")
                        }
                    }
                }
            }
        }

        Item {
            Layout.fillHeight: true
        }
    }
}
