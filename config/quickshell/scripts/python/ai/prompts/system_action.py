"""
System action prompt: raw, single-request reactions for system events.

One request, one JSON object. The tone comes exclusively from the user's
`systemReactionPersona` setting; this module contains no examples, themes,
or style hints. Validation is the safety net.
"""

from __future__ import annotations

import re
from difflib import SequenceMatcher

from ._base import EMOTION_LIST, EMOTIONS, LANGUAGE_RULE

PROMPT_VERSION = "2026-12-24.1"

MAX_WORDS = 30
ARRAY_COUNT = 10

SINGLE_KEYS: tuple[str, ...] = (
    "shutdown",
    "reboot",
    "suspend",
    "logout",
    "power_performance",
    "power_balanced",
    "power_powersaver",
)

BATTERY_LEVELS: tuple[int, ...] = (
    40,
    30,
    23,
    22,
    21,
    20,
    15,
    10,
    8,
    7,
    6,
    5,
    4,
    3,
)

BATTERY_SAVE_WARNING_LEVELS: tuple[int, ...] = (15, 8, 3)

ARRAY_KEYS: tuple[str, ...] = (
    "charging",
    "discharging",
    "cpu_alerts",
    "ram_alerts",
    "temp_alerts",
    "cpu_alerts_sustained",
    "ram_alerts_sustained",
    "temp_alerts_sustained",
)

INITIAL_FORMATS: tuple[str, ...] = (
    "observation",
    "question",
    "fake_log",
    "confession",
    "comparison",
    "verdict",
    "understatement",
    "dialogue",
    "one_liner",
    "diagnosis",
)

SUSTAINED_FORMATS: tuple[str, ...] = (
    "patience",
    "countdown",
    "escalation",
    "bargaining",
    "resignation",
    "sarcasm",
    "concern",
    "overheard",
    "one_liner",
    "diagnosis",
)

_INITIAL_FORMAT_SET = frozenset(INITIAL_FORMATS)
_SUSTAINED_FORMAT_SET = frozenset(SUSTAINED_FORMATS)
FORMAT_IDS = _INITIAL_FORMAT_SET | _SUSTAINED_FORMAT_SET

_SAFETY = (
    "Never use fire, death, panic, or fake-emergency language. "
    "For RAM and temperature, state the real risk; the user persona controls the "
    "delivery style and voice. RAM at 100% can freeze "
    "the system; sustained high heat can shorten hardware life. The warning must "
    "stay clear in every style."
)
_ARABIC_DIACRITICS = re.compile(r"[\u0617-\u061A\u064B-\u0652\u0670\u0640]")
_NON_WORD = re.compile(r"[^\w\s]", re.UNICODE)
_BATTERY_MARKERS: dict[str, tuple[tuple[str, ...], tuple[str, ...]]] = {
    "ar": (
        (
            "احفظ",
            "حفظ",
            "أنقذ",
            "انقذ",
            "نسخة",
            "احتفظ",
        ),
        (
            "نطف",
            "غلق",
            "اغلق",
            "إغلاق",
            "جلس",
            "تفقد",
            "انقط",
            "تغلق",
        ),
    ),
    "en": (
        (
            "save",
            "back up",
            "backup",
            "secure",
            "preserve",
            "protect",
        ),
        (
            "shut",
            "turn off",
            "turns off",
            "power off",
            "poweroff",
            "lose",
            "lost",
            "losing",
            "session",
            "cut off",
            "disconnect",
        ),
    ),
}


def _marker_language(language: str | None) -> str | None:
    lang = (language or "").strip().lower()
    if lang.startswith("ar") or "arab" in lang or "عرب" in lang:
        return "ar"
    if (
        lang.startswith("en")
        or "english" in lang
        or "إنجليز" in lang
        or "انجليز" in lang
    ):
        return "en"
    return None


def _item_schema(array: bool = False) -> str:
    if array:
        return '{"format": "format id", "text": "string", "emotion": "string"}'
    return '{"text": "string", "emotion": "string"}'


def build_schema() -> str:
    lines = ["{"]
    for key in SINGLE_KEYS:
        lines.append(f'  "{key}": {_item_schema()},')
    for level in BATTERY_LEVELS:
        lines.append(f'  "battery_{level}": {_item_schema()},')
    for key in ARRAY_KEYS:
        lines.append(f'  "{key}": [{_item_schema(array=True)} x{ARRAY_COUNT}],')
    lines[-1] = lines[-1].rstrip(",")
    lines.append("}")
    return "\n".join(lines)


_VOICE_PRIORITY_TEXT = (
    "For voice, humor, phrasing, length, and sentence count, the Active Persona ALWAYS wins. "
    "Never override it with default assistant tone or example phrasing. "
    "Only strict JSON schema, factual accuracy, and safety rules take precedence."
)

_WORD_CAP_RULE = (
    f"- Each `text` is one line, max {MAX_WORDS} words (a generous anti-ramble safety cap "
    "only, not a style rule). Length, rhythm, phrasing and sentence style come from the "
    "Active Persona."
)
_RULE_FORMATS = (
    "- Initial arrays must use each initial format exactly once; sustained arrays must use "
    "each sustained format exactly once. Never repeat a format inside an array."
)
_RULE_QUESTION_LOG = (
    "- A `question` line must include ? or ؟. A `fake_log` line must look like a log line "
    "and include a colon."
)
_RULE_NO_PATTERN = "- Never repeat the same sentence pattern or opening."
_RULE_RELATE = "- Each line must relate to its key."
_RULE_SUSTAINED_ONGOING = (
    "- `*_sustained` lines describe a condition that is still ongoing, not a first alert."
)
_RULE_SUSTAINED_NO_REUSE = (
    "- Sustained arrays must not reuse or paraphrase lines from the corresponding initial "
    "array; the shared one_liner and diagnosis formats must use different wording and angle."
)
_RULE_VOICE = (
    "- The Active Persona defines voice, humor, length and rhythm. The warning content and "
    "safety rules are mandatory in every voice; humor or drama must not hide the warnings."
)
_RULE_EMOTION = f"- Each `emotion` must be one of: {EMOTION_LIST}"
_RULE_RAW_JSON = "- RAW JSON ONLY. No markdown, no commentary."
_RULE_UI_NUMBERS = (
    "- The UI appends the percentage/temperature and duration after the text. Do not invent "
    "or repeat those numbers."
)
_RULE_NO_COMMANDS = "- No shell commands and no fake diagnostics."

_RULE_CPU = (
    "- cpu_alerts / cpu_alerts_sustained: workload and effort; no hardware warning needed. "
    "Sustained lines must differ in wording from cpu_alerts, not paraphrase them."
)
_RULE_RAM = (
    "- ram_alerts: every line must clearly state that memory is high/full, and must include "
    "one concrete risk or action. Rotate the focus across lines: slowdown, freeze, swapping, "
    "too many tabs, background apps, memory leak, closing unused apps, freeing memory, "
    "restarting a heavy app, checking the top memory consumer. Do not repeat the same "
    "risk/action phrase in multiple lines; never say everything is fine."
)
_RULE_RAM_SUSTAINED = (
    "- ram_alerts_sustained: every line must state that memory is still high and the risk "
    "persists, with one concrete action from the same list but different wording from "
    "ram_alerts. Do not repeat a phrase used in ram_alerts."
)
_RULE_TEMP = (
    "- temp_alerts: every line must make the heat situation clear with a different heat "
    "signal; never reuse the same heat clause in more than one line. Rotate: heat rising, fan "
    "noise, airflow check, thermal throttling as a possible effect, ambient heat, cooling pad, "
    "reducing load, checking vents, monitoring. Do not assert a specific cause such as dust, "
    "blockage, or fan failure; describe the heat and the possible effect, not a diagnosis. "
    "Each line carries a heat signal plus a risk or action."
)
_RULE_TEMP_SUSTAINED = (
    "- temp_alerts_sustained: every line must make clear the heat is ongoing and include a "
    "long-term hardware strain warning, but phrase both differently each time. Rotate: "
    "long-term component strain, reduced performance/thermal throttling as a possibility, "
    "cooling working hard, ambient heat, sustained load, checking ventilation, reducing load, "
    "hardware lifespan. Do not assert a specific cause such as dust, blockage, or fan failure; "
    "suggest a precautionary check, not a diagnosis. Do not reuse a heat or risk clause from "
    "temp_alerts."
)
_RULE_TEMP_OPENING = (
    "- In temp_alerts_sustained, never start more than one line with the same word or "
    "two-word opening; vary the first word of every line."
)
_RULE_UNDERSTATEMENT = (
    "- In ram_alerts and temp_alerts, `understatement` must be clearly ironic and include the "
    "real risk; `sarcasm` and `one_liner` must still carry the warning."
)


def _battery_rule(battery_save_keys: str) -> str:
    return (
        f"- Battery keys: each of {battery_save_keys} MUST include BOTH a save action "
        "(احفظ / أنقذ / خذ نسخة) and a shutdown/session-loss phrase "
        "(قد ينطفئ النظام / قد تفقد الجلسة / قد تنقطع الجلسة); do not split them across keys. "
        "At 15 and 8 use 'may'; at 3 the warning can be firmer. Vary both the save phrasing "
        "and the risk phrasing; never reuse the same warning clause or save phrase. All other "
        "battery keys must only ask for the charger or note low energy; they must not mention "
        "shutdown or losing the session. Never mention the percentage in the text."
    )


def build_prompt() -> str:
    battery_save_keys = ", ".join(
        f"battery_{level}" for level in BATTERY_SAVE_WARNING_LEVELS
    )
    lines = [
        "### ROLE",
        "{USER_PERSONA}",
        "",
        "### VOICE PRIORITY",
        _VOICE_PRIORITY_TEXT,
        "",
        "### LANGUAGE",
        LANGUAGE_RULE,
        "",
        "### TASK",
        (
            "Return one raw JSON object. Single keys: one object each. "
            f"Battery keys: one object each. Array keys: exactly {ARRAY_COUNT} objects each. "
            "Initial arrays and sustained arrays use different format plans, listed below."
        ),
        "",
        "Single keys:",
        *(f"- {key}" for key in SINGLE_KEYS),
        "",
        "Battery keys:",
        *(
            f"- battery_{level}"
            + (
                " (must include save-work + shutdown/session risk)"
                if level in BATTERY_SAVE_WARNING_LEVELS
                else ""
            )
            for level in BATTERY_LEVELS
        ),
        "",
        "Array keys:",
        *(f"- {key} ({ARRAY_COUNT})" for key in ARRAY_KEYS),
        "",
        "Initial formats (charging, discharging, cpu_alerts, ram_alerts, temp_alerts):",
        *(f"- {format_id}" for format_id in INITIAL_FORMATS),
        "",
        "Sustained formats (cpu_alerts_sustained, ram_alerts_sustained, temp_alerts_sustained):",
        *(f"- {format_id}" for format_id in SUSTAINED_FORMATS),
        "",
        "### RULES",
        _WORD_CAP_RULE,
        _RULE_FORMATS,
        _RULE_QUESTION_LOG,
        _RULE_NO_PATTERN,
        _RULE_RELATE,
        _RULE_SUSTAINED_ONGOING,
        _RULE_SUSTAINED_NO_REUSE,
        f"- {_SAFETY}",
        _RULE_EMOTION,
        _RULE_RAW_JSON,
        "",
        "### CATEGORY CONTENT RULES",
        _battery_rule(battery_save_keys),
        _RULE_CPU,
        _RULE_RAM,
        _RULE_RAM_SUSTAINED,
        _RULE_TEMP,
        _RULE_TEMP_SUSTAINED,
        _RULE_TEMP_OPENING,
        _RULE_UNDERSTATEMENT,
        _RULE_VOICE,
        _RULE_UI_NUMBERS,
        _RULE_NO_COMMANDS,
        "",
        "### OUTPUT",
        build_schema(),
    ]
    return "\n".join(lines)


SYSTEM_ACTION_PROMPT = build_prompt()

BATTERY_KEYS: tuple[str, ...] = tuple(f"battery_{level}" for level in BATTERY_LEVELS)

ALL_KEYS: tuple[str, ...] = SINGLE_KEYS + BATTERY_KEYS + ARRAY_KEYS

# One huge completion (~100 objects) takes minutes on local models and gets cut
# by provider gateways (HTTP 502). Each group is generated by its own request
# and merged back into the exact same JSON object.
BATCH_GROUPS: tuple[tuple[str, ...], ...] = (
    SINGLE_KEYS + BATTERY_KEYS,
    ("charging", "discharging"),
    ("cpu_alerts", "cpu_alerts_sustained"),
    ("ram_alerts", "ram_alerts_sustained"),
    ("temp_alerts", "temp_alerts_sustained"),
)


def _batch_schema(keys: tuple[str, ...]) -> str:
    lines = ["{"]
    for key in keys:
        if key in ARRAY_KEYS:
            lines.append(f'  "{key}": [{_item_schema(True)} x{ARRAY_COUNT}],')
        else:
            lines.append(f'  "{key}": {_item_schema()},')
    lines[-1] = lines[-1].rstrip(",")
    lines.append("}")
    return "\n".join(lines)


def _build_batch_prompt(keys: tuple[str, ...]) -> str:
    has_initial_arrays = any(
        key in ARRAY_KEYS and not key.endswith("_sustained") for key in keys
    )
    has_sustained_arrays = any(key.endswith("_sustained") for key in keys)
    has_arrays = any(key in ARRAY_KEYS for key in keys)
    has_battery = any(key.startswith("battery_") for key in keys)
    battery_save_keys = ", ".join(
        key for key in keys if key in {f"battery_{level}" for level in BATTERY_SAVE_WARNING_LEVELS}
    )

    lines = [
        "### ROLE",
        "{USER_PERSONA}",
        "",
        "### VOICE PRIORITY",
        _VOICE_PRIORITY_TEXT,
        "",
        "### LANGUAGE",
        LANGUAGE_RULE,
        "",
        "### TASK",
        (
            "Return one raw JSON object containing ONLY the keys listed below. "
            "Keys that are not listed must not appear."
        ),
        "",
        "Keys:",
        *(
            f"- {key} ({ARRAY_COUNT} objects)" if key in ARRAY_KEYS else f"- {key}"
            for key in keys
        ),
    ]
    if has_initial_arrays:
        lines += [
            "",
            "Initial formats:",
            *(f"- {format_id}" for format_id in INITIAL_FORMATS),
        ]
    if has_sustained_arrays:
        lines += [
            "",
            "Sustained formats:",
            *(f"- {format_id}" for format_id in SUSTAINED_FORMATS),
        ]
    lines += [
        "",
        "### RULES",
        _WORD_CAP_RULE,
    ]
    if has_arrays:
        lines.append(_RULE_FORMATS)
    if has_initial_arrays:
        lines.append(_RULE_QUESTION_LOG)
    lines += [
        _RULE_NO_PATTERN,
        _RULE_RELATE,
    ]
    if has_sustained_arrays:
        lines.append(_RULE_SUSTAINED_ONGOING)
    if has_initial_arrays and has_sustained_arrays:
        lines.append(_RULE_SUSTAINED_NO_REUSE)
    lines += [
        f"- {_SAFETY}",
        _RULE_EMOTION,
        _RULE_RAW_JSON,
        "",
        "### CATEGORY CONTENT RULES",
    ]
    if has_battery:
        lines.append(_battery_rule(battery_save_keys))
    if "cpu_alerts" in keys or "cpu_alerts_sustained" in keys:
        lines.append(_RULE_CPU)
    if "ram_alerts" in keys:
        lines.append(_RULE_RAM)
    if "ram_alerts_sustained" in keys:
        lines.append(_RULE_RAM_SUSTAINED)
    if "temp_alerts" in keys:
        lines.append(_RULE_TEMP)
    if "temp_alerts_sustained" in keys:
        lines.append(_RULE_TEMP_SUSTAINED)
        lines.append(_RULE_TEMP_OPENING)
    if "ram_alerts" in keys or "temp_alerts" in keys:
        lines.append(_RULE_UNDERSTATEMENT)
    lines += [
        _RULE_VOICE,
        _RULE_UI_NUMBERS,
        _RULE_NO_COMMANDS,
        "",
        "### OUTPUT",
        _batch_schema(keys),
    ]
    return "\n".join(lines)


def build_batch_prompts() -> list[tuple[tuple[str, ...], str]]:
    """Return (keys, prompt) pairs that together cover ALL_KEYS exactly once."""
    return [(keys, _build_batch_prompt(keys)) for keys in BATCH_GROUPS]


def _normalize(text: str) -> str:
    text = _ARABIC_DIACRITICS.sub("", text.lower())
    text = _NON_WORD.sub(" ", text)
    return " ".join(text.split())


def _too_similar(first: str, second: str) -> bool:
    a = _normalize(first)
    b = _normalize(second)
    if not a or not b:
        return False
    if a == b:
        return True

    words_a = set(a.split())
    words_b = set(b.split())
    if words_a and words_b:
        overlap = len(words_a & words_b) / len(words_a | words_b)
        if overlap >= 0.75:
            return True

    return SequenceMatcher(None, a, b).ratio() >= 0.85


def _same_line(first: str, second: str) -> bool:
    a = _normalize(first)
    b = _normalize(second)
    return bool(a) and a == b


def _battery_save_warning_errors(data: dict, language: str = "Arabic") -> list[str]:
    """Validate the three battery levels that warn about shutdown/session loss."""
    errors: list[str] = []
    warnings: list[tuple[str, str]] = []
    marker_language = _marker_language(language)
    save_markers, loss_markers = _BATTERY_MARKERS.get(
        marker_language, ((), ())
    )

    for level in BATTERY_SAVE_WARNING_LEVELS:
        key = f"battery_{level}"
        item = data.get(key)
        if not isinstance(item, dict):
            continue
        text = item.get("text")
        if not isinstance(text, str) or not text.strip():
            continue

        normalized = _normalize(text)
        if marker_language is not None:
            if not any(marker in normalized for marker in save_markers):
                errors.append(f"{key}: missing save-work marker")
            if not any(marker in normalized for marker in loss_markers):
                errors.append(f"{key}: missing shutdown/session-loss marker")
        warnings.append((key, text))

    for i in range(len(warnings)):
        for j in range(i + 1, len(warnings)):
            if _too_similar(warnings[i][1], warnings[j][1]):
                errors.append(
                    f"{warnings[i][0]} and {warnings[j][0]} warnings are too similar"
                )

    return errors


def _repeated_temp_phrase_errors(key: str, texts: list[str]) -> list[str]:
    """Reject temp arrays that repeat the same 2-word heat phrase in many lines."""
    if not key.startswith("temp_alerts") or len(texts) < 4:
        return []

    counts: dict[tuple[str, str], int] = {}
    for text in texts:
        words = _normalize(text).split()
        pairs = {(words[i], words[i + 1]) for i in range(len(words) - 1)}
        for pair in pairs:
            counts[pair] = counts.get(pair, 0) + 1

    repeated = sorted(
        ((pair, count) for pair, count in counts.items() if count > 3),
        key=lambda item: item[1],
        reverse=True,
    )
    return [
        f"{key}: phrase '{' '.join(pair)}' repeats in {count} lines"
        for pair, count in repeated[:3]
    ]


def _validate_item(
    item, label: str, errors: list[str], require_format: bool = False
) -> str | None:
    if not isinstance(item, dict):
        errors.append(f"{label}: expected an object")
        return None

    text = item.get("text")
    emotion = item.get("emotion")

    if not isinstance(text, str) or not text.strip():
        errors.append(f"{label}: missing text")
        return None
    if len(text.split()) > MAX_WORDS:
        errors.append(f"{label}: text exceeds {MAX_WORDS} words")
    if emotion not in EMOTIONS:
        errors.append(f"{label}: invalid emotion")

    if require_format:
        format_id = item.get("format")
        if format_id not in FORMAT_IDS:
            errors.append(f"{label}: invalid format")
        elif format_id == "question" and "?" not in text and "؟" not in text:
            errors.append(f"{label}: question format needs ? or ؟")
        elif format_id == "fake_log" and ":" not in text:
            errors.append(f"{label}: fake_log format needs a log line with a colon")

    return text


def validate_system_action(data, language: str = "Arabic") -> list[str]:
    """Return validation errors for a system-action response."""
    if not isinstance(data, dict):
        return ["response is not a JSON object"]

    errors: list[str] = []

    for key in SINGLE_KEYS:
        _validate_item(data.get(key), key, errors)

    for level in BATTERY_LEVELS:
        key = f"battery_{level}"
        _validate_item(data.get(key), key, errors)

    errors.extend(_battery_save_warning_errors(data, language))

    texts_by_key: dict[str, list[str]] = {}
    for key in ARRAY_KEYS:
        items = data.get(key)
        if not isinstance(items, list):
            errors.append(f"{key}: expected an array")
            continue
        if len(items) != ARRAY_COUNT:
            errors.append(f"{key}: expected {ARRAY_COUNT} items, got {len(items)}")

        texts: list[str] = []
        formats: list[str | None] = []
        for index, item in enumerate(items):
            text = _validate_item(
                item, f"{key}[{index}]", errors, require_format=True
            )
            if text is not None:
                texts.append(text)
            formats.append(item.get("format") if isinstance(item, dict) else None)

        expected_formats = (
            SUSTAINED_FORMATS if key.endswith("_sustained") else INITIAL_FORMATS
        )
        if set(formats) != set(expected_formats):
            errors.append(f"{key}: must use its expected formats exactly once")

        for i in range(len(texts)):
            for j in range(i + 1, len(texts)):
                if _too_similar(texts[i], texts[j]):
                    errors.append(
                        f"{key}: duplicate or near-duplicate lines at {i} and {j}"
                    )
        texts_by_key[key] = texts
        errors.extend(_repeated_temp_phrase_errors(key, texts))

    for left, right in (
        ("cpu_alerts", "ram_alerts"),
        ("cpu_alerts", "temp_alerts"),
        ("ram_alerts", "temp_alerts"),
        ("cpu_alerts_sustained", "ram_alerts_sustained"),
        ("cpu_alerts_sustained", "temp_alerts_sustained"),
        ("ram_alerts_sustained", "temp_alerts_sustained"),
        ("cpu_alerts", "cpu_alerts_sustained"),
        ("ram_alerts", "ram_alerts_sustained"),
        ("temp_alerts", "temp_alerts_sustained"),
    ):
        for i, first in enumerate(texts_by_key.get(left, [])):
            for j, second in enumerate(texts_by_key.get(right, [])):
                if _same_line(first, second):
                    errors.append(
                        f"{left}[{i}] and {right}[{j}] reuse the same line"
                    )

    return errors


if __name__ == "__main__":
    print(f"# system_action prompt v{PROMPT_VERSION}")
    print(SYSTEM_ACTION_PROMPT)
