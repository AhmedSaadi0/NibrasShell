pragma Singleton

import QtQuick
import Quickshell.Io
import Quickshell
import Quickshell.Hyprland

import "root:/utils"

Singleton {
    id: root

    readonly property string mainPath: Quickshell.shellDir
    readonly property string assetsPath: mainPath + "/assets"
    readonly property string bashScriptsPath: mainPath + "/scripts"
    readonly property string wallpapersPath: assetsPath + "/wallpapers"
    readonly property string pythonScriptsPath: mainPath + "/scripts/python"
    readonly property var stdlibPython: ["python3"]

    // Paths are populated from the migrate_xdg.py JSON contract before any
    // consumer is allowed to read or write files.
    property bool pathsReady: false
    property string pathsError: ""
    property string xdgMode: ""
    property string pythonPathSource: ""

    property string xdgConfigHome: ""
    property string xdgDataHome: ""
    property string xdgCacheHome: ""
    property string configFolderPath: ""
    property string dataFolderPath: ""
    property string cacheFolderPath: ""
    property string configFilePath: ""
    property string themeFilePath: ""
    property string userThemesFolderPath: ""
    property string todoFilePath: ""
    property string networkUsageDbPath: ""
    property string downloadedWallpapersPath: ""
    property string videoWallpapersDir: ""
    property string depthMasksPath: ""
    property string systemActionsCachePath: ""
    property string pythonPath: ""

    property var availableGeminiMusicModels: []
    property var availableGeminiWeatherModels: []

    property ConfigStore config: ConfigStore {
        configPath: root.configFilePath

        onSettingsLoaded: {
            if (root.aiApiKey !== "" || root.weatherAiApiKey !== "" || root.musicAiApiKey !== "") {
                console.info("Settings loaded, triggering initial models fetch...");
                root.modelsManager.refreshAll();
            } else {
                console.warn("Settings loaded but no API keys found. Skipping model fetch.");
            }
        }
    }

    // --------------------------------------------------------------
    property alias username: root.config.username
    property alias subtitle: root.config.subtitle
    property alias profilePicture: root.config.profilePicture
    property alias networkMonitor: root.config.networkMonitor
    property alias networkInterval: root.config.networkInterval
    property alias city: root.config.city
    property alias country: root.config.country
    property alias weatherLocation: root.config.weatherLocation
    property alias usePrayerTimes: root.config.usePrayerTimes

    // AI Keys
    property alias aiApiKey: root.config.aiApiKey
    property alias weatherAiApiKey: root.config.weatherAiApiKey
    property alias musicAiApiKey: root.config.musicAiApiKey
    property alias systemAiApiKey: root.config.systemAiApiKey

    // AI Persona
    property alias weatherPersona: root.config.weatherPersona
    property alias musicPersona: root.config.musicPersona
    property alias systemPersona: root.config.systemPersona
    property alias systemReactionPersona: root.config.systemReactionPersona
    property alias todoPersona: root.config.todoPersona

    // AI Configs
    property alias aiProvider: root.config.aiProvider
    property alias aiPreferredLanguage: root.config.aiPreferredLanguage
    property alias weatherAiModel: root.config.weatherAiModel
    property alias musicAiModel: root.config.musicAiModel
    property alias systemAiModel: root.config.systemAiModel
    property alias weatherAiHistoryTurns: root.config.weatherAiHistoryTurns
    property alias musicAiHistoryTurns: root.config.musicAiHistoryTurns

    // Hardware configs
    property alias enableHighCpuAlert: root.config.enableHighCpuAlert
    property alias enableHighRamAlert: root.config.enableHighRamAlert
    property alias enableHighTempAlert: root.config.enableHighTempAlert
    property alias playCpuAlarmSound: root.config.playCpuAlarmSound
    property alias playRamAlarmSound: root.config.playRamAlarmSound
    property alias playTempAlarmSound: root.config.playTempAlarmSound

    property alias cpuHighLoadThreshold: root.config.cpuHighLoadThreshold
    property alias ramHighLoadThreshold: root.config.ramHighLoadThreshold
    property alias tempHighThreshold: root.config.tempHighThreshold
    property alias resourceAlertCooldownMs: root.config.resourceAlertCooldownMs

    // Shell layout configs
    property alias bottomLauncherWidth: root.config.bottomLauncherWidth
    property alias firstDayOfWeek: root.config.firstDayOfWeek
    property alias menuStyle: root.config.menuStyle

    property alias favoriteApps: root.config.favoriteApps
    property alias dockApps: root.config.dockApps

    // Dock configs
    property alias showDock: root.config.showDock
    property alias dockIconSize: root.config.dockIconSize

    // Lock & Idle configs
    property alias lockEnabled: root.config.lockEnabled
    property alias autoLockEnabled: root.config.autoLockEnabled
    property alias dimTimeoutSec: root.config.dimTimeoutSec
    property alias lockTimeoutSec: root.config.lockTimeoutSec
    property alias dpmsOffAfterLockSec: root.config.dpmsOffAfterLockSec
    property alias autoSuspendSec: root.config.autoSuspendSec
    property alias dimOverlayOpacity: root.config.dimOverlayOpacity
    property alias dimBacklightPercent: root.config.dimBacklightPercent
    property alias respectIdleInhibitors: root.config.respectIdleInhibitors
    property alias lockOnSuspend: root.config.lockOnSuspend

    readonly property bool hasWindowsOnWorkspace: {
        if (!Hyprland.focusedWorkspace)
            return false;
        let wsId = Hyprland.focusedWorkspace.id;
        let toplevels = Hyprland.toplevels.values;
        for (let i = 0; i < toplevels.length; i++) {
            let win = toplevels[i];
            if (win.workspace && win.workspace.id === wsId) {
                return true;
            }
        }
        return false;
    }

    property alias topBarActiveWindowMinWidth: root.config.topBarActiveWindowMinWidth
    property alias topBarActiveWindowMaxWidth: root.config.topBarActiveWindowMaxWidth

    property alias activeWorkspacesIcons: root.config.activeWorkspacesIcons
    property alias inActiveWorkspacesIcons: root.config.inActiveWorkspacesIcons
    property alias dynamicWorkspaces: root.config.dynamicWorkspaces

    function updateConfig(key, value) {
        root.config.set(key, value);
    }

    function updateConfigMultiple(dataObject) {
        root.config.setMultiple(dataObject);
    }

    function defaultValue(key) {
        return root.config.defaultValue(key);
    }

    // -------------------------------------------------------------------------
    Component.onCompleted: {
        migrationTimeout.restart();
        migrateProcess.running = true;
    }

    readonly property var _requiredPathKeys: [
        "configHome", "dataHome", "cacheHome", "configDir", "dataDir", "cacheDir",
        "configFile", "themeFile", "userThemesDir", "todoFile", "networkDbPath",
        "downloadedWallpapersDir", "videoWallpapersDir", "depthMasksDir",
        "systemActionsCacheFile", "pythonPath", "pythonPathSource"
    ]

    property string _migrationStdout: ""
    property string _migrationStderr: ""
    property bool _migrationStdoutFinished: false
    property bool _migrationStderrFinished: false
    property bool _migrationExited: false
    property int _migrationExitCode: -1
    property bool _migrationSettled: false

    function _cleanPathValue(value) {
        if (typeof value !== "string")
            return "";
        if (value === "/")
            return "/";
        return value.replace(/\/+$/, "");
    }

    function _validateContract(obj) {
        if (!obj || typeof obj !== "object" || Array.isArray(obj))
            return "contract is not an object";
        const required = [
            "status", "mode", "errors", "warnings", "migrated",
            "paths", "legacyPaths", "markerWritten", "markerPath"
        ];
        for (let i = 0; i < required.length; i++) {
            if (obj[required[i]] === undefined)
                return "missing key: " + required[i];
        }
        if (["ok", "warnings", "errors"].indexOf(obj.status) === -1)
            return "invalid status: " + obj.status;
        if (obj.mode !== "xdg" && obj.mode !== "legacy")
            return "invalid mode: " + obj.mode;
        if (!Array.isArray(obj.errors) || !Array.isArray(obj.warnings) || !Array.isArray(obj.migrated))
            return "errors/warnings/migrated must be arrays";
        if (!obj.paths || typeof obj.paths !== "object" || Array.isArray(obj.paths))
            return "paths must be an object";
        if (!obj.legacyPaths || typeof obj.legacyPaths !== "object" || Array.isArray(obj.legacyPaths))
            return "legacyPaths must be an object";
        const sections = [obj.paths, obj.legacyPaths];
        for (let s = 0; s < sections.length; s++) {
            for (let k = 0; k < root._requiredPathKeys.length; k++) {
                const key = root._requiredPathKeys[k];
                if (typeof sections[s][key] !== "string")
                    return `missing or invalid path key: ${key}`;
            }
        }
        return "";
    }

    function _applyPathValues(obj) {
        root.xdgConfigHome = _cleanPathValue(obj.configHome);
        root.xdgDataHome = _cleanPathValue(obj.dataHome);
        root.xdgCacheHome = _cleanPathValue(obj.cacheHome);
        root.configFolderPath = _cleanPathValue(obj.configDir);
        root.dataFolderPath = _cleanPathValue(obj.dataDir);
        root.cacheFolderPath = _cleanPathValue(obj.cacheDir);
        root.configFilePath = _cleanPathValue(obj.configFile);
        root.themeFilePath = _cleanPathValue(obj.themeFile);
        root.userThemesFolderPath = _cleanPathValue(obj.userThemesDir);
        root.todoFilePath = _cleanPathValue(obj.todoFile);
        root.networkUsageDbPath = _cleanPathValue(obj.networkDbPath);
        root.downloadedWallpapersPath = _cleanPathValue(obj.downloadedWallpapersDir);
        root.videoWallpapersDir = _cleanPathValue(obj.videoWallpapersDir);
        root.depthMasksPath = _cleanPathValue(obj.depthMasksDir);
        root.systemActionsCachePath = _cleanPathValue(obj.systemActionsCacheFile);
        root.pythonPath = _cleanPathValue(obj.pythonPath);
        root.pythonPathSource = obj.pythonPathSource || "";
    }

    function _applyMigrationResult(rawText) {
        let obj;
        try {
            obj = JSON.parse(rawText);
        } catch (e) {
            const msg = "XDG path contract is not valid JSON: " + e;
            console.error("[App] " + msg);
            root.pathsError = msg;
            return;
        }

        const validationError = root._validateContract(obj);
        if (validationError !== "") {
            const msg = "XDG path contract invalid: " + validationError;
            console.error("[App] " + msg);
            root.pathsError = msg;
            return;
        }

        for (let i = 0; i < obj.warnings.length; i++)
            console.warn("[App] XDG migration warning: " + obj.warnings[i]);

        const useLegacy = obj.status === "errors" || obj.mode === "legacy";
        if (useLegacy) {
            root._applyPathValues(obj.legacyPaths);
            root.xdgMode = "legacy";
            const summary = obj.errors.length > 0
                ? obj.errors.join("; ")
                : "XDG migration failed; using legacy paths";
            root.pathsError = summary;
            console.warn("[App] XDG migration failed, using legacy paths: " + summary);
        } else {
            root._applyPathValues(obj.paths);
            root.xdgMode = "xdg";
            root.pathsError = "";
        }

        root.pathsReady = true;
        if (root.config)
            Qt.callLater(() => root.config.reloadFromDisk());
    }

    function _tryFinishMigration() {
        if (root._migrationSettled)
            return;
        if (!root._migrationExited || !root._migrationStdoutFinished || !root._migrationStderrFinished)
            return;

        root._migrationSettled = true;
        migrationTimeout.stop();

        const stderrText = (root._migrationStderr || "").trim();
        if (stderrText !== "") {
            const limited = stderrText.length > 2000
                ? stderrText.slice(stderrText.length - 2000)
                : stderrText;
            console.warn("[App] migrate_xdg stderr: " + limited);
        }

        if (root._migrationExitCode !== 0) {
            const detail = stderrText !== "" ? ": " + stderrText.slice(0, 300) : "";
            const msg = `XDG migration process failed (exit ${root._migrationExitCode})${detail}`;
            console.error("[App] " + msg);
            root.pathsError = msg;
            return;
        }

        root._applyMigrationResult(root._migrationStdout || "");
    }

    function _finalizeMigrationStreams() {
        if (!root._migrationStdoutFinished) {
            root._migrationStdout = migrateStdout.text.toString();
            root._migrationStdoutFinished = true;
        }
        if (!root._migrationStderrFinished) {
            root._migrationStderr = migrateStderr.text.toString();
            root._migrationStderrFinished = true;
        }
        root._tryFinishMigration();
    }

    readonly property QtObject modelsManager: QtObject {
        id: manager

        property bool isLoading: false
        property string lastError: ""

        function refreshAll() {
            if (manager.isLoading)
                return;
            if (!root.pathsReady || root.pythonPath === "") {
                console.warn("Skipping AI model refresh: paths not ready or python missing.");
                return;
            }

            console.info("Starting to refresh AI models...");
            manager.isLoading = true;
            manager.lastError = "";

            fetchMusicModelsProcess.running = true;
            fetchWeatherModelsProcess.running = true;
        }

        function parseOutput(output, type) {
            if (!output || output.trim() === "")
                return;

            try {
                const data = JSON.parse(output);

                let modelsList = [];

                if (data.models && Array.isArray(data.models)) {
                    modelsList = data.models.map(function (item) {
                        return item.name;
                    });
                } else if (Array.isArray(data)) {
                    modelsList = data;
                }

                if (modelsList.length > 0) {
                    if (type === "music") {
                        root.availableGeminiMusicModels = modelsList;
                        console.info(`Updated Music Models: ${modelsList.length} found.`);
                    } else if (type === "weather") {
                        root.availableGeminiWeatherModels = modelsList;
                        console.info(`Updated Weather Models: ${modelsList.length} found.`);
                    }
                } else {
                    console.warn(`[Warning] No models found inside '${type}' JSON response.`);
                }
            } catch (e) {
                console.error(`[Error] Failed to parse ${type} models JSON:`, e);
                console.debug("Output start:", output.substring(0, 100));
                manager.lastError = `Error parsing ${type} models`;
            }
        }

        function checkFinished() {
            if (!fetchMusicModelsProcess.running && !fetchWeatherModelsProcess.running) {
                manager.isLoading = false;
                console.info("Finished refreshing models.");
            }
        }
    }

    readonly property QtObject assets: QtObject {
        readonly property string logo: root.assetsPath + "/icons/logo.jpeg"
        readonly property QtObject icons: QtObject {
            readonly property string notification: root.assetsPath + "/icons/notification.png"
            readonly property string weather: root.assetsPath + "/icons/weather-icon.png"
            readonly property string hotWeather: root.assetsPath + "/icons/hot-weather.png"
            readonly property string coldWeather: root.assetsPath + "/icons/cold-weather.png"
            readonly property string fog: root.assetsPath + "/icons/fog.png"
            readonly property string rain: root.assetsPath + "/icons/rain.png"
            readonly property string wind: root.assetsPath + "/icons/wind.png"
            readonly property string thunder: root.assetsPath + "/icons/thunder.png"
            readonly property string mosque: root.assetsPath + "/icons/mosque.png"
            readonly property string highEnergyRate: root.assetsPath + "/icons/electrical-danger-sign.png"
            readonly property string highVoltage: root.assetsPath + "/icons/electrical-danger-sign.png"
            readonly property string highTempWarning: root.assetsPath + "/icons/electrical-danger-sign.png"
        }
        readonly property string fallbackAppIcon: root.assetsPath + "/icons/fallback-app.svg"
        readonly property QtObject audio: QtObject {
            readonly property string powerConnect: root.assetsPath + "/audio/power_in.mp3"
            readonly property string batteryLow: root.assetsPath + "/audio/low-battery.mp3"
            readonly property string notifyStandard: root.assetsPath + "/audio/notification.wav"
            readonly property string notifySoft: root.assetsPath + "/audio/notification2.wav"

            readonly property string smartCapsuleNotification: root.assetsPath + "/audio/smart_capsule.wav"
            readonly property string smartCapsuleWarning: root.assetsPath + "/audio/warning-sound.mp3"
            readonly property string smartCapsuleCritical: root.assetsPath + "/audio/warning-sound.mp3"

            // Not used
            // TODO: -> check these or delete them
            readonly property string desktopLogin: root.assetsPath + "/audio/desktop-login.wav"
            readonly property string desktopLogout: root.assetsPath + "/audio/desktop-logout.mp3"
            readonly property string hotWeather: root.assetsPath + "/audio/cold-weather.mp3"
            readonly property string coldWeather: root.assetsPath + "/audio/cold-weather.mp3"
            readonly property string rain: root.assetsPath + "/audio/rain-notification.mp3"
            readonly property string prayerTime: root.assetsPath + "/audio/prayer-notification.ogg"
            readonly property string highEnergyRate: root.assetsPath + "/audio/warning-sound.mp3"
            readonly property string highVoltage: root.assetsPath + "/audio/warning-sound.mp3"
            readonly property string highTempWarning: root.assetsPath + "/audio/warning-sound.mp3"
            readonly property string cpuHighUsage: root.assetsPath + "/audio/cpu_high_usage.wav"

            function playTone(tone) {
                const command = Helper.playSoundCommand(tone);
                dispatchCommand(`play tone -> ${tone}`, command);
            }
        }

        function getWallpaperPath(wallpaper) {
            return root.wallpapersPath + "/" + wallpaper;
        }
    }

    readonly property QtObject scripts: QtObject {
        readonly property QtObject python: QtObject {
            // Monotoring
            readonly property string batteryInfo: root.pythonScriptsPath + "/battery_info.py"
            readonly property string systemDiagnostics: root.pythonScriptsPath + "/system_diagnostics.py"
            readonly property string systemMonitor: root.pythonScriptsPath + "/system_monitor.py"
            readonly property string diskUsage: root.pythonScriptsPath + "/disk_usage.py"

            // Wallpaper & coloring
            // To get the wallpapers in a single folder
            readonly property string dynamicM3: root.pythonScriptsPath + "/m3/dynamic-m3.py"
            // To scan themes json files for wallpapers list and get them all as a single list
            readonly property string scanWallpapers: root.pythonScriptsPath + "/scan_wallpapers.py"

            // Depth effect
            readonly property string rembgOverylayWallpaper: root.pythonScriptsPath + "/create_depth_image_rembg.py"
            readonly property string opencvOverylayWallpaper: root.pythonScriptsPath + "/create_depth_image_opencv.py"
            readonly property string removeUnusedCachedOverlayImages: root.pythonScriptsPath + "/overlay_cache_images_cleaner.py"

            // WIFI
            readonly property string listWifi: root.pythonScriptsPath + "/network/list_wifi.py"
            readonly property string connectWifi: root.pythonScriptsPath + "/network/connect_wifi.py"
            readonly property string dataUsage: root.pythonScriptsPath + "/network/data_usage.py"
            readonly property string liveUsage: root.pythonScriptsPath + "/network/live_usage.py"

            // AI
            readonly property string aiService: root.pythonScriptsPath + "/ai/service.py"
            readonly property string listGemini: root.pythonScriptsPath + "/ai/list-gemini.py"

            readonly property string getClipboard: root.pythonScriptsPath + "/get_clipboard.py"
            readonly property string applyKonsoleProfileOpenSessions: root.pythonScriptsPath + "/apply_konsole_profile_open_sessions.py"
            // Integration settings scripts
            readonly property string listQtStyles: root.pythonScriptsPath + "/list_qt_styles.py"
            readonly property string listIconThemes: root.pythonScriptsPath + "/list_icon_themes.py"
            readonly property string listPlasmaSchemes: root.pythonScriptsPath + "/list_plasma_schemes.py"
            readonly property string listKvantumThemes: root.pythonScriptsPath + "/list_kvantum_themes.py"
            readonly property string listKonsoleProfiles: root.pythonScriptsPath + "/list_konsole_profiles.py"
            readonly property string listGtkThemes: root.pythonScriptsPath + "/list_gtk_themes.py"
            readonly property string listCursorThemes: root.pythonScriptsPath + "/list_cursor_themes.py"

            // Commands
            readonly property var batteryInfoCommand: [pythonPath, batteryInfo]
            readonly property var systemDiagnosticsCommand: [pythonPath, systemDiagnostics]
            readonly property var systemMonitorCommand: [pythonPath, systemMonitor]
            readonly property var diskUsageCommand: [pythonPath, diskUsage]

            readonly property var dynamicM3Command: [...stdlibPython, dynamicM3]
            readonly property var scanWallpapersCommand: [pythonPath, scanWallpapers, "--themes_dir", root.userThemesFolderPath, "--shell_dir", root.mainPath]
            readonly property var rembgOverylayWallpaperCommand: [pythonPath, rembgOverylayWallpaper]
            readonly property var opencvOverylayWallpaperCommand: [pythonPath, opencvOverylayWallpaper]
            readonly property var removeUnusedCachedOverlayImagesCommand: [pythonPath, removeUnusedCachedOverlayImages]

            readonly property var listWifiCommand: [pythonPath, listWifi]
            readonly property var liveUsageCommand: [pythonPath, liveUsage, "--db-path", root.networkUsageDbPath]
            readonly property var dataUsageCommand: [pythonPath, dataUsage, "--db-path", root.networkUsageDbPath]
            readonly property var connectWifiCommand: [pythonPath, connectWifi]
            readonly property var applyKonsoleProfileOpenSessionsCommand: [pythonPath, applyKonsoleProfileOpenSessions]
            // Integration settings commands
            readonly property var listQtStylesCommand: [pythonPath, listQtStyles]
            readonly property var listIconThemesCommand: [pythonPath, listIconThemes]
            readonly property var listPlasmaSchemesCommand: [pythonPath, listPlasmaSchemes]
            readonly property var listKvantumThemesCommand: [pythonPath, listKvantumThemes]
            readonly property var listKonsoleProfilesCommand: [pythonPath, listKonsoleProfiles]
            readonly property var listGtkThemesCommand: [pythonPath, listGtkThemes]
            readonly property var listCursorThemesCommand: [pythonPath, listCursorThemes]
        }

        readonly property QtObject bash: QtObject {
            // Files
            readonly property string internet: root.bashScriptsPath + "/internet.sh"
            readonly property string deviceTempreture: root.bashScriptsPath + "/temp.sh"
            readonly property string getWallpapers: root.bashScriptsPath + "/get_wallpapers.sh"

            // Commands
            readonly property var internetCommand: ["sh", "-c", `${internet} ${root.networkMonitor}`]
            readonly property var deviceTempretureCommand: ["sh", "-c", deviceTempreture]

            function downloadWallpaperCommand(destPath, url) {
                return ["curl", "-s", "-L", "-o", destPath, url];
            }
        }
    }

    readonly property QtObject weather: QtObject {
        readonly property string language: "ar"
        readonly property string location: root.weatherLocation
        readonly property string format: "j1"
    }

    readonly property QtObject prayerTimes: QtObject {
        readonly property string city: root.city
        readonly property string country: root.country
    }

    function dispatchCommand(description, commandArray) {
        if (!Array.isArray(commandArray) || commandArray.length === 0) {
            console.warn(`Skipping empty command: ${description}`);
            return;
        }
        if (commandArray[0] === "" || commandArray[0] === null || commandArray[0] === undefined) {
            console.warn(`Skipping command with missing executable: ${description}`);
            return;
        }
        console.info("[App] [dispatchCommand] " + description + " -> " + commandArray.join(' '));
        // Verbatim argv via list form (no shell): builders must supply raw
        // values with NO shell quoting. The {command:[...]} object form throws
        // TypeError on Quickshell 0.3.0 (verified by probe), and ["sh","-c",
        // join(" ")] word-splits values containing spaces (e.g. "JF Flat,..."
        // becomes "JF"). Builders needing shell features (~, globs) must wrap
        // themselves as ["sh","-c","..."].
        Quickshell.execDetached(commandArray);
    }

    Timer {
        id: migrationTimeout
        interval: 300000
        repeat: false
        onTriggered: {
            if (root._migrationSettled)
                return;
            root._migrationSettled = true;
            console.error("[App] XDG migration timed out");
            root.pathsError = "XDG migration timed out after 300 seconds";
            migrateProcess.running = false;
        }
    }

    Process {
        id: migrateProcess
        command: ["/usr/bin/env", "python3", root.pythonScriptsPath + "/migrate_xdg.py"]

        stdout: StdioCollector {
            id: migrateStdout
            onStreamFinished: {
                root._migrationStdout = this.text.toString();
                root._migrationStdoutFinished = true;
                root._tryFinishMigration();
            }
        }

        stderr: StdioCollector {
            id: migrateStderr
            onStreamFinished: {
                root._migrationStderr = this.text.toString();
                root._migrationStderrFinished = true;
                root._tryFinishMigration();
            }
        }

        onExited: (exitCode, exitStatus) => {
            root._migrationExitCode = exitCode;
            root._migrationExited = true;
            Qt.callLater(() => root._finalizeMigrationStreams());
        }
    }

    Process {
        id: fetchMusicModelsProcess

        command: [root.pythonPath, root.scripts.python.listGemini, "--api_key", (root.musicAiApiKey !== "" ? root.musicAiApiKey : root.aiApiKey)]

        stdout: StdioCollector {
            onStreamFinished: {
                root.modelsManager.parseOutput(this.text.toString(), "music");
            }
        }

        onRunningChanged: if (!running)
            root.modelsManager.checkFinished()
    }

    Process {
        id: fetchWeatherModelsProcess

        command: [root.pythonPath, root.scripts.python.listGemini, "--api_key", (root.weatherAiApiKey !== "" ? root.weatherAiApiKey : root.aiApiKey)]

        stdout: StdioCollector {
            onStreamFinished: {
                root.modelsManager.parseOutput(this.text.toString(), "weather");
            }
        }

        onRunningChanged: if (!running)
            root.modelsManager.checkFinished()
    }
}
