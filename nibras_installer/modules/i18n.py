# modules/i18n.py
import json
import os

LOCALES_PATH = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "data",
    "locales.json",
)

MESSAGES = {}
LANG = "en"


def load_languages():
    global MESSAGES
    try:
        with open(LOCALES_PATH, "r", encoding="utf-8") as f:
            MESSAGES = json.load(f)
    except FileNotFoundError:
        print(f"Error: Could not find translation file at {LOCALES_PATH}")
        exit(1)


def set_lang(language_code):
    global LANG
    if language_code in MESSAGES:
        LANG = language_code


def msg(key):
    # إرجاع النص أو المفتاح نفسه في حال عدم وجوده
    return MESSAGES.get(LANG, MESSAGES.get("en", {})).get(key, key)
