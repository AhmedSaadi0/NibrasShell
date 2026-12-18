// services/system/ActionResponses.qml

import QtQuick
import Quickshell
import Quickshell.Io

import "root:/config"
import "root:/services"

QtObject {
    id: root

    property var systemActionResponses: ({})
    property bool systemActionResponsesReady: false

    property var _responseRotationState: ({})
    property var _fallbackRotationState: ({})
    property bool _fetchInFlight: false
    property bool _fetchedThisSession: false
    property int _retryCount: 0

    readonly property string _cachePath: App.cacheFolderPath + "/system_actions.json"

    readonly property var _fallbackLines: ({
            cpu_alerts: [
                qsTr("CPU is working harder than usual."),
                qsTr("The processor is earning its keep."),
                qsTr("High CPU load — something is busy.")
            ],
            ram_alerts: [
                qsTr("Memory usage is climbing."),
                qsTr("Something is holding on to a lot of memory."),
                qsTr("RAM is under pressure right now.")
            ],
            temp_alerts: [
                qsTr("The hardware is running warm."),
                qsTr("Temperatures are above the usual range."),
                qsTr("The fans have their work cut out.")
            ]
        })

    function _identity() {
        return {
            persona: App.systemReactionPersona || "",
            language: App.aiPreferredLanguage || "",
            model: App.systemAiModel || "",
            // Bump this when the prompt/schema changes to invalidate old caches.
            // v7: distinct sustained wording + exact-only cross-array duplicates.
            generation: 7
        };
    }

    function _hasText(item) {
        return item && typeof item === "object"
            && typeof item.text === "string" && item.text.trim() !== "";
    }

    function _isUsable(data) {
        if (!data || typeof data !== "object" || Array.isArray(data))
            return false;

        const singleKeys = ["shutdown", "reboot", "suspend", "logout", "power_performance", "power_balanced", "power_powersaver"];
        const batteryLevels = [40, 30, 23, 22, 21, 20, 15, 10, 8, 7, 6, 5, 4, 3];
        const itemKeys = singleKeys.concat(batteryLevels.map(level => "battery_" + level));
        for (let i = 0; i < itemKeys.length; i++) {
            if (root._hasText(data[itemKeys[i]]))
                return true;
        }

        const arrayKeys = ["charging", "discharging", "cpu_alerts", "ram_alerts", "temp_alerts", "cpu_alerts_sustained", "ram_alerts_sustained", "temp_alerts_sustained"];
        for (let i = 0; i < arrayKeys.length; i++) {
            const arr = data[arrayKeys[i]];
            if (!Array.isArray(arr))
                continue;
            for (let j = 0; j < arr.length; j++) {
                if (root._hasText(arr[j]))
                    return true;
            }
        }
        return false;
    }

    function _fallbackKey(key) {
        return String(key).replace(/_sustained$/, "");
    }

    function _nextArrayResponse(key, fallbackText, fallbackEmotion, forcedIndex = -1) {
        const responses = root.systemActionResponses;
        const arr = responses ? responses[key] : null;

        if (arr && Array.isArray(arr) && arr.length > 0) {
            const forced = typeof forcedIndex === "number"
                && forcedIndex >= 0
                && Math.floor(forcedIndex) === forcedIndex;
            const idx = forced ? forcedIndex : (root._responseRotationState[key] || 0);
            const result = arr[idx % arr.length];

            if (!forced)
                root._responseRotationState[key] = (idx + 1) % arr.length;

            if (result && result.text)
                return {
                    text: result.text,
                    emotion: result.emotion || fallbackEmotion
                };
        }

        const fallbackKey = root._fallbackKey(key);
        const fallbacks = root._fallbackLines[fallbackKey];
        if (fallbacks && fallbacks.length > 0) {
            const idx = root._fallbackRotationState[fallbackKey] || 0;
            const text = fallbacks[idx % fallbacks.length];
            root._fallbackRotationState[fallbackKey] = (idx + 1) % fallbacks.length;
            return {
                text: text,
                emotion: fallbackEmotion || "thinking"
            };
        }

        return {
            text: fallbackText,
            emotion: fallbackEmotion || "thinking"
        };
    }

    function _loadCache() {
        if (root._isUsable(root.systemActionResponses))
            return;

        const raw = cacheFile.text();
        if (!raw || raw.trim() === "")
            return;

        try {
            const cached = JSON.parse(raw);
            if (!cached || typeof cached !== "object" || !cached.data)
                return;

            const cachedIdentity = cached.identity || {};
            const currentIdentity = root._identity();
            if (cachedIdentity.persona !== currentIdentity.persona
                    || cachedIdentity.language !== currentIdentity.language) {
                console.info("[ActionResponses] Cache ignored: persona/language changed.");
                return;
            }

            if (cachedIdentity.model !== currentIdentity.model
                    || cachedIdentity.generation !== currentIdentity.generation) {
                console.info("[ActionResponses] Cache from another model/generation used as bridge.");
            }

            if (!root._isUsable(cached.data)) {
                console.warn("[ActionResponses] Cache ignored: invalid data.");
                return;
            }

            root.systemActionResponses = cached.data;
            root.systemActionResponsesReady = true;
            console.info("[ActionResponses] Loaded responses from cache.");
        } catch (e) {
            console.warn("[ActionResponses] Cache parse failed:", e);
        }
    }

    function _saveCache() {
        if (!root._isUsable(root.systemActionResponses))
            return;

        cacheFile.setText(JSON.stringify({
            identity: root._identity(),
            data: root.systemActionResponses
        }, null, 2));
    }

    function fetchSystemActionMessages() {
        if (root._fetchInFlight || root._fetchedThisSession)
            return;

        root._fetchInFlight = true;
        console.info("[ActionResponses] Fetching system action responses from AI...");
        const extraArgs = ["--message", "Generate system action responses"];
        AiService.sendRequest(App.scripts.python.callSystemActionAi, extraArgs, function (data) {
            root._fetchInFlight = false;
            root._fetchedThisSession = true;

            if (root._isUsable(data)) {
                root.systemActionResponses = data;
                root.systemActionResponsesReady = true;
                root._retryCount = 0;
                retryTimer.stop();
                root._saveCache();
                console.info("[ActionResponses] System action responses loaded successfully.");
            } else {
                root.systemActionResponsesReady = root._isUsable(root.systemActionResponses);
                console.warn("[ActionResponses] Invalid response; keeping cache/fallbacks.");
                root._retryIfNeeded();
            }
        }, function (errorMessage) {
            root._fetchInFlight = false;
            root._fetchedThisSession = true;
            root.systemActionResponsesReady = root._isUsable(root.systemActionResponses);
            console.error("[ActionResponses] Failed to load system action responses:", errorMessage);
            root._retryIfNeeded();
        }, "SystemActions", 0);
    }

    function _retryIfNeeded() {
        if (root._retryCount >= 1)
            return;
        root._retryCount += 1;
        retryTimer.start();
    }

    function retrySystemActionMessages() {
        retryTimer.stop();
        root._fetchedThisSession = false;
        root._retryCount = 0;
        root.fetchSystemActionMessages();
    }

    property Timer retryTimer: Timer {
        interval: 20000
        repeat: false
        onTriggered: {
            root._fetchedThisSession = false;
            root.fetchSystemActionMessages();
        }
    }

    property Timer _fetchTimer: Timer {
        interval: 5000
        running: true
        repeat: false
        onTriggered: root.fetchSystemActionMessages()
    }

    property Connections _settingsConnections: Connections {
        target: App.config
        function onSettingsLoaded() {
            root._loadCache();
        }
    }

    property Timer _cacheRetryTimer: Timer {
        interval: 3000
        running: true
        repeat: false
        onTriggered: root._loadCache()
    }

    property var cacheFile: FileView {
        path: root._cachePath
        watchChanges: false
        onLoaded: root._loadCache()
        onSaved: console.info("[ActionResponses] Cache saved.")
        onSaveFailed: error => console.error("[ActionResponses] Cache save failed:", error)
    }

    Component.onCompleted: cacheFile.reload()
}
