pragma Singleton

import QtQml
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

import "root:/config"
import "root:/services"

Singleton {
    id: root

    // ============================================================
    //  SIGNALS
    // ============================================================
    signal analysisCompleted(string emotion, string comment, var tags)

    readonly property var players: Mpris.players.values
    property int timerDelayInSeconds: 5

    // --- حالة اختيار المشغّل النشط (انظر قسم «اختيار المشغّل النشط») ---
    // فصل الاختيار اليدوي عن الحالة المحسوبة؛ المفتاح الواحد كان سيُلغي
    // احترام اختيار المستخدم لمشغّل متوقف.
    property string manualKey: ""       // يُضبط فقط عند اختيار المستخدم يدوياً
    property real manualSelectedAt: 0    // طابع الاختيار اليدوي (real وليس int: Date.now() يتجاوز 32-bit)
    property string lastActiveKey: ""   // آخر مشغّل معروض (لا تُفرَّغ الواجهة عند الإيقاف المؤقت)
    property var lastStartedAt: ({})    // { dbusName: timestamp } لكل انتقال إلى isPlaying = true
    property string _resolvedKey: ""    // يُكتب فقط داخل resolveActivePlayer()

    // بحث صرف عن المفتاح المحلول — لا كتابة داخل أي binding (منعاً لـ Binding Loops).
    readonly property var activePlayer: root._playerByKey(root._resolvedKey)
    readonly property bool hasPlayer: activePlayer !== null
    readonly property bool isPlaying: activePlayer ? activePlayer.isPlaying : false

    // المفتاح المحلول للمشغّل النشط — واجهة عامة للواجهة (بدل قراءة _resolvedKey مباشرة).
    readonly property string activeKey: _resolvedKey

    // ============================================================
    //  اختيار المشغّل النشط — منطق اختيار خالص لا يمسّ منطق الذكاء الاصطناعي
    //  القاعدة الأساسية:
    //  1) مشغّل يعمل الآن = لا تبديل تلقائي عنه إطلاقاً.
    //  2) التبديل التلقائي فقط عند عدم وجود مشغّل يعمل.
    //  3) الاختيار اليدوي يُحترَم ولا تحاربه السياسة التلقائية.
    // ============================================================

    // مفتاح ثابت للمشغّل: dbusName فريد داخل الجلسة، ثم desktopEntry ثم identity احتياطاً.
    // (dbusName صالح داخل الجلسة فقط — لا يُحفظ دائماً؛ المتصفّحات تلحق به instanceXXXX متغيّرة.)
    function playerKey(p) {
        if (!p)
            return "";
        if (p.dbusName)
            return p.dbusName;
        if (p.desktopEntry)
            return p.desktopEntry;
        if (p.identity)
            return p.identity;
        return "";
    }

    function _playerByKey(key) {
        if (!key)
            return null;
        const ps = players;
        for (let i = 0; i < ps.length; i++) {
            if (root.playerKey(ps[i]) === key)
                return ps[i];
        }
        return null;
    }

    // تسجيل زمن بداية التشغيل عند كل انتقال إلى isPlaying = true (لكسر التعادل).
    function _noteStarted(p) {
        const k = root.playerKey(p);
        if (!k)
            return;
        const next = Object.assign({}, root.lastStartedAt);
        next[k] = Date.now();
        root.lastStartedAt = next;
    }

    function _noteStartedIfPlaying(p) {
        if (!p || !p.isPlaying)
            return;
        const k = root.playerKey(p);
        if (!k)
            return;
        // لا يُعاد التسجيل عند إعادة بناء الوكلاء (تغيّر القائمة بسبب مشغّل آخر):
        // وقت البدء الحقيقي يُسجَّل فقط عند الانتقال أو عند أول ظهور للمشغّل.
        if (root.lastStartedAt[k])
            return;
        root._noteStarted(p);
    }

    // المرشّح a أفضل من b؟ الأحدث بدءاً، ثم canControl/trackTitle
    // (لتجنّب المشغّلات الوهمية والمكرّرة في المتصفّحات)، ثم dbusName لحسم حتمي.
    function _isBetterCandidate(a, b) {
        const sa = root.lastStartedAt[root.playerKey(a)] || 0;
        const sb = root.lastStartedAt[root.playerKey(b)] || 0;
        if (sa !== sb)
            return sa > sb;
        const ca = (a.canControl === true && a.trackTitle) ? 1 : 0;
        const cb = (b.canControl === true && b.trackTitle) ? 1 : 0;
        if (ca !== cb)
            return ca > cb;
        return root.playerKey(a) > root.playerKey(b);
    }

    // تنظيف مدخلات المشغّلات التي اختفت حتى لا تنمو الخريطة بلا حدود.
    function _cleanupStartedAt() {
        const src = root.lastStartedAt;
        const keys = Object.keys(src);
        if (keys.length === 0)
            return;
        const kept = {};
        for (let i = 0; i < keys.length; i++) {
            if (root._playerByKey(keys[i]) !== null)
                kept[keys[i]] = src[keys[i]];
        }
        if (Object.keys(kept).length !== keys.length)
            root.lastStartedAt = kept;
    }

    // دالة الحلّ الإمبراتيفية — المكان الوحيد الذي يكتب
    // _resolvedKey/lastActiveKey/manualKey (لا كتابة داخل أي binding أبداً).
    function resolveActivePlayer() {
        const ps = players;

        // 1) الاختيار اليدوي يُحترم (سواء كان المشغّل المختار يعمل أو متوقفاً)
        if (root.manualKey) {
            const manual = root._playerByKey(root.manualKey);
            if (manual) {
                // يُصفَّر manualKey فقط إذا بدأ مشغّل آخر التشغيل بعد الاختيار اليدوي،
                // وكان المختار يدوياً لا يعمل الآن (لا نسرق تركيزاً من مشغّل يعمل).
                let stolen = false;
                if (!manual.isPlaying && root.manualSelectedAt > 0) {
                    for (let i = 0; i < ps.length; i++) {
                        const k = root.playerKey(ps[i]);
                        if (k === root.manualKey)
                            continue;
                        if ((root.lastStartedAt[k] || 0) > root.manualSelectedAt) {
                            stolen = true;
                            break;
                        }
                    }
                }
                if (!stolen) {
                    root._resolvedKey = root.manualKey;
                    root.lastActiveKey = root.manualKey;
                    return;
                }
                root.manualKey = "";
                root.manualSelectedAt = 0;
            } else {
                // المشغّل المختار يدوياً اختفى من القائمة (أُغلق تبويبه مثلاً)
                root.manualKey = "";
                root.manualSelectedAt = 0;
            }
        }

        // 2) لا تبديل تلقائي ما دام المشغّل الحالي يعمل
        const current = root._playerByKey(root.lastActiveKey);
        if (current && current.isPlaying) {
            root._resolvedKey = root.lastActiveKey;
            return;
        }

        // 3) انتخاب المشغّلات العاملة مع كسر التعادل (الأحدث بدءاً أولاً)
        let winner = null;
        for (let i = 0; i < ps.length; i++) {
            const p = ps[i];
            if (!p.isPlaying || !root.playerKey(p))
                continue;
            if (winner === null || root._isBetterCandidate(p, winner))
                winner = p;
        }
        if (winner) {
            root._resolvedKey = root.playerKey(winner);
            root.lastActiveKey = root._resolvedKey;
            return;
        }

        // 4) لا أحد يعمل: أبقِ آخر مشغّل معروض، وإلا أول مشغّل في القائمة، وإلا null
        if (current) {
            root._resolvedKey = root.lastActiveKey;
            return;
        }
        if (ps.length > 0) {
            root._resolvedKey = root.playerKey(ps[0]);
            root.lastActiveKey = root._resolvedKey;
            return;
        }
        root._resolvedKey = "";
    }

    // مدخل الاختيار اليدوي الوحيد — يُستدعى من cyclePlayers ومن قائمة المرحلة 2.
    function selectPlayerManually(p) {
        if (!p)
            return;
        const k = root.playerKey(p);
        if (!k)
            return;
        root.manualKey = k;
        root.manualSelectedAt = Date.now();
        root.resolveActivePlayer();
    }

    // رصد isPlaying لكل مشغّل على حدة. MusicService Singleton غير مرئي (ليس Item)
    // لذا يُستبعد Repeater، ويُعتمد Instantiator مع delegate: Connections.
    // تم التحقق عملياً على Quickshell 0.3.2: يقبل Mpris.players.values كنموذج،
    // وisPlayingChanged تُطلق عبر الوكيل، والتنظيف عند الحذف يتم دون تسريب اتصالات.
    Instantiator {
        // نموذج QAbstractListModel مباشرة (لا نسخة .values): يُنشئ/يزيل الوكيل
        // للمشغّل المُضاف/المُزال فقط، بدل إعادة بناء كل الاتصالات عند أي تغيير.
        model: Mpris.players
        delegate: Connections {
            target: modelData
            function onIsPlayingChanged() {
                if (modelData.isPlaying)
                    root._noteStarted(modelData);
                root.resolveActivePlayer();
            }
        }
        onObjectAdded: (index, object) => {
            // قد يُسجَّل مشغّل وهو يعمل أصلاً (إقلاع الـ shell أثناء تشغيل موسيقى)
            if (object && object.target)
                root._noteStartedIfPlaying(object.target);
            root.resolveActivePlayer();
        }
        Component.onCompleted: {
            for (let i = 0; i < root.players.length; i++)
                root._noteStartedIfPlaying(root.players[i]);
            root.resolveActivePlayer();
        }
    }

    // بيانات الأغنية
    readonly property string title: (activePlayer && activePlayer.trackTitle) ? activePlayer.trackTitle : "Unknown"
    readonly property string artist: (activePlayer && activePlayer.trackArtist) ? activePlayer.trackArtist : ""
    readonly property string coverArt: (activePlayer && activePlayer.trackArtUrl) ? activePlayer.trackArtUrl : ""

    readonly property string fullInfo: artist ? (artist + " - " + title) : title

    property string lastProcessedSong: ""

    property string aiComment: ""
    property string aiEmotion: ""
    property var aiTags: []

    readonly property double position: activePlayer ? activePlayer.position : 0
    readonly property double length: (activePlayer && activePlayer.length > 0) ? activePlayer.length : 1
    readonly property double progress: position / length

    property var recentTracks: []
    property int _requestSeq: 0

    // ============================================================
    //  سجل اقتراحات الذكاء الاصطناعي + ذاكرة المحادثة
    //  كل اقتراح يُسجَّل مع حالته: pending / opened / played
    // ============================================================
    property var suggestionLog: []
    readonly property int maxSuggestionLog: 12
    readonly property int suggestionExpiryMinutes: 45

    // ============================================================
    //  مراقبة التغييرات
    // ============================================================
    onPlayersChanged: {
        root._cleanupStartedAt();
        root.resolveActivePlayer();
    }

    onFullInfoChanged: {
        if (fullInfo && fullInfo !== "Unknown") {
            console.info("[DEBUG] New song detected:", fullInfo);
        }

        // هل الأغنية التي تعمل الآن هي أحد اقتراحاتنا؟ -> status = played
        root.matchSuggestionsWithNowPlaying();

        if (isPlaying) {
            analysisDebouncer.restart();
        }
    }

    onIsPlayingChanged: {
        console.info("[DEBUG] IsPlaying changed to:", isPlaying);
        if (isPlaying) {
            if (root.fullInfo === root.lastProcessedSong) {
                root.checkRandomResumeComment();
            } else {
                analysisDebouncer.restart();
            }
        } else {
            analysisDebouncer.stop();
        }
    }

    // ============================================================
    //  المنطق والمؤقتات
    // ============================================================
    Timer {
        id: analysisDebouncer
        interval: 1000 * root.timerDelayInSeconds
        repeat: false
        onTriggered: {
            root.processCurrentSong(false); // false تعني هذا ليس تعليق استئناف
        }
    }

    function checkRandomResumeComment() {
        if (Math.random() > 0.95) {
            console.info("[DEBUG] Random Resume Triggered!");
            root.processCurrentSong(true);
        } else {
            console.info("[DEBUG] Random Resume Skipped (Saving tokens).");
        }
    }

    function processCurrentSong(isResumeContext) {
        if (!root.fullInfo || root.fullInfo === "Unknown" || !root.isPlaying) {
            return;
        }

        root.analyzeWithAI(isResumeContext);
    }

    // ============================================================
    //  الذكاء الاصطناعي
    // ============================================================
    function analyzeWithAI(isResumeContext) {
        if (!App.scripts.python || !App.scripts.python.aiService)
            return;

        // تجهيز بيانات السياق
        const currentSongInfo = root.fullInfo; // حفظنا الاسم الحالي للتحقق لاحقاً
        const currentTitle = root.title;
        const currentArtist = root.artist;
        const requestId = ++root._requestSeq;
        const currentTime = new Date().toLocaleTimeString(Qt.locale(), "hh:mm ap");
        const timestamp = formatTime(root.position);
        const resumeTimeStr = isResumeContext ? `Resumed at timestamp ${timestamp}` : "Start of track";

        // تجهيز التاريخ وحساب عدد مرات التشغيل بدقة
        let historyContextMsg = "";
        let lastIndex = -1;
        let previousPlays = 0;
        for (let i = 0; i < root.recentTracks.length; i++) {
            if (root.recentTracks[i].title === currentSongInfo) {
                if (lastIndex === -1)
                    lastIndex = i;
                previousPlays++;
            }
        }
        if (lastIndex !== -1) {
            const songsAgo = lastIndex + 1;
            const totalPlayCount = previousPlays + 1;
            const lastTime = root.recentTracks[lastIndex].time;
            historyContextMsg = `User replayed this specific song. Total plays in recent history: ${totalPlayCount} (this is play #${totalPlayCount}). Last played ${songsAgo} tracks ago at ${lastTime}. Do NOT confuse "${songsAgo} tracks ago" with total play count.`;
        }

        const playHistoryStr = root.recentTracks.slice(0, 7).map(item => `${item.title}:: Played at ${item.time}`).join(" -> ");

        // تجهيز تغذية راجعة عن اقتراحاتنا السابقة (هل فتحها المستخدم؟)
        const suggestionFeedback = root.buildSuggestionFeedback();

        // جلب مستوى الصوت من خدمة النظام
        let volume = "Unknown";
        try {
            if (typeof SystemService !== "undefined")
                volume = Math.round(SystemService.volume * 100) + "%";
        } catch (e) {}

        let player = activePlayer ? activePlayer.identity : "Unknown";

        // بناء الرسالة
        let message = "";
        if (isResumeContext) {
            message = `
[ACTION]: USER RESUMED PLAYBACK
[CURRENTLY_PLAYING]: ${currentSongInfo}
[POSITION]: ${resumeTimeStr}
[SYSTEM]: Player: ${player}, Volume: ${volume}
${suggestionFeedback}
`;
        } else {
            message = `
[PRIMARY_FOCUS]: ${currentSongInfo} (Comment specifically on this song)
[STATE]: Playing now
[CONTEXT]: Time: ${currentTime}, Volume: ${volume}, Player: ${player}
[PLAY_HISTORY]: ${playHistoryStr}
[REPETITION_INFO]: ${historyContextMsg}
${suggestionFeedback}
`;
        }

        root.logAiPayload(message, isResumeContext);

        // =========================================================
        // الاتصال عبر AiService
        // =========================================================
        AiService.sendRequest({ preset: "music", message: message }, function (data) {
            // تجاهل الرد المتأخر إذا تغيرت الأغنية أو صدر طلب أحدث
            if (requestId !== root._requestSeq || root.fullInfo !== currentSongInfo) {
                console.info("[MusicService] Ignoring stale AI response for:", currentSongInfo);
                return;
            }

            const emotion = data.emotion ? data.emotion.toString().trim() : "thinking";
            const comment = data.comment ? data.comment.toString().trim() : "...";
            const tags = data.tags ? data.tags : [];

            root.aiEmotion = emotion;
            root.aiComment = comment;
            root.aiTags = tags;

            console.info(`[MusicService] AI response -> emotion: "${emotion}" | comment: "${comment}" | tags: ${JSON.stringify(tags)}`);

            // تسجيل اقتراحنا الجديد ليُتابع لاحقاً (هل فتحه المستخدم؟)
            root.registerSuggestions(tags, currentSongInfo, currentTitle, currentArtist);

            root.analysisCompleted(emotion, comment, tags);

            // عدم إضافة سجل جديد عند تعليق الاستئناف لنفس الأغنية
            if (!isResumeContext && currentSongInfo !== "") {
                root.addToHistory(currentSongInfo);
                root.lastProcessedSong = currentSongInfo;
            }
        }, function (errorMessage) {
            console.error("[MusicService] AI Failed via Gateway: " + errorMessage);
        }, "MusicService", 2);
    }

    // ============================================================
    //  نظام تتبع الاقتراحات وتغذية راجعة المستخدم
    // ============================================================

    // تطبيع النص للمقارنة: إزالة التشكيل والرموز والكلمات الزخرفية
    function normalizeForMatch(text) {
        if (!text)
            return "";

        let s = String(text).toLowerCase();

        // إزالة التشكيل (العربية واللاتينية)
        s = s.replace(/[\u064B-\u0652\u0670\u0640]/g, "");
        s = s.replace(/[\u0300-\u036f]/g, "");

        // الرموز -> مسافات (مع الحفاظ على الحروف العربية واللاتينية والأرقام)
        s = s.replace(/[^a-z0-9\u00C0-\u024F\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]+/g, " ");

        // كلمات زخرفية لا مهمة للمطابقة
        const noise = ["official", "video", "audio", "lyric", "lyrics", "remix", "remaster", "remastered", "hd", "hq", "4k", "1080p", "mv", "ft", "feat", "featuring", "live", "radio", "edit", "extended", "visualizer", "with", "the", "a"];

        let tokens = s.split(/\s+/).filter(t => t.length > 0 && noise.indexOf(t) === -1);
        return tokens.join(" ");
    }

    // التوكنات الأساسية (بدون أرقام مثل سنوات الإصدار 2011)
    function coreTokens(tokens) {
        let core = tokens.filter(t => !/^[0-9]+$/.test(t));
        if (core.length === 0)
            core = tokens;
        return core;
    }

    // هل الكلمة مميزة بما يكفي للمطابقة؟ (نستبعد الكلمات العامة)
    function isDistinctiveToken(token) {
        if (!token || token.length < 3)
            return false;

        const generic = ["song", "songs", "track", "tracks", "music", "video", "audio", "theme", "single", "album", "part", "vol", "volume", "mix", "version", "session", "remix", "live", "radio", "edit", "featuring", "with", "and", "the", "for", "from", "into", "out", "over", "under", "that", "this", "you", "your", "love"];
        return generic.indexOf(token) === -1;
    }

    // عدد التوكنات المشتركة بين قائمتين
    function countSharedTokens(tokensA, tokensB) {
        let hits = 0;
        for (let i = 0; i < tokensA.length; i++) {
            if (tokensB.indexOf(tokensA[i]) !== -1)
                hits++;
        }
        return hits;
    }

    // هل الأغنية الحالية هي نفس الاقتراح؟ (مطابقة تقريبية آمنة)
    function matchSuggestion(trackFullInfo, trackTitle, suggestionText, trackArtist) {
        const s = root.normalizeForMatch(suggestionText);
        if (!s)
            return false;

        const candidates = [root.normalizeForMatch(trackFullInfo)];
        if (!trackArtist)
            candidates.push(root.normalizeForMatch(trackTitle));

        for (let i = 0; i < candidates.length; i++) {
            const c = candidates[i];
            if (!c)
                continue;

            const sCore = root.coreTokens(s.split(" "));
            const cCore = root.coreTokens(c.split(" "));
            if (sCore.length === 0 || cCore.length === 0)
                continue;

            // 1) تغطية الاقتراح داخل الأغنية
            const hits = root.countSharedTokens(sCore, cCore);
            if (hits / sCore.length >= 0.8)
                return true;

            // 2) تغطية الأغنية داخل الاقتراح (الاقتراح يحمل تفاصيل زائدة مثل السنة أو الفيديو)
            if (cCore.length >= 2) {
                const hits2 = root.countSharedTokens(cCore, sCore);
                if (hits2 / cCore.length >= 0.8)
                    return true;
            }

            // 3) مطابقة الكلمة الأخيرة (الكلمة المميزة في اسم الأغنية)
            //    مثال: "Ummi (أمي)"  vs  "Ommi (with Lyrics) / أمي"
            if (sCore.length >= 2 && cCore.length >= 2) {
                const lastSuggested = sCore[sCore.length - 1];
                const lastCurrent = cCore[cCore.length - 1];

                if (lastSuggested === lastCurrent && root.isDistinctiveToken(lastSuggested) && hits / sCore.length >= 0.5)
                    return true;
            }
        }

        return false;
    }

    // تسجيل اقتراحات الذكاء الاصطناعي الجديدة
    function registerSuggestions(tags, forTrack, forTitle, forArtist) {
        if (!tags || tags.length === 0)
            return;

        const now = Date.now();
        let log = root.suggestionLog.slice();
        let registered = [];
        const trackToCheck = forTrack || root.fullInfo;
        const titleToCheck = forTitle !== undefined ? forTitle : root.title;
        const artistToCheck = forArtist !== undefined ? forArtist : root.artist;

        for (let i = 0; i < tags.length; i++) {
            const title = String(tags[i]).trim();
            if (!title)
                continue;

            // لا نسجّل اقتراح مطابق للأغنية الحالية (الممنوع في البرومبت)
            if (root.matchSuggestion(trackToCheck, titleToCheck, title, artistToCheck))
                continue;

            log.push({
                title: title,
                suggestedFor: forTrack || "",
                suggestedAt: now,
                status: "pending"
            });
            registered.push(title);
        }

        if (log.length > root.maxSuggestionLog)
            log = log.slice(log.length - root.maxSuggestionLog);

        root.suggestionLog = log;

        if (registered.length > 0)
            console.info("[MusicService] Registered suggestion(s): " + registered.join(", "));
        else
            console.info("[MusicService] No new suggestion to register (tags matched the current track)");
    }

    // المستخدم فتح الاقتراح (نقر على الكبسولة/الوسم)
    function markSuggestionOpened(suggestionText) {
        if (!suggestionText)
            return;

        const norm = root.normalizeForMatch(suggestionText);
        if (!norm)
            return;

        const log = root.suggestionLog.slice();

        for (let i = log.length - 1; i >= 0; i--) {
            const rec = log[i];
            if (rec.status !== "pending")
                continue;

            const recNorm = root.normalizeForMatch(rec.title);
            if (recNorm === norm || root.matchSuggestion(suggestionText, suggestionText, rec.title, "")) {
                rec.status = "opened";
                rec.openedAt = Date.now();
                root.suggestionLog = log;
                console.info("[MusicService] Suggestion opened by user:", rec.title);
                return;
            }
        }
    }

    // الأغنية التي تعمل الآن تطابق أحد اقتراحاتنا -> played
    function matchSuggestionsWithNowPlaying() {
        if (!root.title || root.title === "Unknown")
            return;

        const log = root.suggestionLog.slice();
        let changed = false;

        for (let i = log.length - 1; i >= 0; i--) {
            const rec = log[i];
            if (rec.status === "played")
                continue;

            if (root.matchSuggestion(root.fullInfo, root.title, rec.title, root.artist)) {
                rec.status = "played";
                rec.playedAt = Date.now();
                changed = true;
                console.info("[MusicService] Suggestion played by user:", rec.title);
            }
        }

        if (changed)
            root.suggestionLog = log;
    }

    // بناء كتلة التغذية الراجعة التي تُرسل مع كل طلب
    function buildSuggestionFeedback() {
        if (!root.suggestionLog || root.suggestionLog.length === 0)
            return "[SUGGESTION_FEEDBACK]: (none yet - you have not made any recommendation yet)";

        const now = Date.now();
        const expiryMs = root.suggestionExpiryMinutes * 60 * 1000;
        const recent = root.suggestionLog.slice(-6);
        const lines = [];

        for (let i = 0; i < recent.length; i++) {
            const rec = recent[i];
            let status;

            if (rec.status === "played")
                status = "PLAYED (user opened it and started playing it)";
            else if (rec.status === "opened")
                status = "OPENED (user opened it; playback not confirmed)";
            else if (now - rec.suggestedAt > expiryMs)
                status = "EXPIRED (suggested earlier and never opened)";
            else
                status = "PENDING (recently suggested, not opened yet)";

            const time = new Date(rec.suggestedAt).toLocaleTimeString(Qt.locale(), "hh:mm ap");
            lines.push(`- "${rec.title}" -> ${status} | suggested after: "${rec.suggestedFor || "unknown"}" at ${time}`);
        }

        return "[SUGGESTION_FEEDBACK]:\n" + lines.join("\n");
    }

    // ============================================================
    //  دوال مساعدة
    // ============================================================

    // طباعة البيانات المرسلة للذكاء الاصطناعي بشكل واضح في اللوج
    function logAiPayload(message, isResumeContext) {
        const kind = isResumeContext ? "RESUME" : "NEW TRACK";
        const status = root.suggestionStatusSummary();

        console.info("\n╔══════════════ [MusicService] AI PAYLOAD (" + kind + ") ══════════════");
        console.info(message);
        console.info("╚══════════════ [MusicService] END PAYLOAD ══════════════");
        console.info("[MusicService] Suggestion log: " + status);
    }

    // ملخص مختصر لحالات الاقتراحات (للتشخيص السريع)
    function suggestionStatusSummary() {
        if (!root.suggestionLog || root.suggestionLog.length === 0)
            return "empty";

        let played = 0, opened = 0, pending = 0;
        for (let i = 0; i < root.suggestionLog.length; i++) {
            const st = root.suggestionLog[i].status;
            if (st === "played")
                played++;
            else if (st === "opened")
                opened++;
            else
                pending++;
        }
        return `${root.suggestionLog.length} record(s) | played=${played}, opened=${opened}, pending=${pending}`;
    }

    function addToHistory(trackName) {
        if (!trackName)
            return;

        if (recentTracks.length > 0 && recentTracks[0].title === trackName)
            return;

        const timeNow = new Date().toLocaleTimeString(Qt.locale(), "hh:mm ap");
        var newHistory = [
            {
                title: trackName,
                time: timeNow
            }
        ];
        for (var i = 0; i < recentTracks.length && i < 19; i++) {
            newHistory.push(recentTracks[i]);
        }
        recentTracks = newHistory;
        console.info("[DEBUG] History Updated. Last played:", trackName);
    }

    function formatTime(secondsInput) {
        let totalSeconds = Math.floor(secondsInput);

        let minutes = Math.floor(totalSeconds / 60);
        let seconds = totalSeconds % 60;

        let secStr = seconds < 10 ? "0" + seconds : seconds;

        return minutes + ":" + secStr;
    }

    function next() {
        if (activePlayer)
            activePlayer.next();
    }
    function previous() {
        if (activePlayer)
            activePlayer.previous();
    }
    function toggle() {
        if (activePlayer)
            activePlayer.togglePlaying();
    }
    function stop() {
        if (activePlayer)
            activePlayer.stop();
    }
    function cyclePlayers() {
        if (players.length <= 1)
            return;
        // الموضع الحالي حسب المفتاح المحلول (لا حسب فهرس متقلّب)
        let currentIdx = -1;
        for (let i = 0; i < players.length; i++) {
            if (root.playerKey(players[i]) === root._resolvedKey) {
                currentIdx = i;
                break;
            }
        }
        root.selectPlayerManually(players[(currentIdx + 1) % players.length]);
    }

    NibrasShellShortcut {
        name: "nextSong"
        onPressed: root.next()
    }
    NibrasShellShortcut {
        name: "previousSong"
        onPressed: previous()
    }
    NibrasShellShortcut {
        name: "togglePlaying"
        onPressed: toggle()
    }
    NibrasShellShortcut {
        name: "stopPlay"
        onPressed: stop()
    }
}
