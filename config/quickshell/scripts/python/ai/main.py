import argparse
import json
import re
import sys
from types import SimpleNamespace
from typing import Any, Dict, List, Optional, Union

import prompt

from config import PRESETS, REQUEST_TIMEOUT_S, get_provider
from prompts import system_action as system_action_prompts

try:
    from json_repair import repair_json

    HAS_JSON_REPAIR = True
except ImportError:
    HAS_JSON_REPAIR = False


def extract_and_clean_json(
    raw_text: str,
) -> Optional[Union[Dict[str, Any], List[Any]]]:
    if not raw_text:
        return None

    # 1. تنظيف أولي للنص من علامات المارك داون
    clean_text = re.sub(r"```json\s*", "", raw_text, flags=re.IGNORECASE)
    clean_text = re.sub(r"```\s*", "", clean_text).strip()

    # 2. البحث عن أول قوس مفتوح سواء كان كائن { أو مصفوفة [
    match = re.search(r"[\{\[]", clean_text)
    if not match:
        # إذا لم نجد أي أقواس، نجرب استدعاء json_repair على النص بأكمله كمحاولة أخيرة
        if HAS_JSON_REPAIR:
            try:
                return json.loads(repair_json(raw_text))
            except Exception:
                pass
        return None

    start_idx = match.start()
    start_char = match.group()
    # تحديد قوس الإغلاق المقابل بناءً على نوع البداية
    end_char = "}" if start_char == "{" else "]"

    balance = 0
    end_idx = -1

    # نبدأ البحث من أول قوس مفتوح ونعد التوازن للعثور على القوس المغلق الصحيح
    for i, char in enumerate(clean_text[start_idx:], start=start_idx):
        if char == start_char:
            balance += 1
        elif char == end_char:
            balance -= 1
            if balance == 0:
                end_idx = i
                break

    if end_idx != -1:
        potential_json = clean_text[start_idx : end_idx + 1]

        # محاولة التحليل (Parsing)
        try:
            if HAS_JSON_REPAIR:
                return json.loads(repair_json(potential_json))
            else:
                return json.loads(potential_json)
        except Exception:
            pass

    # إذا فشل الاستخراج الدقيق بالأقواس، نجرب الاستخراج الخام كمحاولة أخيرة
    try:
        if HAS_JSON_REPAIR:
            return json.loads(repair_json(raw_text))
    except Exception:
        pass

    return None


def get_fallback_response(language: str = "en") -> Dict[str, Any]:
    """رد احتياطي في حال فشل كل شيء لضمان عدم انهيار التطبيق"""
    msg = "I am seemingly speechless."
    if language and "Arabic" in language.lower():
        msg = "يبدو أنني عاجز عن الكلام حالياً."

    return {"reply": msg, "apply": False, "changes": [], "warnings": []}


def _generate_system_action(
    provider_args: Any,
    temperature: float,
    message: str,
) -> str:
    """Generate the large system_action payload in bounded batches.

    A single completion of ~100 JSON items takes minutes on local models and is
    cut by provider gateways (HTTP 502). Each batch is requested separately and
    merged back into the exact same JSON object, so the contract is unchanged.
    """
    merged: Dict[str, Any] = {}
    for keys, batch_prompt in system_action_prompts.build_batch_prompts():
        llm = get_provider(provider_args, batch_prompt, temperature, True)
        batch_text, _ = llm.generate(message, [])
        batch_obj = extract_and_clean_json(batch_text)
        if not isinstance(batch_obj, dict):
            raise ValueError(
                "JSON parsing failed for system_action batch: " + ", ".join(keys)
            )
        for key in keys:
            if key in batch_obj:
                merged[key] = batch_obj[key]

    missing = [key for key in system_action_prompts.ALL_KEYS if key not in merged]
    if missing:
        print(
            "[AiDiag] WARNING: system_action batches missing keys: "
            + ", ".join(missing),
            file=sys.stderr,
            flush=True,
        )
    ordered = {
        key: merged[key] for key in system_action_prompts.ALL_KEYS if key in merged
    }
    return json.dumps(ordered, ensure_ascii=False)


def execute_request(req: Dict[str, Any]) -> Dict[str, Any]:
    """Execute one AI request dict and return the response envelope.

    Shared by the CLI (main) and the persistent service (service.py).
    Accepted keys mirror the CLI flags (snake_case).
    """
    output: Dict[str, Any] = {
        "success": False,
        "response": None,
        "updated_history": [],
        "error": "",
    }

    preferred_language = req.get("preferred_language") or "English"
    history: List[Dict[str, str]] = []

    try:
        validator = None

        # قراءة وتجهيز التاريخ الحالي
        try:
            raw_history = req.get("history", []) or []
            if isinstance(raw_history, str):
                history = json.loads(raw_history)
            elif isinstance(raw_history, list):
                history = raw_history
            else:
                history = []
        except Exception as e:
            print(
                f"[Warning] Failed to parse history JSON: {e}. Defaulting to empty list.",
                file=sys.stderr,
            )
            history = []

        # تجهيز الرسالة
        final_message = req.get("message")
        message_key = req.get("message_key")
        if not final_message and message_key:
            try:
                raw_vars = req.get("message_vars", {}) or {}
                if isinstance(raw_vars, str):
                    message_vars = json.loads(raw_vars) if raw_vars else {}
                elif isinstance(raw_vars, dict):
                    message_vars = raw_vars
                else:
                    message_vars = {}
            except Exception as e:
                print(
                    f"[Warning] Failed to parse message_vars JSON: {e}. Defaulting to empty dict.",
                    file=sys.stderr,
                )
                message_vars = {}
            final_message = prompt.build_message(message_key, **message_vars)

        if not final_message:
            raise ValueError("Missing --message or invalid --message_key")

        final_system = req.get("system_instruction")
        temperature = req.get("temperature")
        final_temp = temperature if temperature is not None else 0.7
        final_json_mode = bool(req.get("json_mode"))

        # تطبيق الإعدادات المسبقة (Presets) إذا تم توفيرها
        preset = req.get("preset")
        if preset:
            preset_config = PRESETS[preset]
            if not final_system:
                final_system = preset_config.get("system_instruction")
            if temperature is None:
                final_temp = preset_config.get("temperature", final_temp)
            if preset_config.get("json_mode"):
                final_json_mode = True
            validator = preset_config.get("validator")

        # الحصول على الـ Provider وتوليد الإجابة
        timeout_s = req.get("timeout_s")
        if timeout_s is None:
            timeout_s = REQUEST_TIMEOUT_S
        else:
            try:
                timeout_s = int(timeout_s)
            except (TypeError, ValueError):
                raise ValueError("timeout_s must be a positive integer")
            if timeout_s <= 0:
                raise ValueError("timeout_s must be a positive integer")

        provider_args = SimpleNamespace(
            api_key=req.get("api_key"),
            model=req.get("model"),
            provider=req.get("provider"),
            base_url=req.get("base_url"),
            preferred_language=preferred_language,
            user_persona=req.get("user_persona") or "",
            timeout=timeout_s,
        )
        if preset == "system_action" and not req.get("system_instruction"):
            raw_response_text = _generate_system_action(
                provider_args, final_temp, final_message
            )
        else:
            llm = get_provider(
                provider_args, final_system, final_temp, final_json_mode
            )
            raw_response_text, _ = llm.generate(final_message, history)

        # تحضير الرد النهائي
        final_response_data = raw_response_text

        if final_json_mode:
            cleaned_obj = extract_and_clean_json(raw_response_text)
            if cleaned_obj is not None:
                final_response_data = cleaned_obj
                if validator is not None:
                    errors = validator(final_response_data, preferred_language)
                    if errors:
                        print(
                            "[Validator] Quality warnings: "
                            + "; ".join(errors),
                            file=sys.stderr,
                        )
            else:
                print(
                    f"JSON Parsing failed for: {raw_response_text}",
                    file=sys.stderr,
                )
                raise ValueError(
                    "JSON parsing failed: "
                    + (raw_response_text or "")[:300]
                )

        # تحديث التاريخ قبل إرجاعه (إضافة دورة المحادثة الحالية)
        updated_history = list(history)
        updated_history.append({"role": "user", "content": final_message})
        updated_history.append(
            {"role": "assistant", "content": raw_response_text}
        )

        # ملء بيانات المخرجات بنجاح
        output["success"] = True
        output["response"] = final_response_data
        output["updated_history"] = updated_history

    except Exception as e:
        output["error"] = str(e)
        if req.get("json_mode"):
            output["response"] = get_fallback_response(preferred_language)
        # الحفاظ على التاريخ القديم في حال حدوث خطأ
        output["updated_history"] = history

    return output


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--message", default=None)
    parser.add_argument("--message_key", default=None)
    parser.add_argument("--message_vars", default="{}")
    parser.add_argument("--api_key")
    parser.add_argument("--model")
    parser.add_argument("--preset", choices=PRESETS.keys(), default=None)
    parser.add_argument("--base_url", default=None)
    parser.add_argument("--history", default="[]")
    parser.add_argument("--system_instruction", default=None)
    parser.add_argument("--temperature", type=float, default=None)
    parser.add_argument("--json_mode", action="store_true")
    parser.add_argument(
        "--provider",
        choices=[
            "local",
            "gemini",
            "openrouter",
            "openai",
            "deepseek",
            "ollama",
        ],
        default=None,
    )
    parser.add_argument("--preferred_language", default="English")
    parser.add_argument("--user_persona", default="")
    parser.add_argument(
        "--timeout_s", type=int, default=REQUEST_TIMEOUT_S
    )

    args = parser.parse_args()

    request = {
        "message": args.message,
        "message_key": args.message_key,
        "message_vars": args.message_vars,
        "api_key": args.api_key,
        "model": args.model,
        "preset": args.preset,
        "base_url": args.base_url,
        "history": args.history,
        "system_instruction": args.system_instruction,
        "temperature": args.temperature,
        "json_mode": args.json_mode,
        "provider": args.provider,
        "preferred_language": args.preferred_language,
        "user_persona": args.user_persona,
        "timeout_s": args.timeout_s,
    }
    output = execute_request(request)

    # ensure_ascii=False يضمن ظهور الحروف العربية بشكل صحيح في الطرفية والملفات
    print(json.dumps(output, ensure_ascii=False))


if __name__ == "__main__":
    main()
