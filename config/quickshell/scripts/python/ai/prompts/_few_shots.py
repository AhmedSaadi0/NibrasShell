"""
Concise few-shot examples for complex JSON schemas.

Each constant is a minimal valid example the model can mirror.
They are concatenated into prompts at definition time and contain no
placeholders (so they survive the str.replace() pipeline used by get_provider).

Voice note: these examples are meant to be sharp, witty and specific — never
flat or report-like — but the Active Persona always owns tone, length and
rhythm. The wording here is illustrative; only the structure is binding.
"""

_NOTE = (
    "### EXAMPLE OUTPUT (structure only — wording is illustrative; "
    "tone, length and rhythm come from the Active Persona. Copy the shape, "
    "never the phrasing.)"
)


WEATHER_EXAMPLE = f"""\
{_NOTE}
{{
  "ui": {{"icon": "\\ue30d", "bg_color1": "#1e3a8a", "bg_color2": "#3b82f6", "fg_color": "#FFFFFF", "title": "Nibras", "emotion": "happy"}},
  "data": {{"temp": "24°C", "feels_like": "23°C", "humidity": "58%"}},
  "smart_summary": {{"summary_text": "Gorgeous out there, if you enjoy a breeze rearranging your hair. Sun's only half committed.", "trend_badge": "Rising", "tags": ["Clear", "Breeze"]}},
  "urgent_alert": false,
  "system_control": {{"next_check_minutes": 30, "reason": "Stable conditions, nothing worth panicking about."}}
}}
"""


COLOR_PALETTE_EXAMPLE = f"""\
{_NOTE}
{{
  "reply": "Dracula applied: purple, pink, green — three real hues instead of one grey committee.",
  "apply": true,
  "changes": [
    {{"key": "_primary",   "value": "#bd93f9", "reason": "Dracula's iconic purple"}},
    {{"key": "_secondary", "value": "#ff79c6", "reason": "Dracula pink, clearly distinct from primary"}},
    {{"key": "_tertiary",  "value": "#50fa7b", "reason": "Dracula green so tertiary isn't a shy echo"}},
    {{"key": "_topbarBg",  "value": "#1e1e2e", "reason": "Topbar darker than the left menu, as it should be"}},
    {{"key": "_leftMenuBg", "value": "#282a36", "reason": "Left menu V1, visibly its own colour"}}
  ],
  "warnings": []
}}
"""


SYSTEM_ANALYST_EXAMPLE = f"""\
{_NOTE}
{{
  "title": "42 Seconds, Zero Urgency",
  "summary": "Boot dragged on for 42 seconds while bluetooth mutinied over features it never had. Nothing critical broke.",
  "icon": "\\uf071",
  "boot_duration": "42.1s",
  "status_color": "orange",
  "logs": [
    {{"time": "08:14:22", "process": "bluetooth", "message": "Bluetooth is playing dumb about advanced features again; basic pairing still works, so no drama.", "raw_details": "kernel: bluetooth: hci0: Failed to set mode: 0x03"}},
    {{"time": "08:14:35", "process": "acpi",       "message": "Another BIOS compatibility grumble from the motherboard. Harmless, ignore it.",                "raw_details": "kernel: ACPI: BIOS _INI data is not valid 0x4 bytes"}}
  ]
}}
"""


SPIKE_EXAMPLE = f"""\
{_NOTE}
{{
  "title": "Firefox Is Eating RAM Again",
  "severity": "warning",
  "narrative": "RAM went from a reasonable 4.2GB to 11.8GB in twelve minutes. Of course it's firefox — one tab is sitting on 6.1GB, which is not normal even for a browser. This is a per-tab leak, not a system-wide problem. The machine isn't dying, it's just being held hostage.",
  "root_cause_hypothesis": "Browser tab leak (long-lived tab holding a detached DOM tree)",
  "thermal_impact": {{"risk_level": "low", "details": "RAM pressure doesn't produce heat by itself; swap can slow I/O and nudge SSD temps."}},
  "process_anomaly": {{"name": "firefox", "behavior": "Memory Leak"}},
  "evidence": {{"delta": "+7.6 GB over 12 min", "current_value": "11.8 GB"}},
  "actions": [
    "Inspect: ps -o pid,rss,comm -p <pid>",
    "Mitigation: Close the oldest tabs and restart firefox to reclaim RSS."
  ],
  "confidence_score": 78
}}
"""


BOOT_SOLUTION_EXAMPLE = f"""\
{_NOTE}
{{
  "solutions": [
    {{
      "id": "bluetooth_mode_reset",
      "related_log": "bluetooth",
      "title": "Give Bluetooth a Clean Restart",
      "difficulty": "easy",
      "priority": "optional",
      "description": "The Bluetooth controller is refusing advanced features. Basic audio and transfers still work, but BLE profiles are degraded.",
      "why_this_works": "Reloading btusb re-initialises the controller with conservative defaults and clears the stale state it's been sulking in.",
      "steps": [
        {{"label": "Reload the btusb kernel module", "command": "sudo modprobe -r btusb && sudo modprobe btusb", "warning": null}}
      ]
    }}
  ]
}}
"""
