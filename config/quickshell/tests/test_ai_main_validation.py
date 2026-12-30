import contextlib
import importlib
import io
import json
import sys
import unittest
from pathlib import Path
from unittest import mock

AI_DIR = Path(__file__).resolve().parents[1] / "scripts" / "python" / "ai"
if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

ai_main = importlib.import_module("main")


class _FakeProvider:
    def __init__(self, reply):
        self.reply = reply

    def generate(self, message, history):
        return self.reply, []


class MainValidationTest(unittest.TestCase):
    def test_validator_errors_are_warnings_not_failures(self):
        payload = {
            "battery_3": {
                "text": "الطاقة تنفد الآن، أغلق ما تريد",
                "emotion": "sad",
            }
        }
        provider = _FakeProvider(json.dumps(payload, ensure_ascii=False))
        argv = [
            "main.py",
            "--message",
            "test",
            "--preset",
            "system_action",
            "--json_mode",
            "--preferred_language",
            "Arabic",
        ]
        stdout = io.StringIO()
        stderr = io.StringIO()
        with (
            mock.patch.object(sys, "argv", argv),
            mock.patch.object(ai_main, "get_provider", return_value=provider),
            contextlib.redirect_stdout(stdout),
            contextlib.redirect_stderr(stderr),
        ):
            ai_main.main()

        envelope = json.loads(stdout.getvalue())
        self.assertTrue(envelope["success"], envelope)
        self.assertEqual(envelope["response"], payload)
        self.assertIn("[Validator] Quality warnings:", stderr.getvalue())
        self.assertIn("battery_3: missing save-work marker", stderr.getvalue())

    def test_invalid_json_response_is_failure(self):
        provider = _FakeProvider("not a json answer")
        stderr = io.StringIO()
        with (
            mock.patch.object(ai_main, "get_provider", return_value=provider),
            contextlib.redirect_stderr(stderr),
        ):
            envelope = ai_main.execute_request(
                {
                    "message": "test",
                    "preset": "system_action",
                    "json_mode": True,
                    "preferred_language": "Arabic",
                }
            )

        self.assertFalse(envelope["success"], envelope)
        self.assertIn("JSON parsing failed", envelope["error"])


if __name__ == "__main__":
    unittest.main()
