import json
from pathlib import Path

import nibras_installer.modules.i18n as i18n


def test_i18n_load_and_msg(tmp_path, monkeypatch):
    data_dir = tmp_path / "data"
    data_dir.mkdir()
    locales = {
        "en": {"hello": "Hello"},
        "ar": {"hello": "مرحبا"},
    }
    (data_dir / "locales.json").write_text(
        json.dumps(locales, ensure_ascii=False), encoding="utf-8"
    )

    monkeypatch.setattr(i18n, "LOCALES_PATH", str(data_dir / "locales.json"))

    i18n.load_languages()
    i18n.set_lang("ar")
    assert i18n.msg("hello") == "مرحبا"
    i18n.set_lang("en")
    assert i18n.msg("hello") == "Hello"
    assert i18n.msg("missing_key") == "missing_key"


def test_locales_have_same_keys():
    locales_path = (
        Path(__file__).resolve().parents[1]
        / "nibras_installer"
        / "data"
        / "locales.json"
    )
    locales = json.loads(locales_path.read_text(encoding="utf-8"))
    assert sorted(locales) == ["ar", "cs", "en"]
    expected = set(locales["en"])
    for lang, messages in locales.items():
        assert set(messages) == expected, lang
