import datetime
import os
import platform
import subprocess

import prompt

# -----------------------------------------------------------------------------
# 0. التكوينات والإعدادات المسبقة (Presets)
# -----------------------------------------------------------------------------
PRESETS = {
    "weather": {
        "system_instruction": prompt.WEATHER_MASTER_PROMPT,
        "json_mode": True,  # الطقس يحتاج دائماً JSON
        "temperature": 0.4,  # نحتاج دقة أكثر وإبداعاً أقل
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
        "temperature": 0.5,
    },
    "todo": {
        "system_instruction": prompt.TODO_MASTER_PROMPT,
        "json_mode": True,
        "temperature": 0.4,
    },
    "boot_analyze": {
        "system_instruction": prompt.SYSTEM_ANALYST_PROMPT,
        "json_mode": True,
        "temperature": 0.1,
    },
    "spike_analyze": {
        "system_instruction": prompt.SPIKE_ANALYST_PROMPT,
        "json_mode": True,
        "temperature": 0.2,
    },
    "system_action": {
        "system_instruction": prompt.SYSTEM_ACTION_PROMPT,
        "json_mode": True,
        "temperature": 0.7,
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
        "temperature": 0.2,
    },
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
    user_persona = args.user_persona or ""
    sys_details = get_system_details()

    if "{SYSTEM_LOGS}" in final_system_instruction:
        sys_logs = get_raw_boot_logs()
        final_system_instruction = final_system_instruction.replace(
            "{SYSTEM_LOGS}",
            sys_logs,
        )

    replacements = {
        "$aiPreferredLanguage": preferred_language,
        "{USER_PERSONA}": user_persona,
        **sys_details,
    }

    for key, value in replacements.items():
        if key in final_system_instruction:
            final_system_instruction = final_system_instruction.replace(key, str(value))

    common_args = {
        "api_key": args.api_key,
        "model": args.model,
        "system_instruction": final_system_instruction,
        "temperature": final_temperature,
        "json_mode": final_json_mode,
    }

    if args.provider == "local":
        from local_provider import LocalProvider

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

        return OpenRouterProvider(**common_args)

    # TODO: -> test logic
    base_url = args.base_url
    if args.provider == "deepseek" and not base_url:
        base_url = "https://api.deepseek.com"

    # TODO: -> test logic
    from openai_provider import OpenAIProvider

    return OpenAIProvider(base_url=base_url, **common_args)
