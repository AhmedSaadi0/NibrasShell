import importlib
import sys
import unittest
import uuid
from pathlib import Path

AI_DIR = Path(__file__).resolve().parents[1] / "scripts" / "python" / "ai"
sys.path.insert(0, str(AI_DIR))

# The AI package lives outside this test directory; import it dynamically.
system_action = importlib.import_module("prompts.system_action")

ARRAY_COUNT = system_action.ARRAY_COUNT
ARRAY_KEYS = system_action.ARRAY_KEYS
BATTERY_LEVELS = system_action.BATTERY_LEVELS
BATTERY_SAVE_WARNING_LEVELS = system_action.BATTERY_SAVE_WARNING_LEVELS
INITIAL_FORMATS = system_action.INITIAL_FORMATS
SINGLE_KEYS = system_action.SINGLE_KEYS
SUSTAINED_FORMATS = system_action.SUSTAINED_FORMATS
SYSTEM_ACTION_PROMPT = system_action.SYSTEM_ACTION_PROMPT
validate_system_action = system_action.validate_system_action


def _item(format_id):
    line = uuid.uuid4().hex[:12]
    if format_id == "question":
        line += "?"
    elif format_id == "fake_log":
        line += ": log"
    return {"format": format_id, "text": line, "emotion": "thinking"}


def _battery_warning_texts(language):
    if language.lower().startswith("en"):
        return {
            15: "Save your work, the system may shut down soon",
            8: "Back up your files, the session may be lost",
            3: "Preserve open documents, power may turn off now",
        }
    return {
        15: "الطاقة تنفد، احفظ عملك فقد تنقطع الجلسة",
        8: "قد ينطفئ النظام قريبًا، أنقذ الملفات المفتوحة",
        3: "الإغلاق يقترب، خذ نسخة من عملك الآن",
    }


def _valid_payload(language="Arabic"):
    data = {}
    warning_texts = _battery_warning_texts(language)
    for key in SINGLE_KEYS:
        data[key] = {"text": uuid.uuid4().hex[:12], "emotion": "thinking"}
    for level in BATTERY_LEVELS:
        data[f"battery_{level}"] = {
            "text": warning_texts.get(level, uuid.uuid4().hex[:12]),
            "emotion": "thinking",
        }
    for key in ARRAY_KEYS:
        formats = (
            SUSTAINED_FORMATS if key.endswith("_sustained") else INITIAL_FORMATS
        )
        data[key] = [_item(format_id) for format_id in formats]
    return data


class SystemActionPromptTest(unittest.TestCase):
    def test_format_sets_have_array_count(self):
        self.assertEqual(len(INITIAL_FORMATS), ARRAY_COUNT)
        self.assertEqual(len(SUSTAINED_FORMATS), ARRAY_COUNT)

    def test_prompt_has_no_old_anchors(self):
        lowered = SYSTEM_ACTION_PROMPT.lower()
        for anchor in ("philosoph", "themes to play", "banned", "current time"):
            self.assertNotIn(anchor, lowered)
        self.assertIn("{USER_PERSONA}", SYSTEM_ACTION_PROMPT)
        self.assertIn("exactly 10 objects", SYSTEM_ACTION_PROMPT)
        for format_id in INITIAL_FORMATS + SUSTAINED_FORMATS:
            self.assertIn(format_id, SYSTEM_ACTION_PROMPT)

    def test_prompt_has_category_content_rules(self):
        prompt = SYSTEM_ACTION_PROMPT
        self.assertIn("### CATEGORY CONTENT RULES", prompt)
        self.assertIn("RAM at 100% can freeze the system", prompt)
        self.assertIn("sustained high heat can shorten hardware life", prompt)
        self.assertIn("understatement", prompt)
        self.assertIn("UI appends the percentage/temperature", prompt)
        self.assertIn("The Active Persona defines voice", prompt)
        self.assertIn(
            "Sustained arrays must not reuse or paraphrase lines", prompt
        )
        self.assertIn("shared one_liner and diagnosis formats", prompt)

    def test_prompt_removes_old_safety_rule(self):
        self.assertNotIn("Never imply hardware damage", SYSTEM_ACTION_PROMPT)
        self.assertNotIn("Never imply damage, fire, death", SYSTEM_ACTION_PROMPT)

    def test_prompt_has_temp_variety_rules(self):
        prompt = SYSTEM_ACTION_PROMPT
        self.assertIn("different heat signal", prompt)
        self.assertIn("Do not assert a specific cause", prompt)
        self.assertIn("long-term hardware strain", prompt)

    def test_prompt_has_battery_save_warning_rule(self):
        prompt = SYSTEM_ACTION_PROMPT
        self.assertIn("shutdown/session-loss", prompt)
        self.assertIn("MUST include BOTH a save action", prompt)
        self.assertIn("All other battery keys", prompt)
        for level in BATTERY_SAVE_WARNING_LEVELS:
            self.assertIn(f"battery_{level}", prompt)

    def test_validator_accepts_expected_shape(self):
        self.assertEqual(validate_system_action(_valid_payload()), [])

    def test_validator_rejects_wrong_array_count(self):
        data = _valid_payload()
        data["cpu_alerts"] = data["cpu_alerts"][:-1]
        errors = validate_system_action(data)
        self.assertTrue(any("expected 10 items" in error for error in errors))

    def test_validator_rejects_duplicate_lines(self):
        data = _valid_payload()
        data["ram_alerts"][1] = dict(data["ram_alerts"][0])
        errors = validate_system_action(data)
        self.assertTrue(any("duplicate" in error for error in errors))

    def test_validator_rejects_duplicate_formats(self):
        data = _valid_payload()
        data["cpu_alerts"][1]["format"] = data["cpu_alerts"][0]["format"]
        errors = validate_system_action(data)
        self.assertTrue(
            any("expected formats exactly once" in error for error in errors)
        )

    def test_validator_rejects_initial_array_using_sustained_format(self):
        data = _valid_payload()
        data["cpu_alerts"][0] = _item(SUSTAINED_FORMATS[0])
        errors = validate_system_action(data)
        self.assertTrue(
            any(
                "cpu_alerts: must use its expected formats" in error
                for error in errors
            )
        )

    def test_validator_rejects_sustained_array_using_initial_format(self):
        data = _valid_payload()
        data["cpu_alerts_sustained"][0] = _item(INITIAL_FORMATS[0])
        errors = validate_system_action(data)
        self.assertTrue(
            any(
                "cpu_alerts_sustained: must use its expected formats" in error
                for error in errors
            )
        )

    def test_validator_rejects_initial_sustained_reuse(self):
        data = _valid_payload()
        data["cpu_alerts_sustained"][0]["text"] = data["cpu_alerts"][0]["text"]
        errors = validate_system_action(data)
        self.assertTrue(any("reuse the same line" in error for error in errors))

    def test_validator_accepts_near_similar_sustained_line(self):
        data = _valid_payload()
        data["ram_alerts"][8]["text"] = "الذاكرة ممتلئة والتباطؤ قائم"
        data["ram_alerts_sustained"][8]["text"] = (
            "الذاكرة ممتلئة والتباطؤ ما زال قائماً"
        )
        errors = validate_system_action(data)
        self.assertFalse(
            any("reuse the same line" in error for error in errors), errors
        )

    def test_validator_rejects_question_without_mark(self):
        data = _valid_payload()
        data["cpu_alerts"][1]["text"] = "جملة بلا علامة سؤال"
        errors = validate_system_action(data)
        self.assertTrue(any("question format needs" in error for error in errors))

    def test_validator_rejects_fake_log_without_colon(self):
        data = _valid_payload()
        data["cpu_alerts"][2]["text"] = "سطر بلا نقطتين"
        errors = validate_system_action(data)
        self.assertTrue(
            any("fake_log format needs" in error for error in errors)
        )

    def test_validator_rejects_fake_log_marker_without_colon(self):
        data = _valid_payload()
        data["cpu_alerts"][2]["text"] = "سجل بلا نقطتين"
        errors = validate_system_action(data)
        self.assertTrue(
            any("fake_log format needs" in error for error in errors)
        )

    def test_validator_accepts_english_payload(self):
        self.assertEqual(
            validate_system_action(_valid_payload("English"), "English"), []
        )

    def test_validator_rejects_english_warning_without_save(self):
        data = _valid_payload("English")
        data["battery_15"]["text"] = "The system may shut down soon"
        errors = validate_system_action(data, "English")
        self.assertTrue(
            any("battery_15: missing save-work marker" in e for e in errors)
        )

    def test_validator_skips_battery_markers_for_other_languages(self):
        data = _valid_payload("English")
        data["battery_15"]["text"] = (
            "Guarda tu trabajo, el sistema puede apagarse"
        )
        data["battery_8"]["text"] = (
            "Respalda tus archivos, la sesión puede perderse"
        )
        data["battery_3"]["text"] = (
            "Protege tus documentos, la energía puede cortarse"
        )
        self.assertEqual(validate_system_action(data, "Spanish"), [])

    def test_validator_rejects_repeated_temp_phrase(self):
        data = _valid_payload()
        phrase = "الحرارة عالية والمراوح تعمل"
        for index in (0, 4, 5, 7):
            data["temp_alerts"][index]["text"] = phrase
        errors = validate_system_action(data)
        self.assertTrue(any("repeats in" in error for error in errors))

    def test_validator_rejects_battery_warning_without_save(self):
        data = _valid_payload()
        data["battery_15"]["text"] = "قد ينطفئ النظام وتنقطع الجلسة"
        errors = validate_system_action(data)
        self.assertTrue(
            any("battery_15: missing save-work marker" in error for error in errors)
        )

    def test_validator_rejects_battery_warning_without_loss(self):
        data = _valid_payload()
        data["battery_8"]["text"] = "احفظ الملفات المفتوحة الآن"
        errors = validate_system_action(data)
        self.assertTrue(
            any(
                "battery_8: missing shutdown/session-loss marker" in error
                for error in errors
            )
        )

    def test_batch_prompts_cover_all_keys_exactly_once(self):
        groups = system_action.BATCH_GROUPS
        flat = [key for group in groups for key in group]
        self.assertEqual(len(flat), len(set(flat)))
        self.assertEqual(sorted(flat), sorted(system_action.ALL_KEYS))

        for keys, prompt in system_action.build_batch_prompts():
            self.assertIn("{USER_PERSONA}", prompt)
            self.assertIn("### OUTPUT", prompt)
            for key in keys:
                self.assertIn(key, prompt)

    def test_validator_word_cap_is_30_anti_ramble_only(self):
        data = _valid_payload()
        ok_text = " ".join(f"w{i}" for i in range(system_action.MAX_WORDS))
        data["shutdown"]["text"] = ok_text
        errors = validate_system_action(data)
        self.assertFalse(any("shutdown: text exceeds" in e for e in errors))

        data["shutdown"]["text"] = ok_text + " overflow"
        errors = validate_system_action(data)
        self.assertTrue(
            any(
                f"shutdown: text exceeds {system_action.MAX_WORDS} words" in e
                for e in errors
            )
        )

    def test_validator_rejects_similar_battery_warnings(self):
        data = _valid_payload()
        data["battery_8"]["text"] = data["battery_15"]["text"]
        errors = validate_system_action(data)
        self.assertTrue(
            any("warnings are too similar" in error for error in errors)
        )


if __name__ == "__main__":
    unittest.main()
