// config/ConfigStore.qml

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

import "root:/config/Defaults.js" as D

QtObject {
    id: store

    property string configPath: ""

    signal settingsLoaded

    // --------------------------------------------------------
    // All default values live in config/Defaults.js (single source of truth).
    property string username: D.defaults.username
    property string subtitle: D.defaults.subtitle
    property string profilePicture: D.defaults.profilePicture
    property string networkMonitor: D.defaults.networkMonitor
    property int networkInterval: D.defaults.networkInterval
    property string city: D.defaults.city
    property string country: D.defaults.country
    property string weatherLocation: D.defaults.weatherLocation
    property bool usePrayerTimes: D.defaults.usePrayerTimes
    property string aiApiKey: D.defaults.aiApiKey
    property string weatherAiApiKey: D.defaults.weatherAiApiKey
    property string musicAiApiKey: D.defaults.musicAiApiKey
    property string systemAiApiKey: D.defaults.systemAiApiKey
    property string aiPreferredLanguage: D.defaults.aiPreferredLanguage

    property string aiProvider: D.defaults.aiProvider // choices=["local", "gemini", "openai", "deepseek", "openrouter"]
    property string weatherAiModel: D.defaults.weatherAiModel
    property string musicAiModel: D.defaults.musicAiModel
    property string systemAiModel: D.defaults.systemAiModel
    property int weatherAiHistoryTurns: D.defaults.weatherAiHistoryTurns
    property int musicAiHistoryTurns: D.defaults.musicAiHistoryTurns

    property string weatherPersona: D.defaults.weatherPersona
    property string musicPersona: D.defaults.musicPersona
    property string systemPersona: D.defaults.systemPersona
    property string systemReactionPersona: D.defaults.systemReactionPersona
    property string todoPersona: D.defaults.todoPersona

    property bool enableHighCpuAlert: D.defaults.enableHighCpuAlert
    property bool enableHighRamAlert: D.defaults.enableHighRamAlert
    property bool enableHighTempAlert: D.defaults.enableHighTempAlert
    property bool playCpuAlarmSound: D.defaults.playCpuAlarmSound
    property bool playRamAlarmSound: D.defaults.playRamAlarmSound
    property bool playTempAlarmSound: D.defaults.playTempAlarmSound

    property int cpuHighLoadThreshold: D.defaults.cpuHighLoadThreshold
    property int ramHighLoadThreshold: D.defaults.ramHighLoadThreshold
    property int tempHighThreshold: D.defaults.tempHighThreshold
    property int resourceAlertCooldownMs: D.defaults.resourceAlertCooldownMs

    property int topBarActiveWindowMinWidth: D.defaults.topBarActiveWindowMinWidth
    property int topBarActiveWindowMaxWidth: D.defaults.topBarActiveWindowMaxWidth

    property bool dynamicWorkspaces: D.defaults.dynamicWorkspaces
    property var activeWorkspacesIcons: D.defaultFor("activeWorkspacesIcons")
    property var inActiveWorkspacesIcons: D.defaultFor("inActiveWorkspacesIcons")

    property int firstDayOfWeek: D.defaults.firstDayOfWeek // Saturday

    property int bottomLauncherWidth: D.defaults.bottomLauncherWidth

    property string menuStyle: D.defaults.menuStyle

    property var favoriteApps: D.defaultFor("favoriteApps")
    property var dockApps: D.defaultFor("dockApps")

    // Dock settings
    property bool showDock: D.defaults.showDock
    property int dockIconSize: D.defaults.dockIconSize

    // Lock & Idle
    property bool lockEnabled: D.defaults.lockEnabled
    property bool autoLockEnabled: D.defaults.autoLockEnabled
    property int dimTimeoutSec: D.defaults.dimTimeoutSec
    property int lockTimeoutSec: D.defaults.lockTimeoutSec
    property int dpmsOffAfterLockSec: D.defaults.dpmsOffAfterLockSec
    property int autoSuspendSec: D.defaults.autoSuspendSec
    property real dimOverlayOpacity: D.defaults.dimOverlayOpacity
    property int dimBacklightPercent: D.defaults.dimBacklightPercent
    property bool respectIdleInhibitors: D.defaults.respectIdleInhibitors
    property bool lockOnSuspend: D.defaults.lockOnSuspend

    property var _fileView: FileView {
        id: fileWatcher
        path: store.configPath !== "" ? Qt.resolvedUrl(store.configPath) : ""
        watchChanges: true
        atomicWrites: true

        onLoaded: {
            if (!text() || text().trim() === "")
                return;
            try {
                const data = JSON.parse(text());

                store.updateProperties(data);
            } catch (e) {
                console.error("JSON Parse Error: " + e);
            }
        }

        onSaved: console.info("Settings saved successfully to config.json")
        onSaveFailed: error => console.error("Failed to save settings: " + error)
        onFileChanged: reload()
    }

    function defaultValue(key) {
        return D.defaultFor(key);
    }

    function _cloneValue(value) {
        if (value !== null && typeof value === "object")
            return JSON.parse(JSON.stringify(value));
        return value;
    }

    function updateProperties(data) {
        if (!data || typeof data !== "object" || Array.isArray(data)) {
            console.warn("ConfigStore: Ignoring invalid config payload.");
            return;
        }

        // Legacy key migration: tempHighLoadThreshold -> tempHighThreshold
        if (data.tempHighThreshold === undefined && data.tempHighLoadThreshold !== undefined)
            data = Object.assign({}, data, { tempHighThreshold: data.tempHighLoadThreshold });

        const keys = Object.keys(D.defaults);
        for (let i = 0; i < keys.length; i++) {
            const key = keys[i];
            if (!Object.prototype.hasOwnProperty.call(data, key))
                continue;
            const value = data[key];
            if (!D.isValid(key, value)) {
                console.warn(`ConfigStore: Ignoring invalid value for '${key}' (type mismatch); using default.`);
                continue;
            }
            store[key] = _cloneValue(value);
        }

        store.settingsLoaded();
        console.info("Config reloaded successfully.");
    }

    function _readCurrentData() {
        try {
            const txt = fileWatcher.text();
            if (txt && txt.trim() !== "") {
                const parsed = JSON.parse(txt);
                if (parsed && typeof parsed === "object" && !Array.isArray(parsed))
                    return parsed;
            }
        } catch (e) {
            console.warn("ConfigStore: Creating new config object (Parse error or empty).");
        }
        return {};
    }

    function setMultiple(propertiesMap) {
        if (!propertiesMap || typeof propertiesMap !== "object" || Array.isArray(propertiesMap))
            return;

        const currentData = _readCurrentData();
        const keys = Object.keys(propertiesMap);
        for (let i = 0; i < keys.length; i++) {
            const key = keys[i];
            if (!D.hasKey(key)) {
                console.warn(`ConfigStore: Ignoring unknown setting key '${key}'.`);
                continue;
            }
            const value = propertiesMap[key];
            if (!D.isValid(key, value)) {
                console.warn(`ConfigStore: Ignoring invalid value for '${key}' (type mismatch).`);
                continue;
            }
            const stored = _cloneValue(value);
            store[key] = stored;
            currentData[key] = stored;
        }

        console.info("ConfigStore: Saving multiple settings...");
        saveToFile(currentData);
    }

    function set(key, value) {
        if (!D.hasKey(key)) {
            console.warn(`ConfigStore: Ignoring unknown setting key '${key}'.`);
            return;
        }
        if (!D.isValid(key, value)) {
            console.warn(`ConfigStore: Ignoring invalid value for '${key}' (type mismatch).`);
            return;
        }

        const stored = _cloneValue(value);
        store[key] = stored;

        const currentData = _readCurrentData();
        currentData[key] = stored;
        saveToFile(currentData);
    }

    function reloadFromDisk() {
        if (store.configPath !== "")
            fileWatcher.reload();
    }

    function saveToFile(data) {
        if (store.configPath === "") {
            console.warn("ConfigStore: config path not ready; save skipped.");
            return;
        }
        var jsonString = JSON.stringify(data, null, 2);
        fileWatcher.setText(jsonString);
    }
}
