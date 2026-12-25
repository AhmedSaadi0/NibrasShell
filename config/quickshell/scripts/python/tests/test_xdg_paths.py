import json
import os
import stat
import subprocess
import sys
from pathlib import Path

import pytest

PYTHON_DIR = Path(__file__).resolve().parents[1]
if str(PYTHON_DIR) not in sys.path:
    sys.path.insert(0, str(PYTHON_DIR))

import xdg_paths  # noqa: E402


def test_clean_env_value_rules():
    assert xdg_paths.clean_env_value(None) is None
    assert xdg_paths.clean_env_value("") is None
    assert xdg_paths.clean_env_value("   \t ") is None
    assert xdg_paths.clean_env_value("relative/path") is None
    assert xdg_paths.clean_env_value("./relative") is None
    assert xdg_paths.clean_env_value("/tmp/foo/") == "/tmp/foo"
    assert xdg_paths.clean_env_value("  /tmp//a///b/  ") == "/tmp/a/b"
    assert xdg_paths.clean_env_value("/") == "/"
    assert xdg_paths.clean_env_value("/tmp/with space/dir") == "/tmp/with space/dir"
    assert xdg_paths.clean_env_value("/tmp/a  b") == "/tmp/a  b"


def test_home_dir_env_then_passwd_then_fatal(monkeypatch):
    monkeypatch.setenv("HOME", "/home/tester/")
    assert xdg_paths.home_dir() == Path("/home/tester")

    monkeypatch.delenv("HOME", raising=False)

    class _Pw:
        pw_dir = "/pw/home/"

    monkeypatch.setattr(xdg_paths.pwd, "getpwuid", lambda uid: _Pw())
    assert xdg_paths.home_dir() == Path("/pw/home")

    class _EmptyPw:
        pw_dir = ""

    monkeypatch.setattr(xdg_paths.pwd, "getpwuid", lambda uid: _EmptyPw())
    with pytest.raises(xdg_paths.FatalXdgError):
        xdg_paths.home_dir()


def test_xdg_dirs_defaults_and_no_trailing_slash(monkeypatch, tmp_path):
    home = tmp_path / "home"
    home.mkdir()
    monkeypatch.setenv("HOME", str(home))
    for name in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"):
        monkeypatch.delenv(name, raising=False)

    assert str(xdg_paths.xdg_config_home()) == str(home / ".config")
    assert str(xdg_paths.xdg_data_home()) == str(home / ".local/share")
    assert str(xdg_paths.xdg_cache_home()) == str(home / ".cache")
    assert str(xdg_paths.xdg_state_home()) == str(home / ".local/state")
    for func in (
        xdg_paths.xdg_config_home,
        xdg_paths.xdg_data_home,
        xdg_paths.xdg_cache_home,
        xdg_paths.xdg_state_home,
    ):
        value = str(func())
        assert not value.endswith("/") or value == "/"

    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path / "cfg") + "//")
    assert str(xdg_paths.xdg_config_home()) == str(tmp_path / "cfg")


def test_legacy_dirs_ignore_xdg(monkeypatch, tmp_path):
    home = tmp_path / "home"
    monkeypatch.setenv("XDG_CACHE_HOME", "/elsewhere/cache")
    legacy = xdg_paths.legacy_dirs(home)
    assert legacy["cacheDir"] == home / ".cache/nibrasshell"
    assert legacy["configFile"] == home / ".nibrasshell.json"


def test_check_python_priority(tmp_path):
    missing = tmp_path / "missing"
    assert xdg_paths.check_python(str(missing), str(missing)) == ("", "missing")

    data_py = tmp_path / "data-python"
    legacy_py = tmp_path / "legacy-python"
    data_py.write_text("#!/bin/sh\n")
    legacy_py.write_text("#!/bin/sh\n")
    data_py.chmod(0o644)
    legacy_py.chmod(0o755)
    # data exists but not executable -> legacy wins
    assert xdg_paths.check_python(str(data_py), str(legacy_py)) == (
        str(legacy_py),
        "legacy",
    )

    data_py.chmod(0o755)
    assert xdg_paths.check_python(str(data_py), str(legacy_py)) == (
        str(data_py),
        "data",
    )


def test_atomic_helpers_unique_tmp_and_permissions(tmp_path):
    dest_dir = tmp_path / "dest"
    dest_dir.mkdir()
    src = tmp_path / "src.txt"
    src.write_bytes(b"hello")
    src.chmod(0o640)

    # A stale fixed-name temp must not interfere with unique temp names.
    (dest_dir / "dest.txt.tmp").write_text("stale")

    first = xdg_paths.unique_tmp_path(dest_dir)
    second = xdg_paths.unique_tmp_path(dest_dir)
    assert first != second
    assert Path(first).name.startswith(".migrate-")
    Path(first).unlink()
    Path(second).unlink()

    dest = dest_dir / "dest.txt"
    xdg_paths.atomic_copy(str(src), str(dest))
    assert dest.read_bytes() == b"hello"
    assert stat.S_IMODE(dest.stat().st_mode) == 0o640
    assert sorted(p.name for p in dest_dir.iterdir()) == ["dest.txt", "dest.txt.tmp"]

    dest2 = dest_dir / "written.json"
    xdg_paths.atomic_write_bytes(str(dest2), b"{}", mode=0o600)
    assert dest2.read_bytes() == b"{}"
    assert stat.S_IMODE(dest2.stat().st_mode) == 0o600

    with pytest.raises(FileExistsError):
        xdg_paths.atomic_copy(str(src), str(dest))


def test_atomic_helpers_reject_broken_symlink_destination(tmp_path):
    dest_dir = tmp_path / "dest"
    dest_dir.mkdir()
    src = tmp_path / "src.txt"
    src.write_bytes(b"DATA")

    dest = dest_dir / "broken-link"
    missing_target = tmp_path / "missing-target"
    os.symlink(str(missing_target), str(dest))
    assert dest.is_symlink()
    assert not dest.exists()

    with pytest.raises(FileExistsError):
        xdg_paths.atomic_copy(str(src), str(dest))
    assert dest.is_symlink()
    assert os.readlink(dest) == str(missing_target)
    assert sorted(p.name for p in dest_dir.iterdir()) == ["broken-link"]

    dest2 = dest_dir / "broken-write"
    missing_target2 = tmp_path / "missing-target-2"
    os.symlink(str(missing_target2), str(dest2))
    with pytest.raises(FileExistsError):
        xdg_paths.atomic_write_bytes(str(dest2), b"{}", mode=0o600)
    assert dest2.is_symlink()
    assert os.readlink(dest2) == str(missing_target2)
    assert sorted(p.name for p in dest_dir.iterdir()) == ["broken-link", "broken-write"]


def _run_script(script: Path, *args, cwd="/tmp", env=None):
    if env is not None:
        env = dict(env)
        extra = os.pathsep.join(p for p in sys.path if p)
        existing = env.get("PYTHONPATH", "")
        env["PYTHONPATH"] = extra + (os.pathsep + existing if existing else "")
    return subprocess.run(
        [sys.executable, str(script), *args],
        cwd=cwd,
        capture_output=True,
        text=True,
        env=env,
        timeout=30,
    )


def test_smoke_help_from_neutral_cwd(tmp_path):
    env = os.environ.copy()
    env["HOME"] = str(tmp_path / "home")
    env["XDG_CONFIG_HOME"] = str(tmp_path / "cfg")
    env["XDG_DATA_HOME"] = str(tmp_path / "data")
    env["XDG_CACHE_HOME"] = str(tmp_path / "cache")

    for rel in (
        "network/live_usage.py",
        "network/data_usage.py",
        "overlay_cache_images_cleaner.py",
    ):
        script = PYTHON_DIR / rel
        result = _run_script(script, "--help", cwd="/tmp", env=env)
        assert result.returncode == 0, (
            f"{rel} --help failed: stdout={result.stdout!r} stderr={result.stderr!r}"
        )


def test_data_usage_app_breakdown_missing_db_creates_nothing(tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    vnstat = fake_bin / "vnstat"
    vnstat.write_text(
        "#!/bin/sh\n"
        "cat <<'JSON'\n"
        '{"interfaces":[{"name":"eth0","traffic":{"day":['
        '{"date":{"year":2026,"month":1,"day":1},"rx":1000,"tx":500}'
        "]}}]}\n"
        "JSON\n"
    )
    vnstat.chmod(0o755)

    home = tmp_path / "home"
    home.mkdir()
    env = os.environ.copy()
    env["HOME"] = str(home)
    env["PATH"] = f"{fake_bin}:{env.get('PATH', '')}"
    env["XDG_CONFIG_HOME"] = str(tmp_path / "cfg")
    env["XDG_DATA_HOME"] = str(tmp_path / "data")
    env["XDG_CACHE_HOME"] = str(tmp_path / "cache")

    result = _run_script(
        PYTHON_DIR / "network" / "data_usage.py",
        "--mode",
        "app-breakdown",
        "--interface",
        "eth0",
        "--start-date",
        "2026-01-01",
        "--end-date",
        "2026-01-01",
        cwd="/tmp",
        env=env,
    )
    assert result.returncode == 0, result.stderr
    payload = json.loads(result.stdout)
    assert payload["status"] == "success"

    # Missing DB is a read-only condition: no DB file and no parent directory.
    assert not (tmp_path / "data").exists()
