import json
import os
import sqlite3
import stat
import subprocess
import sys
from pathlib import Path

import pytest

PYTHON_DIR = Path(__file__).resolve().parents[1]
if str(PYTHON_DIR) not in sys.path:
    sys.path.insert(0, str(PYTHON_DIR))

import migrate_xdg  # noqa: E402
import xdg_paths  # noqa: E402

MIGRATE_SCRIPT = PYTHON_DIR / "migrate_xdg.py"
REQUIRED_CONTRACT_KEYS = {
    "status",
    "mode",
    "errors",
    "warnings",
    "migrated",
    "paths",
    "legacyPaths",
    "markerWritten",
    "markerPath",
}
REQUIRED_PATH_KEYS = {
    "configHome",
    "dataHome",
    "cacheHome",
    "configDir",
    "dataDir",
    "cacheDir",
    "configFile",
    "themeFile",
    "userThemesDir",
    "todoFile",
    "networkDbPath",
    "downloadedWallpapersDir",
    "videoWallpapersDir",
    "depthMasksDir",
    "systemActionsCacheFile",
    "pythonPath",
    "pythonPathSource",
}
ALLOWED_ACTIONS = {
    "copied",
    "rewritten",
    "skipped_existing",
    "skipped_same_path",
    "skipped_marker",
    "skipped_corrupt",
    "missing",
}


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _write(path: Path, data, mode=None):
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(data, str):
        data = data.encode("utf-8")
    path.write_bytes(data)
    if mode is not None:
        path.chmod(mode)


def _env(tmp_path: Path, xdg=True):
    home = tmp_path / "home"
    home.mkdir(exist_ok=True)
    env = os.environ.copy()
    env["HOME"] = str(home)
    for name in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"):
        env.pop(name, None)
    if xdg:
        env["XDG_CONFIG_HOME"] = str(tmp_path / "xdg" / "config")
        env["XDG_DATA_HOME"] = str(tmp_path / "xdg" / "data")
        env["XDG_CACHE_HOME"] = str(tmp_path / "xdg" / "cache")
    return env, home


def _run_cli(env, *args):
    result = subprocess.run(
        [sys.executable, str(MIGRATE_SCRIPT), *args],
        env=env,
        cwd="/tmp",
        capture_output=True,
        text=True,
        timeout=60,
    )
    assert result.returncode == 0, result.stderr
    return result


def _parse_contract(result):
    lines = result.stdout.splitlines()
    assert len(lines) == 1, result.stdout
    contract = json.loads(lines[0])
    return contract


def _legacy_paths(home: Path):
    cache = home / ".cache" / "nibrasshell"
    return {
        "cache": cache,
        "config": home / ".nibrasshell.json",
        "theme": cache / "theme.json",
        "themes": cache / "themes",
        "todo": cache / "todo.json",
        "db": cache / "network_usage" / "live_usage.sqlite",
        "wallpapers": cache / "wallpapers",
        "video": cache / "video_wallpapers",
        "actions": cache / "system_actions.json",
    }


def _xdg_paths(tmp_path: Path):
    cfg = tmp_path / "xdg" / "config" / "nibrasshell"
    data = tmp_path / "xdg" / "data" / "nibrasshell"
    cache = tmp_path / "xdg" / "cache" / "nibrasshell"
    return {
        "config_dir": cfg,
        "data_dir": data,
        "cache_dir": cache,
        "config": cfg / "config.json",
        "theme": cfg / "theme.json",
        "themes": cfg / "themes",
        "todo": data / "todo.json",
        "db": data / "network_usage" / "live_usage.sqlite",
        "wallpapers": data / "wallpapers",
        "video": data / "video_wallpapers",
        "depth": data / "depth_masks",
        "actions": cache / "system_actions.json",
    }


def _set_inprocess_env(monkeypatch, tmp_path: Path, xdg=True):
    env, home = _env(tmp_path, xdg=xdg)
    for key in ("HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"):
        if key in env:
            monkeypatch.setenv(key, env[key])
        else:
            monkeypatch.delenv(key, raising=False)
    return home


def _create_sqlite(path: Path):
    path.parent.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(str(path))
    con.execute(
        "CREATE TABLE app_samples (id INTEGER PRIMARY KEY, ts INTEGER, interface TEXT, app_name TEXT)"
    )
    con.execute("INSERT INTO app_samples (ts, interface, app_name) VALUES (1, 'eth0', 'curl')")
    con.commit()
    con.close()


# ---------------------------------------------------------------------------
# Contract & basic migration
# ---------------------------------------------------------------------------

def test_contract_shape_and_full_migration(tmp_path):
    env, home = _env(tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)

    _write(old["config"], json.dumps({
        "username": "ahmed",
        "profilePicture": str(old["wallpapers"] / "pic.png"),
        "weatherPersona": f"keep {old['wallpapers']} untouched",
        "aiApiKey": "secret",
    }), mode=0o644)
    _write(old["theme"], json.dumps({"activeThemeName": "DeerTheme"}))
    _write(old["themes"] / "DeerTheme.json", json.dumps({
        "themeName": "DeerTheme",
        "_wallpaper": str(old["wallpapers"] / "pic.png"),
        "_dynamicWallpapersPath": str(old["wallpapers"] / "dyn"),
        "_desktopClockDepthOverlayPath": str(old["cache"] / "AbCdEf1234.png"),
    }))
    _write(old["themes"] / "other.json", json.dumps({"themeName": "Other", "x": 1}))
    _write(old["todo"], json.dumps([{"title": "task"}]))
    _write(old["wallpapers"] / "pic.png", b"PNGDATA")
    _write(old["wallpapers"] / "nested" / "deep.jpg", b"JPG")
    _write(old["video"] / "clip.mp4", b"MP4")
    _write(old["cache"] / "AbCdEf1234.png", b"MASK1")
    _write(old["cache"] / "custom-depth.png", b"MASK2")
    _write(old["themes"] / "custom.json", json.dumps({
        "_desktopClockDepthOverlayPath": str(old["cache"] / "custom-depth.png")
    }))
    _write(old["actions"], json.dumps({"data": {}}))
    _write(old["cache"] / "venv" / "bin" / "python", b"#!/bin/sh\n", mode=0o755)
    _write(old["cache"] / "venv.zip", b"ZIP")
    _create_sqlite(old["db"])

    # Snapshot legacy tree (including venv and venv.zip) before migration.
    before = {}
    for p in old["cache"].rglob("*"):
        if p.is_file():
            before[str(p)] = p.read_bytes()

    result = _run_cli(env)
    contract = _parse_contract(result)

    assert REQUIRED_CONTRACT_KEYS.issubset(contract.keys())
    assert contract["status"] == "ok", contract
    assert contract["mode"] == "xdg"
    assert contract["errors"] == []
    assert contract["warnings"] == []
    assert contract["markerWritten"] is True
    assert Path(contract["markerPath"]) == new["config_dir"] / ".xdg_migrated_v1"
    assert Path(contract["markerPath"]).is_file()

    for section in ("paths", "legacyPaths"):
        assert REQUIRED_PATH_KEYS.issubset(contract[section].keys())
        for key, value in contract[section].items():
            assert isinstance(value, str)
        for key in REQUIRED_PATH_KEYS:
            assert not contract[section][key].endswith("/"), (section, key)
        assert not contract[section]["depthMasksDir"].endswith("/"), section

    for item in contract["migrated"]:
        assert {"item", "source", "destination", "action"}.issubset(item.keys())
        assert item["action"] in ALLOWED_ACTIONS

    # Copy-only: the entire legacy cache and config must still exist intact.
    for path_str, data in before.items():
        path = Path(path_str)
        assert path.exists(), path
        assert path.read_bytes() == data, path
    assert old["config"].exists()
    assert (old["cache"] / "venv.zip").exists()
    assert (old["cache"] / "venv" / "bin" / "python").exists()

    # Settings rewritten with allowlist and 0600 permissions.
    assert stat.S_IMODE(new["config"].stat().st_mode) == 0o600
    assert stat.S_IMODE(Path(str(new["config"]) + ".bak").stat().st_mode) == 0o600
    cfg = json.loads(new["config"].read_text(encoding="utf-8"))
    assert cfg["profilePicture"] == str(new["wallpapers"] / "pic.png")
    assert cfg["weatherPersona"] == f"keep {old['wallpapers']} untouched"
    assert cfg["username"] == "ahmed"
    assert json.loads(Path(str(new["config"]) + ".bak").read_text())["profilePicture"] == str(
        old["wallpapers"] / "pic.png"
    )

    # Themes rewritten (allowlist only); _dynamicWallpapersPath untouched.
    theme = json.loads((new["themes"] / "DeerTheme.json").read_text())
    assert theme["_wallpaper"] == str(new["wallpapers"] / "pic.png")
    assert theme["_desktopClockDepthOverlayPath"] == str(new["depth"] / "AbCdEf1234.png")
    assert theme["_dynamicWallpapersPath"] == str(old["wallpapers"] / "dyn")
    assert Path(str(new["themes"] / "DeerTheme.json") + ".bak").is_file()
    other = json.loads((new["themes"] / "other.json").read_text())
    assert other == {"themeName": "Other", "x": 1}
    assert not Path(str(new["themes"] / "other.json") + ".bak").exists()

    assert (new["todo"]).read_bytes() == old["todo"].read_bytes()
    assert (new["wallpapers"] / "pic.png").read_bytes() == b"PNGDATA"
    assert (new["wallpapers"] / "nested" / "deep.jpg").read_bytes() == b"JPG"
    assert (new["video"] / "clip.mp4").read_bytes() == b"MP4"
    assert (new["depth"] / "AbCdEf1234.png").read_bytes() == b"MASK1"
    assert (new["depth"] / "custom-depth.png").read_bytes() == b"MASK2"
    assert new["actions"].is_file()

    con = sqlite3.connect(str(new["db"]))
    assert con.execute("SELECT app_name FROM app_samples").fetchall() == [("curl",)]
    con.close()

    # Post-success directories exist.
    for directory in (
        new["themes"], new["wallpapers"], new["video"],
        new["db"].parent, new["depth"], new["cache_dir"],
    ):
        assert directory.is_dir(), directory


def test_idempotency_and_no_overwrite(tmp_path):
    env, home = _env(tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)
    _write(old["config"], json.dumps({"username": "one"}))
    _write(old["wallpapers"] / "a.png", b"ONE")

    first = _parse_contract(_run_cli(env))
    assert first["status"] == "ok"
    assert new["config"].read_text()

    # Running again hits the marker fast path and does nothing.
    second = _parse_contract(_run_cli(env))
    assert second["status"] == "ok"
    assert second["markerWritten"] is False
    assert {i["action"] for i in second["migrated"]} == {"skipped_marker"}
    assert len(second["migrated"]) == 9

    # Delete marker, mutate destination; rerun must skip existing destinations
    # and never overwrite them, with no rewrite .bak created.
    Path(first["markerPath"]).unlink()
    new["config"].write_text("KEEP", encoding="utf-8")
    (new["wallpapers"] / "a.png").write_bytes(b"KEEP")
    third = _parse_contract(_run_cli(env))
    assert third["status"] == "ok"
    assert third["markerWritten"] is True
    assert new["config"].read_text() == "KEEP"
    assert (new["wallpapers"] / "a.png").read_bytes() == b"KEEP"
    actions_by_item = {(i["item"], i["destination"]): i["action"] for i in third["migrated"]}
    assert actions_by_item[("settings", str(new["config"]))] == "skipped_existing"
    assert actions_by_item[("wallpapers", str(new["wallpapers"] / "a.png"))] == "skipped_existing"
    assert not Path(str(new["config"]) + ".bak").exists()


def test_fast_path_does_not_recreate_deleted_destination(tmp_path):
    env, home = _env(tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)
    _write(old["todo"], "[]")
    contract = _parse_contract(_run_cli(env))
    assert contract["status"] == "ok"
    assert new["todo"].exists()
    new["todo"].unlink()

    again = _parse_contract(_run_cli(env))
    assert {i["action"] for i in again["migrated"]} == {"skipped_marker"}
    assert not new["todo"].exists()


def test_fresh_install_missing_items_and_no_warnings(tmp_path):
    env, _home = _env(tmp_path)
    new = _xdg_paths(tmp_path)
    contract = _parse_contract(_run_cli(env))
    assert contract["status"] == "ok", contract
    assert contract["mode"] == "xdg"
    assert contract["warnings"] == []
    assert contract["errors"] == []
    assert contract["markerWritten"] is True
    assert len(contract["migrated"]) == 9
    assert {i["action"] for i in contract["migrated"]} == {"missing"}
    assert not new["config"].exists()
    for directory in (
        new["themes"], new["wallpapers"], new["video"],
        new["db"].parent, new["depth"], new["cache_dir"],
    ):
        assert directory.is_dir(), directory


def test_same_path_uses_skipped_same_path(tmp_path):
    # No XDG_CACHE_HOME: xdg cache dir equals legacy cache dir by default.
    env, home = _env(tmp_path, xdg=False)
    env["XDG_CONFIG_HOME"] = str(tmp_path / "xdg" / "config")
    env["XDG_DATA_HOME"] = str(tmp_path / "xdg" / "data")
    old = _legacy_paths(home)
    _write(old["actions"], json.dumps({"data": {}}))
    before = old["actions"].read_bytes()
    contract = _parse_contract(_run_cli(env))
    assert contract["status"] == "ok"
    action = next(i for i in contract["migrated"] if i["item"] == "system_actions_cache")
    assert action["action"] == "skipped_same_path"
    assert action["source"] == action["destination"]
    assert old["actions"].read_bytes() == before


def test_concurrent_migrations_are_consistent(tmp_path):
    env, home = _env(tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)
    _write(old["config"], json.dumps({"username": "conc"}))
    _write(old["wallpapers"] / "w.png", b"W")
    _write(old["todo"], "[]")

    procs = [
        subprocess.Popen(
            [sys.executable, str(MIGRATE_SCRIPT)],
            env=env,
            cwd="/tmp",
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        for _ in range(2)
    ]
    outputs = [p.communicate(timeout=60) for p in procs]
    for p, (out, err) in zip(procs, outputs):
        assert p.returncode == 0, err
        lines = out.splitlines()
        assert len(lines) == 1
        contract = json.loads(lines[0])
        assert contract["status"] in ("ok", "warnings")
        assert contract["mode"] == "xdg"

    assert json.loads(new["config"].read_text())["username"] == "conc"
    assert (new["wallpapers"] / "w.png").read_bytes() == b"W"
    assert (new["todo"]).read_text() == "[]"
    assert (new["config_dir"] / ".xdg_migrated_v1").is_file()


# ---------------------------------------------------------------------------
# SQLite
# ---------------------------------------------------------------------------

def test_sqlite_backup_with_open_writer_wal(tmp_path):
    env, home = _env(tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)
    old["db"].parent.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(str(old["db"]))
    con.execute("PRAGMA journal_mode=WAL")
    con.execute("CREATE TABLE app_samples (id INTEGER PRIMARY KEY, ts INTEGER, app_name TEXT)")
    con.execute("INSERT INTO app_samples (ts, app_name) VALUES (10, 'firefox')")
    con.commit()
    try:
        assert Path(str(old["db"]) + "-wal").exists()
        contract = _parse_contract(_run_cli(env))
        assert contract["mode"] == "xdg"
        assert contract["status"] in ("ok", "warnings")
        assert any("open" in w.lower() for w in contract["warnings"])
        assert contract["markerWritten"] is True

        check = sqlite3.connect(str(new["db"]))
        assert check.execute("PRAGMA quick_check").fetchone()[0] == "ok"
        assert check.execute("SELECT app_name FROM app_samples").fetchall() == [("firefox",)]
        check.close()
        # No temp files left behind.
        leftovers = [p for p in new["db"].parent.iterdir() if p.name.startswith(".migrate-")]
        assert leftovers == []
    finally:
        con.close()


def test_sqlite_fallback_copies_main_and_sidecars(tmp_path, monkeypatch):
    _set_inprocess_env(monkeypatch, tmp_path)
    old = _legacy_paths(tmp_path / "home")
    new = _xdg_paths(tmp_path)
    _write(old["db"], b"SQLITE-MAIN")
    _write(Path(str(old["db"]) + "-journal"), b"JOURNAL")
    _write(Path(str(old["db"]) + "-wal"), b"WAL")

    def boom(source, destination):
        raise RuntimeError("simulated backup failure")

    monkeypatch.setattr(migrate_xdg, "_sqlite_backup_atomic", boom)
    contract = migrate_xdg.run_migration()

    assert contract["status"] == "warnings"
    assert contract["mode"] == "xdg"
    assert any("sqlite_fallback_copy" in w for w in contract["warnings"])
    assert new["db"].read_bytes() == b"SQLITE-MAIN"
    assert Path(str(new["db"]) + "-journal").read_bytes() == b"JOURNAL"
    assert Path(str(new["db"]) + "-wal").read_bytes() == b"WAL"
    assert contract["markerWritten"] is True


def test_sqlite_fallback_sidecar_failure_reports_error_without_copied_entry(
    tmp_path, monkeypatch
):
    _set_inprocess_env(monkeypatch, tmp_path)
    old = _legacy_paths(tmp_path / "home")
    new = _xdg_paths(tmp_path)
    _write(old["db"], b"SQLITE-MAIN")
    _write(Path(str(old["db"]) + "-wal"), b"WAL")

    def boom(source, destination):
        raise RuntimeError("simulated backup failure")

    real_atomic_copy = xdg_paths.atomic_copy

    def fail_sidecar(src, dest, *args, **kwargs):
        if str(src).endswith("-wal"):
            raise OSError("simulated sidecar write failure")
        return real_atomic_copy(src, dest, *args, **kwargs)

    monkeypatch.setattr(migrate_xdg, "_sqlite_backup_atomic", boom)
    monkeypatch.setattr(xdg_paths, "atomic_copy", fail_sidecar)
    contract = migrate_xdg.run_migration()

    assert contract["status"] == "errors"
    assert contract["mode"] == "legacy"
    assert contract["markerWritten"] is False
    assert not Path(contract["markerPath"]).exists()
    assert all("sidecar" in err or "-wal" in err for err in contract["errors"])
    assert [i for i in contract["migrated"] if i["item"] == "network_db"] == []
    assert new["db"].read_bytes() == b"SQLITE-MAIN"
    assert not Path(str(new["db"]) + "-wal").exists()


# ---------------------------------------------------------------------------
# JSON rewriting & corrupt JSON
# ---------------------------------------------------------------------------

def test_json_rewrite_formats_and_allowlist(tmp_path):
    env, home = _env(tmp_path, xdg=False)
    # Put XDG inside HOME so ~/ values remain ~/ after rewriting.
    cfg_home = home / ".config"
    data_home = home / ".local" / "share"
    env["XDG_CONFIG_HOME"] = str(cfg_home)
    env["XDG_DATA_HOME"] = str(data_home)
    env["XDG_CACHE_HOME"] = str(home / ".cache")
    old = _legacy_paths(home)

    # Config: profile as file:// URL with space.
    _write(old["config"], json.dumps({
        "profilePicture": "file://" + str(old["wallpapers"] / "my pic.png"),
        "freeText": "file://" + str(old["wallpapers"] / "my pic.png"),
        "aiApiKey": "sk-keep",
    }))
    # Theme 1: _wallpaper as ~/ path, dynamic path must stay untouched.
    _write(old["themes"] / "t1.json", json.dumps({
        "_wallpaper": "~/.cache/nibrasshell/wallpapers/w one.png",
        "_dynamicWallpapersPath": "~/.cache/nibrasshell/wallpapers/dyn",
    }))
    # Theme 2: absolute paths for wallpaper + depth overlay in legacy root.
    _write(old["themes"] / "t2.json", json.dumps({
        "_wallpaper": str(old["cache"] / "video_wallpapers" / "v.mp4"),
        "_desktopClockDepthOverlayPath": str(old["cache"] / "AbCdEf1234.png"),
    }))
    # Theme 3: no rewrite needed -> copy only, no .bak
    _write(old["themes"] / "t3.json", json.dumps({
        "_wallpaper": "/media/win/photo.png",
    }))

    contract = _parse_contract(_run_cli(env))
    assert contract["status"] == "ok", contract

    new_cfg = cfg_home / "nibrasshell" / "config.json"
    cfg = json.loads(new_cfg.read_text())
    assert cfg["profilePicture"] == (
        "file://" + str(data_home / "nibrasshell" / "wallpapers" / "my pic.png").replace(" ", "%20")
    )
    assert cfg["freeText"] == "file://" + str(old["wallpapers"] / "my pic.png")
    assert cfg["aiApiKey"] == "sk-keep"

    themes_dir = cfg_home / "nibrasshell" / "themes"
    t1 = json.loads((themes_dir / "t1.json").read_text())
    assert t1["_wallpaper"] == "~/.local/share/nibrasshell/wallpapers/w one.png"
    assert t1["_dynamicWallpapersPath"] == "~/.cache/nibrasshell/wallpapers/dyn"

    t2 = json.loads((themes_dir / "t2.json").read_text())
    assert t2["_wallpaper"] == str(data_home / "nibrasshell" / "video_wallpapers" / "v.mp4")
    assert t2["_desktopClockDepthOverlayPath"] == str(
        data_home / "nibrasshell" / "depth_masks" / "AbCdEf1234.png"
    )

    t3 = json.loads((themes_dir / "t3.json").read_text())
    assert t3 == {"_wallpaper": "/media/win/photo.png"}
    assert not Path(str(themes_dir / "t3.json") + ".bak").exists()
    assert Path(str(themes_dir / "t1.json") + ".bak").exists()
    assert Path(str(themes_dir / "t2.json") + ".bak").exists()
    assert Path(str(new_cfg) + ".bak").exists()


def test_tilde_value_outside_home_returns_absolute_path(tmp_path):
    env, home = _env(tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)
    _write(old["themes"] / "t.json", json.dumps({
        "_wallpaper": "~/.cache/nibrasshell/wallpapers/w.png",
        "_desktopClockDepthOverlayPath": "~/.cache/nibrasshell/AbCdEf1234.png",
    }))

    contract = _parse_contract(_run_cli(env))
    assert contract["status"] == "ok", contract

    rewritten = json.loads((new["themes"] / "t.json").read_text())
    expected_wall = str(tmp_path / "xdg" / "data" / "nibrasshell" / "wallpapers" / "w.png")
    expected_mask = str(tmp_path / "xdg" / "data" / "nibrasshell" / "depth_masks" / "AbCdEf1234.png")
    assert rewritten["_wallpaper"] == expected_wall
    assert rewritten["_desktopClockDepthOverlayPath"] == expected_mask
    assert not rewritten["_wallpaper"].startswith("~/")
    assert not rewritten["_desktopClockDepthOverlayPath"].startswith("~/")


def test_corrupt_json_skipped_without_destination_or_bak(tmp_path):
    env, home = _env(tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)
    _write(old["config"], "{not json")
    _write(old["theme"], "{broken")
    _write(old["themes"] / "bad.json", "{bad")
    _write(old["themes"] / "good.json", json.dumps({"_wallpaper": "/media/x.png"}))
    _write(old["todo"], "[]")

    contract = _parse_contract(_run_cli(env))
    assert contract["status"] == "warnings"
    assert contract["mode"] == "xdg"
    assert len(contract["warnings"]) == 3
    assert contract["markerWritten"] is True

    corrupt = [i for i in contract["migrated"] if i["action"] == "skipped_corrupt"]
    assert {i["item"] for i in corrupt} == {"settings", "theme", "user_themes"}

    assert not new["config"].exists()
    assert not Path(str(new["config"]) + ".bak").exists()
    assert not new["theme"].exists()
    assert not (new["themes"] / "bad.json").exists()
    assert not Path(str(new["themes"] / "bad.json") + ".bak").exists()
    assert (new["themes"] / "good.json").exists()
    assert (new["todo"]).exists()


# ---------------------------------------------------------------------------
# Depth masks
# ---------------------------------------------------------------------------

def test_depth_mask_selection_rules_and_warnings(tmp_path):
    env, home = _env(tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)

    _write(old["cache"] / "AbCdEf1234.png", b"REGEX")
    _write(old["cache"] / "custom-name.png", b"REFERENCED")
    _write(old["cache"] / "orphan-other.png", b"ORPHAN")
    _write(old["cache"] / "sub" / "AbCdEf1234.png", b"SUB")
    _write(old["cache"] / "corrupt-ref.png", b"CORRUPTREF")
    _write(old["cache"] / "LinkName00.png", b"target")
    (old["cache"] / "LinkName00.png").unlink()
    os.symlink(str(old["cache"] / "AbCdEf1234.png"), str(old["cache"] / "LinkName00.png"))

    _write(old["themes"] / "valid.json", json.dumps({
        "_desktopClockDepthOverlayPath": str(old["cache"] / "custom-name.png"),
        "_wallpaper": "/media/x.png",
    }))
    _write(old["themes"] / "corrupt.json", json.dumps({
        "_desktopClockDepthOverlayPath": str(old["cache"] / "corrupt-ref.png"),
    })[:-2])  # truncated JSON

    contract = _parse_contract(_run_cli(env))
    assert contract["status"] == "warnings"
    assert (new["depth"] / "AbCdEf1234.png").read_bytes() == b"REGEX"
    assert (new["depth"] / "custom-name.png").read_bytes() == b"REFERENCED"
    assert not (new["depth"] / "orphan-other.png").exists()
    assert not (new["depth"] / "corrupt-ref.png").exists()
    assert not (new["depth"] / "LinkName00.png").exists()
    assert not (new["depth"] / "sub").exists()

    # Legacy files remain untouched.
    assert (old["cache"] / "orphan-other.png").exists()
    assert (old["cache"] / "sub" / "AbCdEf1234.png").exists()
    assert (old["cache"] / "LinkName00.png").is_symlink()

    warnings_text = "\n".join(contract["warnings"])
    assert "orphan-other.png" in warnings_text
    assert "LinkName00.png" in warnings_text


# ---------------------------------------------------------------------------
# Symlinks in trees
# ---------------------------------------------------------------------------

def test_tree_symlinks_inside_recreated_outside_and_broken_skipped(tmp_path):
    env, home = _env(tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)

    _write(old["wallpapers"] / "real.png", b"REAL")
    os.symlink("real.png", str(old["wallpapers"] / "relative-link.png"))
    os.symlink(str(old["wallpapers"] / "real.png"), str(old["wallpapers"] / "abs-link.png"))
    os.symlink("/etc/passwd", str(old["wallpapers"] / "outside-link.png"))
    os.symlink("missing-target.png", str(old["wallpapers"] / "broken-link.png"))
    outside_dir = tmp_path / "outside-dir"
    outside_dir.mkdir()
    _write(outside_dir / "secret.png", b"SECRET")
    os.symlink(str(outside_dir), str(old["wallpapers"] / "linked-dir"))

    contract = _parse_contract(_run_cli(env))
    assert contract["status"] == "warnings"
    assert (new["wallpapers"] / "real.png").read_bytes() == b"REAL"

    rel_link = new["wallpapers"] / "relative-link.png"
    assert rel_link.is_symlink()
    assert os.readlink(rel_link) == "real.png"
    abs_link = new["wallpapers"] / "abs-link.png"
    assert abs_link.is_symlink()
    assert os.readlink(abs_link) == "real.png"

    assert not (new["wallpapers"] / "outside-link.png").exists()
    assert not (new["wallpapers"] / "outside-link.png").is_symlink()
    assert not (new["wallpapers"] / "broken-link.png").is_symlink()
    assert not (new["wallpapers"] / "linked-dir").exists()
    assert not (new["wallpapers"] / "secret.png").exists()

    warnings_text = "\n".join(contract["warnings"])
    assert "outside-link.png" in warnings_text
    assert "broken-link.png" in warnings_text


# ---------------------------------------------------------------------------
# Permissions, stale tmp, themes subdirs
# ---------------------------------------------------------------------------

def test_settings_permissions_0600_and_stale_fixed_tmp_does_not_fail(tmp_path):
    env, home = _env(tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)
    _write(old["config"], json.dumps({"profilePicture": str(old["wallpapers"] / "p.png")}))
    old["config"].chmod(0o644)
    old["wallpapers"].mkdir(parents=True, exist_ok=True)
    # Stale fixed-name temp file at destination must not block migration.
    new["config_dir"].mkdir(parents=True, exist_ok=True)
    (new["config_dir"] / "config.json.tmp").write_text("stale")
    stale_tmp = new["config_dir"] / ".migrate-stale"
    stale_tmp.write_text("stale")

    contract = _parse_contract(_run_cli(env))
    assert contract["status"] == "ok"
    assert stat.S_IMODE(new["config"].stat().st_mode) == 0o600
    assert stat.S_IMODE(Path(str(new["config"]) + ".bak").stat().st_mode) == 0o600
    # Stale files are left alone, not used or deleted.
    assert (new["config_dir"] / "config.json.tmp").read_text() == "stale"
    assert stale_tmp.read_text() == "stale"


def test_themes_subdirectory_warns_and_is_skipped(tmp_path):
    env, home = _env(tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)
    _write(old["themes"] / "nested" / "x.json", json.dumps({}))
    _write(old["themes"] / "ok.json", json.dumps({}))
    contract = _parse_contract(_run_cli(env))
    assert contract["status"] == "warnings"
    assert (new["themes"] / "ok.json").exists()
    assert not (new["themes"] / "nested").exists()
    assert any("subdirectory" in w for w in contract["warnings"])


# ---------------------------------------------------------------------------
# Partial write failure & marker behavior
# ---------------------------------------------------------------------------

def test_partial_write_failure_is_lazy_no_marker_and_legacy_mode(tmp_path, monkeypatch):
    home = _set_inprocess_env(monkeypatch, tmp_path)
    old = _legacy_paths(home)
    new = _xdg_paths(tmp_path)
    _write(old["wallpapers"] / "fail.png", b"DATA")

    # Make only the wallpapers destination directory unwritable.
    new["wallpapers"].mkdir(parents=True, exist_ok=True)
    new["wallpapers"].chmod(0o500)
    try:
        contract = migrate_xdg.run_migration()
    finally:
        new["wallpapers"].chmod(0o700)

    assert contract["status"] == "errors"
    assert contract["mode"] == "legacy"
    assert contract["errors"]
    assert contract["markerWritten"] is False
    assert not Path(contract["markerPath"]).exists()

    # No partial file and no leftover temp files.
    assert list(new["wallpapers"].iterdir()) == []

    # Lazy makedirs: items that never copied anything did not create folders.
    assert not new["video"].exists()
    assert not new["depth"].exists()
    assert not new["db"].parent.exists()
    assert not new["themes"].exists()
    # cacheDir was not created post-success either.
    assert not new["cache_dir"].exists()
