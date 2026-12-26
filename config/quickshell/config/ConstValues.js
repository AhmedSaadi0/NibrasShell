// Menu Values
var DASHBOARD_MENU_INDEX = 0;
var NOTIFICATION_MENU_INDEX = 1;
var WEATHER_MENU_INDEX = 2;
var MONIROTS_MENU_INDEX = 3;
var NETWORK_MENU_INDEX = 4;
var CLIPBOARD_MENU_INDEX = 5;
var TODO_MENU_INDEX = 6;
var TRANSLATE_MENU_INDEX = 7;
var AI_BOT_MENU_INDEX = 8;
var FAVIORTE_APPS_MENU_INDEX = 9;
var APPLICATIONS_MENU_INDEX = 9;

// --- Smart Capsule Priorities (مستويات الأهمية) ---
const IDLE = 0; // الساعة (الوضع الافتراضي)
const HOVER = 1; // عند تمرير الماوس
const TRANSIENT = 2; // تنبيهات سريعة (صوت، سطوع، تغيير أغنية)
const NOTIFICATION = 3;
const WARNING = 4; // تحذيرات (بطارية، طقس)
const CRITICAL = 5; // أخطاء حرجة

// --- Data Sources (مصادر البيانات) ---
const SRC_MUSIC = "music";
const SRC_SYSTEM = "system";
const SRC_BATTERY = "battery";
const SRC_WEATHER = "weather";
const SRC_TODO = "todo";

// --- AI failures that must not show a capsule (معرّفات/بريستات) ---
const SILENT_AI_FAILURES = ["MusicService", "music", "weather", "system"];

// --- AI request source classification (single source of truth) ---
// Exact tokens first; only spike_analyze_* uses an explicit prefix match.
const AI_SOURCE_KIND_MAP = {
  weather: "weather",
  weatherservice: "weather",
  todo: "todo",
  todoservice: "todo",
  bootdetails: "boot_analysis",
  boot_analyze: "boot_analysis",
  bootsolutions: "boot_solutions",
  boot_solution: "boot_solutions",
  systemactions: "action",
  system_action: "action",
  music: "music",
  musicservice: "music",
  idle_capsule: "idle_responses",
  hoverresponsesidle: "idle_responses",
  hoverresponsesstartup: "idle_responses",
  color_palette: "theme_assistant",
  color_palette_ai: "theme_assistant",
  spike_analyze: "spike",
};

function aiSourceKind(requestId, preset) {
  const values = preset === undefined ? [requestId] : [requestId, preset];
  for (let i = 0; i < values.length; i++) {
    const raw = values[i];
    const key = String(raw === undefined || raw === null ? "" : raw)
      .trim()
      .toLowerCase();
    if (key === "") continue;
    if (Object.prototype.hasOwnProperty.call(AI_SOURCE_KIND_MAP, key))
      return AI_SOURCE_KIND_MAP[key];
    if (key.indexOf("spike_analyze_") === 0) return "spike";
  }
  return "";
}

// --- Capsule States (حالة النافذة) ---
const STATE_IDLE = "idle";
const STATE_EXPANDED = "expanded";

const FLOATING = "floating";
const DOCKED_FIXED_BAR = "docked_fixed_bar";
const DOCKED_MOVING_BAR = "docked_moving_bar";

const M3_BUTTON_RADIUS_DIVISOR = 1.3;

// --- App Launcher Dimensions (أبعاد مشغل التطبيقات) ---
const APP_ITEM_HEIGHT = 64;
const APP_ICON_CONTAINER_SIZE = 44;
const APP_ICON_SIZE = 38;
const CONTEXT_MENU_WIDTH = 200;
const CONTEXT_MENU_ITEM_HEIGHT = 36;

// Shared between Dock and BottomLauncher click-through cutout geometry.
const DOCK_BOTTOM_MARGIN = 12;
