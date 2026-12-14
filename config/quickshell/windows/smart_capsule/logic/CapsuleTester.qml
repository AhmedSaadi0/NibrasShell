pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower
import "root:/config/ConstValues.js" as C
import "root:/config"
import "root:/themes"
import "root:/services"

Singleton {
    id: root

    property int _previewCursor: 0

    // دالة مساعدة للاختيار العشوائي من المصفوفات
    function getRandom(arr) {
        return arr[Math.floor(Math.random() * arr.length)];
    }

    function _previewEntries() {
        const data = SystemService.systemActionResponses;
        const entries = [];
        if (!data)
            return entries;

        const keys = Object.keys(data);
        for (let k = 0; k < keys.length; k++) {
            const key = keys[k];
            const value = data[key];
            if (Array.isArray(value)) {
                for (let i = 0; i < value.length; i++)
                    entries.push({ key: key, index: i });
            } else {
                entries.push({ key: key, index: -1 });
            }
        }
        return entries;
    }

    function previewNext() {
        const entries = root._previewEntries();
        if (entries.length === 0) {
            console.warn("[Preview] No system actions loaded.");
            return;
        }
        const entry = entries[root._previewCursor % entries.length];
        root._previewCursor = (root._previewCursor + 1) % entries.length;
        root.previewSystemAction(entry.key, entry.index);
    }

    function previewSystemAction(key, index) {
        const data = SystemService.systemActionResponses;
        if (!data || !data[key]) {
            console.warn("[Preview] Unknown key:", key);
            return;
        }

        const entry = data[key];
        const safeIndex = (typeof index === "number" && index >= 0)
            ? Math.floor(index) : 0;
        const item = Array.isArray(entry) ? entry[safeIndex % entry.length] : entry;
        if (!item || !item.text) {
            console.warn("[Preview] Missing response:", key, index);
            return;
        }

        console.info(`[Preview] ${key}[${Array.isArray(entry) ? safeIndex : "-"}] format=${item.format || "-"}`);

        if (key.indexOf("battery_") === 0) {
            CapsuleCoordinator.triggerBatteryAlert(Number(key.substring(8)));
            return;
        }
        if (key === "charging" || key === "discharging") {
            CapsuleCoordinator.handleChargingState(key, safeIndex);
            return;
        }
        if (key.endsWith("_sustained")) {
            if (key.indexOf("temp_") === 0)
                CapsuleCoordinator.handleTemperatureAlert(93, false, true, 300000, safeIndex);
            else if (key.indexOf("cpu_") === 0)
                CapsuleCoordinator.handleResourceAlert("CPU", 0.93, false, true, 300000, safeIndex);
            else if (key.indexOf("ram_") === 0)
                CapsuleCoordinator.handleResourceAlert("RAM", 0.93, false, true, 300000, safeIndex);
            return;
        }
        if (key.endsWith("_alerts")) {
            if (key.indexOf("temp_") === 0)
                CapsuleCoordinator.handleTemperatureAlert(93, false, false, 0, safeIndex);
            else if (key.indexOf("cpu_") === 0)
                CapsuleCoordinator.handleResourceAlert("CPU", 0.93, false, false, 0, safeIndex);
            else if (key.indexOf("ram_") === 0)
                CapsuleCoordinator.handleResourceAlert("RAM", 0.93, false, false, 0, safeIndex);
            return;
        }

        if (key.indexOf("power_") === 0) {
            const profile = key === "power_performance"
                ? PowerProfile.Performance
                : key === "power_powersaver"
                    ? PowerProfile.PowerSaver
                    : PowerProfile.Balanced;
            CapsuleCoordinator.handlePowerProfileChange(profile);
            return;
        }

        let icon = "󰍹";
        let color = ThemeManager.selectedTheme.colors.primary;
        let fallbackEmotion = item.emotion || "thinking";
        let fallbackText = "System action";
        if (key === "shutdown") {
            icon = "\uf011";
            color = ThemeManager.selectedTheme.colors.error;
            fallbackEmotion = "sleeping";
            fallbackText = "System shutting down... Goodbye!";
        } else if (key === "reboot") {
            icon = "\uf01e";
            color = ThemeManager.selectedTheme.colors.secondary;
            fallbackEmotion = "happy";
            fallbackText = "System is restarting...";
        } else if (key === "suspend") {
            icon = "\uf186";
            color = ThemeManager.selectedTheme.colors.tertiary;
            fallbackEmotion = "sleeping";
            fallbackText = "System is going to sleep...";
        } else if (key === "logout") {
            icon = "\uf08b";
            fallbackEmotion = "wink";
            fallbackText = "Logging out... See you soon!";
        }

        CapsuleCoordinator.showSystemAction(
            key, fallbackEmotion, fallbackText, icon, color, 5000
        );
    }

    // ========================================================================
    // 1. 🌤️ Weather Test Shortcut
    // ========================================================================
    NibrasShellShortcut {
        name: "testCapsuleWeather" // تأكد من إضافة هذا الاسم في ملف الاختصارات لديك لربطه بمفتاح
        onPressed: {
            // احتمالية 30% أن يكون الطقس عاجلاً/خطيراً
            const isUrgent = Math.random() < 0.3;

            // بنك بيانات الطقس العادي
            const normalWeather = [
                {
                    text: "السماء صافية، درجة الحرارة 24°C. يوم مثالي للمشي.",
                    icon: "",
                    emotion: "happy",
                    bg1: ThemeManager.selectedTheme.colors.primary,
                    bg2: ThemeManager.selectedTheme.colors.secondary
                },
                {
                    text: "غائم جزئياً، 19°C. احتمالية خفيفة للأمطار.",
                    icon: "",
                    emotion: "thinking",
                    bg1: ThemeManager.selectedTheme.colors.surfaceContainerHigh,
                    bg2: ThemeManager.selectedTheme.colors.primaryContainer
                },
                {
                    text: "أمطار خفيفة، 15°C. لا تنس مظلتك.",
                    icon: "",
                    emotion: "wink",
                    bg1: ThemeManager.selectedTheme.colors.surfaceContainerHigh,
                    bg2: ThemeManager.selectedTheme.colors.primary
                }
            ];

            // بنك بيانات الطقس الخطر
            const urgentWeather = [
                {
                    text: "تحذير: عاصفة رعدية قوية تقترب خلال 10 دقائق!",
                    icon: "",
                    emotion: "shocked",
                    bg1: ThemeManager.selectedTheme.colors.secondary,
                    bg2: ThemeManager.selectedTheme.colors.primaryContainer
                },
                {
                    text: "تنبيه حرارة: درجة الحرارة تجاوزت 45°C، تجنب الشمس.",
                    icon: "",
                    emotion: "dead",
                    bg1: ThemeManager.selectedTheme.colors.error,
                    bg2: ThemeManager.selectedTheme.colors.secondary
                },
                {
                    text: "عاجل: رياح قوية جداً (80 كم/س). ابق في الداخل.",
                    icon: "",
                    emotion: "suspicious",
                    bg1: ThemeManager.selectedTheme.colors.tertiary,
                    bg2: ThemeManager.selectedTheme.colors.secondary
                }
            ];

            const data = isUrgent ? getRandom(urgentWeather) : getRandom(normalWeather);

            console.log("🧪 Test: Weather -> Urgent:", isUrgent, "|", data.text);

            // إرسال البيانات للمنسق
            CapsuleCoordinator.handleWeatherUpdate({
                urgent_alert: isUrgent,
                smart_summary: {
                    summary_text: data.text
                },
                ui: {
                    emotion: data.emotion,
                    icon: data.icon,
                    bg_color1: data.bg1,
                    bg_color2: data.bg2,
                    fg_color: ThemeManager.selectedTheme.colors.onPrimary
                }
            });
        }
    }

    // ========================================================================
    // 2. 🔋 Battery Test Shortcut
    // ========================================================================
    NibrasShellShortcut {
        name: "testCapsuleBattery"
        onPressed: {
            // مستويات مختلفة للاختبار (تحذير، منخفض، حرج، احتضار)
            const levels = [25, 20, 15, 10, 8, 4];
            const randomLevel = getRandom(levels);

            console.log("🧪 Test: Battery -> Level:", randomLevel + "%");

            // إرسال البيانات للمنسق
            CapsuleCoordinator.triggerBatteryAlert(randomLevel);
        }
    }

    // ========================================================================
    // 3. 🎵 Music AI Test Shortcut
    // ========================================================================
    NibrasShellShortcut {
        name: "testCapsuleMusic"
        onPressed: {
            const musicScenarios = [
                // 1. نص متوسط + تاقات قليلة (الوضع الطبيعي)
                {
                    emotion: "happy",
                    comment: "إيقاع هذه الأغنية يرفع المعنويات! يبدو أنك في مزاج جيد.",
                    tags: ["Pop", "Energy", "Hits"]
                },

                // 2. نص طويل جداً + تاقات قليلة (اختبار التفاف النص Text Wrap)
                {
                    emotion: "sad",
                    comment: "كلمات الأغنية تعبر عن حنين عميق للماضي، اللحن يمزج بين الشجن والأمل بطريقة فنية معقدة تلامس المشاعر.",
                    tags: ["Classic", "Soul"]
                },

                // 3. نص قصير + تاقات كثيرة جداً (اختبار نزول التاقات لأسطر جديدة Flow Wrap)
                {
                    emotion: "shocked",
                    comment: "واو! هذا السولو للجيتار سريع جداً ومذهل!",
                    tags: ["Rock", "Metal", "Guitar", "Solo", "Fast", "Live", "Concert", "Electric", "Band", "Legend"]
                },

                // 4. نص طويل + تاقات كثيرة (اختبار أقصى تمدد للطول والعرض Stress Test)
                {
                    emotion: "thinking",
                    comment: "التركيب الموسيقي هنا معقد جداً، مزيج بين الجاز والكلاسيك يخلق تجربة استماع فريدة تتطلب تركيزاً عالياً لفهم الطبقات.",
                    tags: ["Jazz", "Classic", "Fusion", "Instrumental", "Piano", "Saxophone", "Bass", "Rhythm", "Theory", "Art"]
                },

                // 5. نص قصير + بدون تاقات (اختبار أن المساحة السفلية تختفي تماماً)
                {
                    emotion: "listening",
                    comment: "هدوء البيانو يساعد على التركيز العميق.",
                    tags: []
                }
            ];

            const data = getRandom(musicScenarios);

            console.log("🧪 Test: Music AI -> Emotion:", data.emotion);

            // إرسال البيانات للمنسق
            CapsuleCoordinator.handleMusicAnalysis(data.emotion, data.comment, data.tags);
        }
    }

    // ========================================================================
    // 4. 🖥️ System (Volume/Brightness) Test Shortcut
    // ========================================================================
    NibrasShellShortcut {
        name: "testCapsuleSystem"
        onPressed: {
            // اختيار عشوائي بين الصوت والسطوع
            const isVolume = Math.random() > 0.5;

            // قيمة عشوائية
            const randomVal = Math.random().toFixed(2); // 0.00 to 1.00

            console.log("🧪 Test: System ->", isVolume ? "Volume" : "Brightness", randomVal);

            // بما أن المنسق يقرأ القيم الحقيقية من SystemService،
            // سنقوم هنا بمحاكاة الطلب المباشر للكبسولة (Mocking the request)
            // لأننا لا نستطيع تغيير مستوى صوت النظام الحقيقي عشوائياً بسهولة دون إزعاج

            if (isVolume) {
                // محاكاة منطق الصوت
                CapsuleManager.request({
                    priority: C.TRANSIENT,
                    source: C.SRC_SYSTEM,
                    icon: "",
                    text: Math.round(randomVal * 100) + "%",
                    progress: randomVal,
                    withProgress: true,
                    timeout: 2000
                });
                // محاكاة حركة العين المرتبطة بالصوت
                if (typeof EyeController !== "undefined")
                    EyeController.showEmotion("wink", 1000);
            } else {
                // محاكاة منطق السطوع
                CapsuleManager.request({
                    priority: C.TRANSIENT,
                    source: C.SRC_SYSTEM,
                    icon: "",
                    text: Math.round(randomVal * 100) + "%",
                    progress: randomVal,
                    withProgress: true,
                    timeout: 2000
                });
                // محاكاة حركة العين المرتبطة بالسطوع
                if (typeof EyeController !== "undefined")
                    EyeController.showEmotion("focused", 1000);
            }
        }
    }

    NibrasShellShortcut {
        name: "testSystemAction"
        onPressed: root.previewNext()
    }
}
