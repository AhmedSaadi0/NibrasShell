import QtQuick
import Quickshell
import Quickshell.Io

import "root:/config"
import "root:/services"
import "root:/services/analyzers"

pragma Singleton

Singleton {
    id: root

    property alias eventsModel: eventStore.eventsModel

    CooldownManager {
        id: cooldownManager
    }

    DiagnosticsCollector {
        id: diagnosticsCollector
    }

    EventStore {
        id: eventStore
    }

    SpikeDetector {
        id: spikeDetector
        cooldownManager: cooldownManager
        diagnosticsCollector: diagnosticsCollector
        eventStore: eventStore
    }

    Component.onCompleted: {
        cooldownManager.spikeCooldownMs = App.resourceAlertCooldownMs;
        cooldownManager.procSpikeCooldownMs = App.resourceAlertCooldownMs;
        cooldownManager.procAlertCooldownMs = App.resourceAlertCooldownMs;
        spikeDetector.tempHighThreshold = Math.max(1, App.tempHighThreshold);
    }

    function logAiFailure(details) {
        eventStore.logAiFailure(details);
    }

    Connections {
        target: AiService

        function onRequestFailed(requestId, preset, errorMessage, details) {
            var info = {};
            if (details && typeof details === "object") {
                for (var key in details)
                    info[key] = details[key];
            }
            if (!info.request_id)
                info.request_id = requestId;
            if (!info.preset)
                info.preset = preset;
            if (!info.error)
                info.error = errorMessage;
            if (!info.timestamp)
                info.timestamp = new Date().toISOString();
            eventStore.logAiFailure(info);
        }
    }

    Connections {
        target: SystemService

        function onCpuSampled(previousValue, currentValue) {
            return;
        }

        function onRamSampled(previousValue, currentValue) {
            return;
        }

        function onTemperatureSampled(previousMax, currentMax) {
            spikeDetector.checkTempSpike(previousMax, currentMax);
        }

        function onCpuAlert(value, isReminder, activeForMs) {
            spikeDetector.emitCpuAlert(value, isReminder, activeForMs);
        }

        function onRamAlert(value, isReminder, activeForMs) {
            spikeDetector.emitRamAlert(value, isReminder, activeForMs);
        }
    }

    NibrasShellShortcut {
        name: "testHighCpu"
        onPressed: SystemService.cpuAlert(0.5, false, 0)
    }

    NibrasShellShortcut {
        name: "testHighRam"
        onPressed: SystemService.ramAlert(0.50, false, 0)
    }
}
