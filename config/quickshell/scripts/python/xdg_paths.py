#!/usr/bin/env python3
"""Single source of truth for XDG path resolution and atomic file helpers.

Only the Python standard library is allowed here: this module is imported by
scripts run with the system python (before any venv exists).
"""

from __future__ import annotations

import os
import pwd
import re
import stat
import tempfile
from pathlib import Path


class FatalXdgError(RuntimeError):
    """Raised when no usable home directory can be determined."""


# ---------------------------------------------------------------------------
# Environment / XDG base directories
# ---------------------------------------------------------------------------

def clean_env_value(raw):
    """Return a normalized absolute path from an env value, or None.

    Rules (XDG spec):
    - outer whitespace is stripped (inner spaces are preserved);
    - empty / whitespace-only values are ignored;
    - relative paths are ignored;
    - repeated slashes are collapsed and a trailing slash is removed,
      except for the root "/" itself.
    """
    if raw is None or not isinstance(raw, str):
        return None

    value = raw.strip()
    if value == "":
        return None

    value = re.sub(r"/+", "/", value)
    if value == "/":
        return "/"
    if value.endswith("/"):
        value = value[:-1]
    if not value.startswith("/"):
        return None
    return value


def home_dir() -> Path:
    """Resolve the user's home directory (HOME, then passwd, else fatal)."""
    home = clean_env_value(os.environ.get("HOME"))
    if home:
        return Path(home)

    passwd_home = ""
    try:
        passwd_home = pwd.getpwuid(os.getuid()).pw_dir
    except Exception:
        passwd_home = ""

    home = clean_env_value(passwd_home)
    if home:
        return Path(home)

    raise FatalXdgError(
        "Cannot determine home directory: HOME is unset and passwd lookup failed"
    )


def _xdg_dir(env_name: str, default_relative: str) -> Path:
    value = clean_env_value(os.environ.get(env_name))
    if value:
        return Path(value)
    return home_dir() / default_relative


def xdg_config_home() -> Path:
    return _xdg_dir("XDG_CONFIG_HOME", ".config")


def xdg_data_home() -> Path:
    return _xdg_dir("XDG_DATA_HOME", ".local/share")


def xdg_cache_home() -> Path:
    return _xdg_dir("XDG_CACHE_HOME", ".cache")


def xdg_state_home() -> Path:
    return _xdg_dir("XDG_STATE_HOME", ".local/state")


def legacy_dirs(home) -> dict:
    """Legacy NibrasShell locations (always derived from HOME, never XDG_*)."""
    home_path = Path(home)
    return {
        "cacheDir": home_path / ".cache" / "nibrasshell",
        "configFile": home_path / ".nibrasshell.json",
    }


# ---------------------------------------------------------------------------
# Python interpreter selection
# ---------------------------------------------------------------------------

def _usable_python(candidate) -> bool:
    if not candidate:
        return False
    try:
        return os.path.isfile(candidate) and os.access(candidate, os.X_OK)
    except OSError:
        return False


def check_python(data_candidate, legacy_candidate) -> tuple[str, str]:
    """Pick the preferred executable Python path.

    Returns (path_or_empty, source) where source is "data", "legacy", or
    "missing". The new (data) candidate wins when it is a regular executable
    file; otherwise the legacy candidate is used under the same condition.
    """
    for candidate, source in (
        (data_candidate, "data"),
        (legacy_candidate, "legacy"),
    ):
        if _usable_python(candidate):
            return str(candidate), source
    return "", "missing"


# ---------------------------------------------------------------------------
# Atomic filesystem helpers (shared with migrate_xdg.py)
# ---------------------------------------------------------------------------

def fsync_dir(directory) -> None:
    """Best-effort fsync of a directory after a rename."""
    try:
        fd = os.open(str(directory), os.O_RDONLY | getattr(os, "O_DIRECTORY", 0))
    except OSError:
        return
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def unique_tmp_path(directory) -> str:
    """Create and return a uniquely named temporary file in *directory*."""
    fd, path = tempfile.mkstemp(dir=str(directory), prefix=".migrate-")
    os.close(fd)
    return path


def _write_all(fd: int, data: bytes) -> None:
    view = memoryview(data)
    while view:
        written = os.write(fd, view)
        if written <= 0:
            raise OSError("short write while writing temporary file")
        view = view[written:]


def _finalize_tmp(tmp: str, dest: str, overwrite: bool) -> None:
    dest = str(dest)
    if not overwrite and os.path.lexists(dest):
        raise FileExistsError(dest)
    parent = os.path.dirname(dest) or "."
    os.replace(tmp, dest)
    fsync_dir(parent)


def atomic_write_bytes(dest, data: bytes, mode=None, overwrite: bool = False) -> None:
    """Atomically write *data* to *dest* through a unique temp file."""
    dest = str(dest)
    parent = os.path.dirname(dest) or "."
    if not os.path.isdir(parent):
        raise FileNotFoundError(parent)

    fd, tmp = tempfile.mkstemp(dir=parent, prefix=".migrate-")
    keep_tmp = True
    try:
        try:
            if mode is not None:
                os.fchmod(fd, mode)
            _write_all(fd, data)
            os.fsync(fd)
        finally:
            os.close(fd)
        _finalize_tmp(tmp, dest, overwrite)
        keep_tmp = False
    finally:
        if keep_tmp:
            try:
                os.unlink(tmp)
            except FileNotFoundError:
                pass


def atomic_copy(src, dest, mode=None, overwrite: bool = False) -> None:
    """Atomically copy a regular file through a unique temp file."""
    src = str(src)
    dest = str(dest)
    parent = os.path.dirname(dest) or "."
    if not os.path.isdir(parent):
        raise FileNotFoundError(parent)
    if not overwrite and os.path.lexists(dest):
        raise FileExistsError(dest)

    if mode is None:
        mode = stat.S_IMODE(os.stat(src).st_mode)

    src_fd = os.open(src, os.O_RDONLY)
    try:
        fd, tmp = tempfile.mkstemp(dir=parent, prefix=".migrate-")
        keep_tmp = True
        try:
            try:
                os.fchmod(fd, mode)
                while True:
                    chunk = os.read(src_fd, 1024 * 1024)
                    if not chunk:
                        break
                    _write_all(fd, chunk)
                os.fsync(fd)
            finally:
                os.close(fd)
            _finalize_tmp(tmp, dest, overwrite)
            keep_tmp = False
        finally:
            if keep_tmp:
                try:
                    os.unlink(tmp)
                except FileNotFoundError:
                    pass
    finally:
        os.close(src_fd)
