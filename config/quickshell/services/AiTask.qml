// services/AiTask.qml
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: task

    property var command: []
    property int timeoutMs: 360000
    property bool _settled: false

    signal success(var data)
    signal failed(string error)

    function start() {
        if (command.length === 0) {
            _finishFailure("Empty command");
            return;
        }
        _settled = false;
        aiProcess.command = task.command;
        aiProcess.running = true;
    }

    function _finishSuccess(data) {
        if (_settled)
            return;
        _settled = true;
        success(data);
    }

    function _finishFailure(error) {
        if (_settled)
            return;
        _settled = true;
        failed(error);
    }

    property Process aiProcess: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                console.info(`[AiTask] Ai Process Result :-> \n${this.text}`);

                // نُمرّر الـ envelope كاملاً (success/response/updated_history/error)
                // إلى AiService ليقوم بالتنظيف وإدارة التاريخ
                var envelope = null;
                try {
                    envelope = JSON.parse(this.text);
                } catch (e) {
                    task._finishFailure("Invalid JSON envelope: " + e.message);
                    return;
                }

                if (envelope && envelope.success) {
                    task._finishSuccess(envelope);
                } else {
                    task._finishFailure(envelope && envelope.error ? envelope.error : "Empty AI response");
                }
            }
        }

        stderr: SplitParser {
            onRead: data => console.error("[AiTask Process Stderr]:", data)
        }
    }

    property Timer _timeoutTimer: Timer {
        interval: task.timeoutMs
        running: task.aiProcess.running
        onTriggered: {
            if (task.aiProcess.running) {
                task.aiProcess.running = false;
                task._finishFailure("AI request timed out after " + Math.round(task.timeoutMs / 1000) + "s");
            }
        }
    }
}
