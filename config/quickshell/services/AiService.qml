// services/AiService.qml
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "root:/config"

Singleton {
    id: root

    // إشارة تُطلق عند فشل أي طلب AI (تُستخدم في Smart Capsule و System Guard)
    signal requestFailed(string requestId, string preset, string errorMessage, var details)

    // =========================================================
    // إعدادات الحماية من الحظر (Rate Limiting) — الطابور كما هو
    // =========================================================
    property int requestCooldownMs: 3000   // وقت الانتظار بين كل طلب وطلب (3 ثواني)
    property int requestThrottleMs: 15000  // الوقت المطلوب قبل السماح بتكرار نفس نوع الطلب (15 ثانية)

    property var _queue: []
    property bool _isBusy: false
    property var _lastRunTimes: ({}) // سجل يحفظ متى تم تشغيل كل طلب

    // حالة النقل إلى خدمة الباكند الدائمة (JSONL عبر stdin/stdout)
    property var _active: null
    property var _outbox: []
    property bool _backendReady: false

    // =========================================================
    // أدوات الطباعة للوج
    // =========================================================
    function _logOutgoingRequest(requestId, payload) {
        console.info(`[AiService] [Queue: ${_queue.length}] Sending request: ${requestId} (preset=${payload.preset || ""})`);

        const message = payload.message ? String(payload.message) : "";
        if (message) {
            const maxLen = 3000;
            const shown = message.length > maxLen ? message.slice(0, maxLen) + "\n... [truncated]" : message;
            console.info(`[AiService] --> PAYLOAD for '${requestId}' (${message.length} chars):\n${shown}`);
        }
    }

    // =========================================================
    // الدالة الرئيسية الذكية — تجهيز الطلبات وترتيبها حسب الأولوية
    // =========================================================
    // 0 = Low (Background tasks like Hover, System Actions)
    // 1 = Normal (Weather, Todo, Boot Analysis)
    // 2 = High (Music changes, System Spikes, Direct User Actions)

    function sendRequest(request, callback, errorCallback, requestId = "default", priority = 1) {
        const now = Date.now();

        // منع التكرار (كما هو)
        if (requestId !== "default" && root._lastRunTimes[requestId]) {
            if (now - root._lastRunTimes[requestId] < root.requestThrottleMs) {
                console.warn(`[AiService] ⏳ Ignored '${requestId}' (Too soon).`);
                return;
            }
        }

        // إزالة القديم إذا كان موجوداً
        if (requestId !== "default") {
            root._queue = root._queue.filter(item => item.id !== requestId);
        }

        // إنشاء كائن الطلب مع الأولوية
        let requestItem = {
            req: request || {},
            cb: callback,
            errCb: errorCallback,
            id: requestId,
            prio: priority
        };

        // إدراج الطلب في المكان الصحيح بناءً على الأولوية
        _insertWithPriority(requestItem);

        _processNext();
    }

    // دالة ترتيب الطابور حسب الأولوية (كما هي)
    function _insertWithPriority(item) {
        let inserted = false;
        // نبحث عن أول عنصر أولويته أقل من العنصر الجديد، ونضعه قبله
        for (let i = 0; i < root._queue.length; i++) {
            if (root._queue[i].prio < item.prio) {
                root._queue.splice(i, 0, item);
                inserted = true;
                break;
            }
        }
        // إذا لم نجد (أو كان الطابور فارغاً)، نضعه في النهاية
        if (!inserted) {
            root._queue.push(item);
        }
    }

    // =========================================================
    // المعالجة والطابور (كما هو)
    // =========================================================
    function _processNext() {
        if (root._isBusy || root._queue.length === 0)
            return;

        root._isBusy = true;
        var next = root._queue.shift();

        // تسجيل وقت التشغيل لهذا النوع من الطلبات
        if (next.id !== "default") {
            root._lastRunTimes[next.id] = Date.now();
        }

        _runTask(next);
    }

    // إرسال الطلب إلى خدمة الباكند الدائمة (بدون أي timeout أو انتظار في QML)
    function _runTask(item) {
        const request = item.req || {};
        const payload = {
            id: item.id,
            preset: request.preset || "",
            message: request.message !== undefined ? request.message : null,
            message_key: request.message_key || null,
            message_vars: request.message_vars || {}
        };

        root._active = {
            id: item.id,
            req: payload,
            cb: item.cb,
            errCb: item.errCb
        };

        _logOutgoingRequest(item.id, payload);
        _sendLine(payload);
    }

    function _sendLine(obj) {
        if (root._backendReady && aiBackend.running) {
            aiBackend.write(JSON.stringify(obj) + "\n");
            return;
        }
        root._outbox.push(obj);
        if (!root._canStartBackend()) {
            console.warn("[AiService] Backend not ready; request queued until paths are ready.");
            return;
        }
        if (!aiBackend.running)
            aiBackend.running = true;
    }

    function _canStartBackend() {
        return App.pathsReady && App.pythonPath !== "" && App.configFilePath !== "";
    }

    function _handleResponseLine(line) {
        const text = String(line || "").trim();
        if (!text)
            return;

        var response = null;
        try {
            response = JSON.parse(text);
        } catch (e) {
            console.error("[AiService] Invalid backend response:", e.message, "| raw:", text.substring(0, 200));
            _settleFailure("Invalid response from AI backend: " + e.message, null);
            return;
        }

        const active = root._active;
        if (!active) {
            console.warn("[AiService] Ignoring unsolicited backend response for id:", response.id);
            return;
        }

        root._active = null;

        if (response && response.success === true) {
            if (active.cb)
                active.cb(response.response);
            cooldownTimer.start();
            return;
        }

        const errorMessage = (response && response.error) ? String(response.error) : "AI request failed";
        const details = (response && response.details) ? response.details : null;
        root._finishFailure(active, errorMessage, details);
    }

    function _settleFailure(errorMessage, details) {
        const active = root._active;
        if (!active)
            return;
        root._active = null;
        root._finishFailure(active, errorMessage, details);
    }

    function _finishFailure(active, errorMessage, details) {
        console.error(`[AiService] Request '${active.id}' failed: ${errorMessage}`);

        if (active.errCb)
            active.errCb(errorMessage);

        root.requestFailed(
            String(active.id),
            String((active.req && active.req.preset) || ""),
            String(errorMessage),
            details
        );

        cooldownTimer.start();
    }

    // مؤقت التبريد — جزء من الطابور كما هو (3 ثوانٍ بين الطلبات)
    Timer {
        id: cooldownTimer
        interval: root.requestCooldownMs
        onTriggered: {
            root._isBusy = false;
            root._processNext();
        }
    }

    // =========================================================
    // خدمة الباكند الدائمة (Python) — JSONL عبر stdin/stdout
    // =========================================================
    Process {
        id: aiBackend
        running: root._canStartBackend()
        stdinEnabled: true
        command: [
            App.pythonPath,
            App.scripts.python.aiService,
            "--config", App.configFilePath
        ]

        stdout: SplitParser {
            onRead: data => root._handleResponseLine(data)
        }

        stderr: SplitParser {
            onRead: data => console.info("[AiBackend]", data)
        }

        onStarted: {
            root._backendReady = true;
            while (root._outbox.length > 0) {
                aiBackend.write(JSON.stringify(root._outbox.shift()) + "\n");
            }
        }

        onExited: exitCode => {
            root._backendReady = false;
            console.error("[AiService] AI backend exited (code=" + exitCode + ")");
            if (root._active)
                root._settleFailure("AI backend exited (code=" + exitCode + ")", null);
        }
    }
}
