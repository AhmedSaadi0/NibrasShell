import datetime
import hashlib
import os
import platform
import subprocess
import sys

import prompt

# -----------------------------------------------------------------------------
# 0. التكوينات والإعدادات المسبقة (Presets)
# -----------------------------------------------------------------------------
PRESETS = {
    "weather": {
        "system_instruction": prompt.WEATHER_MASTER_PROMPT,
        "json_mode": True,  # الطقس يحتاج دائماً JSON
        "temperature": 0.8,
    },
    "coder": {
        "system_instruction": prompt.PROGRAMMER_PROMPT,
        "json_mode": False,
        "temperature": 0.2,
    },
    "chat": {
        "system_instruction": prompt.ASSISTANT_PROMPT,
        "json_mode": False,
        "temperature": 0.7,
    },
    "idle_capsule": {
        "system_instruction": prompt.IDLE_CAPSULE_PROMPT,
        "json_mode": True,
        "temperature": 0.8,
    },
    "music": {
        "system_instruction": prompt.MUSIC_MASTER_PROMPT,
        "json_mode": True,
        "temperature": 0.85,
    },
    "todo": {
        "system_instruction": prompt.TODO_MASTER_PROMPT,
        "json_mode": True,
        "temperature": 0.75,
    },
    "boot_analyze": {
        "system_instruction": prompt.SYSTEM_ANALYST_PROMPT,
        "json_mode": True,
        "temperature": 0.5,
    },
    "spike_analyze": {
        "system_instruction": prompt.SPIKE_ANALYST_PROMPT,
        "json_mode": True,
        "temperature": 0.3,
    },
    "system_action": {
        "system_instruction": prompt.SYSTEM_ACTION_PROMPT,
        "json_mode": True,
        "temperature": 0.8,
        "validator": prompt.validate_system_action,
    },
    "color_palette": {
        "system_instruction": prompt.COLOR_PALETTE_PROMPT,
        "json_mode": True,
        "temperature": 0.45,
    },
    "boot_solution": {
        "system_instruction": prompt.BOOT_SOLUTION_PROMPT,
        "json_mode": True,
        "temperature": 0.25,
    },
}


# مهلة الطلب الإجبارية في الباكند (10 دقائق).
REQUEST_TIMEOUT_S = 600


# NOTE: The AI fallback defaults below (provider="gemini", preferred_language="English",
# weather history=10, music history=3) mirror config/Defaults.js / config/ConfigStore.qml.
# Keep them in sync when changing the QML side.
# ربط كل preset بمصادر إعداداته في ملف الإعدادات (ConfigStore).
PRESET_RUNTIME = {
    "weather": {
        "key_field": "weatherAiApiKey",
        "model_field": "weatherAiModel",
        "persona_field": "weatherPersona",
        "history_turns_field": "weatherAiHistoryTurns",
        "history_key": "weather",
        "default_history_turns": 10,
    },
    "music": {
        "key_field": "musicAiApiKey",
        "model_field": "musicAiModel",
        "persona_field": "musicPersona",
        "history_turns_field": "musicAiHistoryTurns",
        "history_key": "music",
        "default_history_turns": 3,
    },
    "todo": {
        "key_field": "systemAiApiKey",
        "model_field": "systemAiModel",
        "persona_field": "todoPersona",
    },
    "boot_analyze": {
        "key_field": "systemAiApiKey",
        "model_field": "systemAiModel",
        "persona_field": "systemPersona",
    },
    "boot_solution": {
        "key_field": "systemAiApiKey",
        "model_field": "systemAiModel",
        "persona_field": "systemPersona",
    },
    "spike_analyze": {
        "key_field": "systemAiApiKey",
        "model_field": "systemAiModel",
        "persona_field": "systemPersona",
    },
    "color_palette": {
        "key_field": "systemAiApiKey",
        "model_field": "systemAiModel",
        "persona_field": "systemPersona",
    },
    "idle_capsule": {
        "key_field": "systemAiApiKey",
        "model_field": "systemAiModel",
        "persona_field": "systemPersona",
    },
    "system_action": {
        "key_field": "systemAiApiKey",
        "model_field": "systemAiModel",
        "persona_field": "systemReactionPersona",
    },
}


def resolve_preset_request(preset: str, app_config: dict) -> dict:
    """Resolve provider/key/model/persona/language/history for a preset."""
    if preset not in PRESETS:
        raise ValueError(f"Unknown preset: {preset}")

    app_config = app_config if isinstance(app_config, dict) else {}
    spec = PRESET_RUNTIME.get(preset, {})

    key_field = spec.get("key_field")
    api_key = app_config.get(key_field) if key_field else ""
    if not api_key:
        api_key = app_config.get("aiApiKey") or ""

    model_field = spec.get("model_field")
    model = (app_config.get(model_field) if model_field else "") or ""

    persona_field = spec.get("persona_field")
    persona = (app_config.get(persona_field) if persona_field else "") or ""

    history_turns = None
    if "history_turns_field" in spec:
        raw_turns = app_config.get(spec["history_turns_field"])
        if raw_turns is None:
            raw_turns = spec.get("default_history_turns", 10)
        try:
            history_turns = max(0, int(raw_turns))
        except (TypeError, ValueError):
            history_turns = spec.get("default_history_turns", 10)

    return {
        "preset": preset,
        "provider": app_config.get("aiProvider") or "gemini",
        "api_key": api_key,
        "model": model,
        "user_persona": persona,
        "preferred_language": app_config.get("aiPreferredLanguage")
        or "English",
        "base_url": app_config.get("aiBaseUrl") or None,
        "history_turns": history_turns,
        "history_key": spec.get("history_key"),
        "json_mode": bool(PRESETS[preset].get("json_mode")),
    }


def get_raw_boot_logs():
    """تجميع بيانات الإقلاع واللوجات في نص واحد"""
    buffer = []

    # 1. Boot Time
    try:
        time_out = subprocess.check_output(
            ["systemd-analyze", "time"], text=True
        ).strip()
        buffer.append(f"--- BOOT DURATION ---\n{time_out}")
    except Exception as e:
        buffer.append(f"--- BOOT TIME ERROR: {e} ---")

    # 2. Critical Logs (Journalctl)
    try:
        # نجلب آخر 30 خطأ (Priority 3) من الإقلاع الحالي
        logs_out = subprocess.check_output(
            [
                "journalctl",
                "-b",
                "0",
                "-p",
                "3",
                "-n",
                "30",
                "--output",
                "short-iso",
                "--no-pager",
            ],
            text=True,
        ).strip()
        if not logs_out:
            logs_out = "No critical errors found."
        buffer.append(f"--- CRITICAL LOGS ---\n{logs_out}")
    except Exception as e:
        buffer.append(f"--- LOGS ERROR: {e} ---")

    return "\n\n".join(buffer)


def get_system_details():
    now = datetime.datetime.now()

    # Clean OS info string
    try:
        os_release = platform.freedesktop_os_release()
        os_string = f"{os_release.get('NAME', platform.system())} {os_release.get('VERSION_ID', platform.release())}"
    except Exception:
        os_string = f"{platform.system()} {platform.release()}"

    # Detect desktop environment
    xdg_desktop = os.environ.get("XDG_CURRENT_DESKTOP", "")
    session_type = os.environ.get("XDG_SESSION_TYPE", "")

    # Kernel version
    try:
        kernel_version = subprocess.check_output(["uname", "-r"], text=True).strip()
    except Exception:
        kernel_version = platform.release()

    # GPU info
    try:
        gpu_output = subprocess.check_output(["lspci"], text=True).strip()
        gpu_line = [l for l in gpu_output.split("\n") if "VGA" in l or "3D" in l]
        gpu_info = gpu_line[0].split(": ", 1)[1] if gpu_line else "Unknown"
    except Exception:
        gpu_info = "Unknown"

    return {
        "{CURRENT_DATE}": now.strftime("%Y-%m-%d"),
        "{CURRENT_TIME}": now.strftime("%H:%M"),
        "{DAY_NAME}": now.strftime("%A"),
        "{OS_INFO}": os_string,
        "{DESKTOP_ENVIRONMENT}": xdg_desktop,
        "{SESSION_TYPE}": session_type,
        "{KERNEL_VERSION}": kernel_version,
        "{GPU_INFO}": gpu_info,
        "{YEAR}": str(now.year),
    }


# -----------------------------------------------------------------------------
# 4. Factory & Main Logic
# -----------------------------------------------------------------------------
def get_provider(
    args,
    final_system_instruction,
    final_temperature,
    final_json_mode,
):
    preferred_language = args.preferred_language or "English"
    raw_persona = args.user_persona or ""
    user_persona = raw_persona.strip()
    sys_details = get_system_details()

    if "{SYSTEM_LOGS}" in final_system_instruction:
        sys_logs = get_raw_boot_logs()
        final_system_instruction = final_system_instruction.replace(
            "{SYSTEM_LOGS}",
            sys_logs,
        )

    had_placeholder = "{USER_PERSONA}" in final_system_instruction
    persona_block = user_persona
    if had_placeholder and not user_persona:
        persona_block = (
            "No Active Persona configured — use a neutral, factual assistant voice."
        )
        print(
            "[AiDiag] WARNING: Active Persona is empty; using neutral fallback voice.",
            file=sys.stderr,
            flush=True,
        )

    replacements = {
        "$aiPreferredLanguage": preferred_language,
        "{USER_PERSONA}": persona_block,
        **sys_details,
    }

    for key, value in replacements.items():
        if key in final_system_instruction:
            final_system_instruction = final_system_instruction.replace(key, str(value))

    persona_applied = (
        had_placeholder
        and bool(raw_persona.strip())
        and "{USER_PERSONA}" not in final_system_instruction
    )
    persona_sha8 = (
        hashlib.sha256(raw_persona.strip().encode("utf-8")).hexdigest()[:8]
        if raw_persona.strip()
        else "-"
    )
    print(
        "[AiDiag] provider={} temp={} json_mode={} persona_len={} "
        "persona_sha8={} had_placeholder={} persona_applied={}".format(
            getattr(args, "provider", None) or "-",
            final_temperature,
            final_json_mode,
            len(raw_persona.strip()),
            persona_sha8,
            had_placeholder,
            persona_applied,
        ),
        file=sys.stderr,
        flush=True,
    )

    timeout_s = getattr(args, "timeout", None)
    if timeout_s is None:
        timeout_s = REQUEST_TIMEOUT_S

    common_args = {
        "api_key": args.api_key,
        "model": args.model,
        "system_instruction": final_system_instruction,
        "temperature": final_temperature,
        "json_mode": final_json_mode,
        "timeout": timeout_s,
    }

    if args.provider == "local":
        from local_provider import LocalProvider

        common_args["base_url"] = args.base_url
        return LocalProvider(**common_args)

    if args.provider == "ollama":
        from ollama_provider import OllamaProvider

        common_args["base_url"] = args.base_url
        return OllamaProvider(**common_args)

    if args.provider == "gemini":  # or "gemini" in args.model.lower():
        from gemini_provider import GeminiProvider

        return GeminiProvider(**common_args)

    if args.provider == "openrouter":
        from openrouter_provider import OpenRouterProvider

        common_args["base_url"] = args.base_url
        return OpenRouterProvider(**common_args)

    # TODO: -> test logic
    base_url = args.base_url
    if args.provider == "deepseek" and not base_url:
        base_url = "https://api.deepseek.com"

    # TODO: -> test logic
    from openai_provider import OpenAIProvider

    return OpenAIProvider(base_url=base_url, **common_args)
