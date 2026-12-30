import json
import os
import subprocess
import sys
from pathlib import Path

PYTHON_DIR = Path(__file__).resolve().parents[1]
CLEANER = PYTHON_DIR / "overlay_cache_images_cleaner.py"
MIGRATE = PYTHON_DIR / "migrate_xdg.py"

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


def _write(path: Path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(data, str):
        data = data.encode("utf-8")
    path.write_bytes(data)


def _env(tmp_path: Path):
    home = tmp_path / "home"
    home.mkdir(exist_ok=True)
    env = os.environ.copy()
    env["HOME"] = str(home)
    env["XDG_CONFIG_HOME"] = str(tmp_path / "xdg" / "config")
    env["XDG_DATA_HOME"] = str(tmp_path / "xdg" / "data")
    env["XDG_CACHE_HOME"] = str(tmp_path / "xdg" / "cache")
    for name in ("XDG_STATE_HOME",):
        env.pop(name, None)
    return env, home


def _run_cleaner(env):
    return subprocess.run(
        [sys.executable, str(CLEANER)],
        cwd="/tmp",
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
    )


def test_cleaner_uses_xdg_defaults_and_never_touches_legacy(tmp_path):
    env, home = _env(tmp_path)
    cfg_dir = tmp_path / "xdg" / "config" / "nibrasshell"
    data_dir = tmp_path / "xdg" / "data" / "nibrasshell"
    legacy_cache = home / ".cache" / "nibrasshell"

    _write(
        cfg_dir / "themes" / "t.json",
        json.dumps({"_desktopClockDepthOverlayPath": str(data_dir / "depth_masks" / "keep.png")}),
    )
    _write(data_dir / "depth_masks" / "keep.png", b"KEEP")
    _write(data_dir / "depth_masks" / "orphan.png", b"ORPHAN")
    _write(data_dir / "depth_masks" / "notes.txt", b"NOT-PNG")

    # Legacy cache: same names must stay completely untouched.
    _write(legacy_cache / "keep.png", b"LEGACY-KEEP")
    _write(legacy_cache / "orphan.png", b"LEGACY-ORPHAN")
    legacy_before = {
        str(p): p.read_bytes() for p in legacy_cache.rglob("*") if p.is_file()
    }

    result = _run_cleaner(env)
    assert result.returncode == 0, result.stderr
    assert "1 image(s) were deleted" in result.stdout

    assert (data_dir / "depth_masks" / "keep.png").read_bytes() == b"KEEP"
    assert not (data_dir / "depth_masks" / "orphan.png").exists()
    assert (data_dir / "depth_masks" / "notes.txt").exists()

    legacy_after = {
        str(p): p.read_bytes() for p in legacy_cache.rglob("*") if p.is_file()
    }
    assert legacy_after == legacy_before


def test_cleaner_missing_dirs_is_noop_without_exception(tmp_path):
    env, home = _env(tmp_path)
    result = _run_cleaner(env)
    assert result.returncode == 0, result.stderr
    assert "Traceback" not in result.stderr
    assert not (home / ".cache" / "nibrasshell").exists()
    assert not (tmp_path / "xdg" / "data").exists()
    assert not (tmp_path / "xdg" / "config").exists()


def test_migrate_contract_json_shape(tmp_path):
    env, _home = _env(tmp_path)
    result = subprocess.run(
        [sys.executable, str(MIGRATE)],
        cwd="/tmp",
        env=env,
        capture_output=True,
        text=True,
        timeout=60,
    )
    assert result.returncode == 0, result.stderr
    # Exactly one compact JSON line on stdout; nothing else.
    lines = result.stdout.splitlines()
    assert len(lines) == 1
    assert lines[0].startswith("{") and lines[0].endswith("}")
    contract = json.loads(lines[0])
    assert lines[0] == json.dumps(contract, ensure_ascii=False, separators=(",", ":"))
    assert REQUIRED_CONTRACT_KEYS.issubset(contract.keys())
    assert contract["status"] in {"ok", "warnings", "errors"}
    assert contract["mode"] in {"xdg", "legacy"}
    assert isinstance(contract["errors"], list)
    assert isinstance(contract["warnings"], list)
    assert isinstance(contract["migrated"], list)
    assert isinstance(contract["markerWritten"], bool)
    assert isinstance(contract["markerPath"], str)
    for section in ("paths", "legacyPaths"):
        obj = contract[section]
        assert isinstance(obj, dict)
        assert REQUIRED_PATH_KEYS.issubset(obj.keys())
        for key in REQUIRED_PATH_KEYS:
            assert isinstance(obj[key], str)
    for item in contract["migrated"]:
        assert {"item", "source", "destination", "action"}.issubset(item.keys())
        assert item["action"] in {
            "copied",
            "rewritten",
            "skipped_existing",
            "skipped_same_path",
            "skipped_marker",
            "skipped_corrupt",
            "missing",
        }
