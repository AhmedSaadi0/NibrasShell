#!/usr/bin/env python3
"""One-shot, copy-only migration of NibrasShell data from legacy cache paths
into XDG locations.

Contract (stdout): exactly one compact JSON line with keys:
  status, mode, errors, warnings, migrated, paths, legacyPaths,
  markerWritten, markerPath

All diagnostics go to stderr. Exit code is 0 whenever the contract is emitted
(any status); non-zero only when the contract itself cannot be produced (for
example when the home directory cannot be resolved).

This script NEVER deletes or moves anything from the legacy locations.
"""

from __future__ import annotations

import fcntl
import json
import os
import re
import sqlite3
import stat
import sys
import tempfile
from pathlib import Path
from urllib.parse import quote, unquote, urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import xdg_paths  # noqa: E402

MARKER_NAME = ".xdg_migrated_v1"
LOCK_NAME = ".xdg_migrate.lock"
DEPTH_PNG_RE = re.compile(r"^[A-Za-z0-9]{10}\.png$")

MANIFEST_ITEMS = [
    "settings",
    "theme",
    "user_themes",
    "todo",
    "network_db",
    "wallpapers",
    "video_wallpapers",
    "depth_masks",
    "system_actions_cache",
]

SETTINGS_REWRITE_KEYS = frozenset({"profilePicture"})
THEME_REWRITE_KEYS = frozenset({"_wallpaper", "_desktopClockDepthOverlayPath"})

SQLITE_SIDECARS = ("-wal", "-shm", "-journal")


class SqliteIntegrityError(RuntimeError):
    """Raised when a sqlite backup fails its integrity check."""


# ---------------------------------------------------------------------------
# Path schema
# ---------------------------------------------------------------------------

def compute_paths(home=None):
    """Return (xdg_paths_dict, legacy_paths_dict). All folder values have no
    trailing slash, except legacyPaths.depthMasksDir which is the legacy cache
    root itself."""
    if home is None:
        home = xdg_paths.home_dir()
    home = Path(home)

    config_home = xdg_paths.xdg_config_home()
    data_home = xdg_paths.xdg_data_home()
    cache_home = xdg_paths.xdg_cache_home()

    legacy = xdg_paths.legacy_dirs(home)
    legacy_cache = legacy["cacheDir"]

    config_dir = config_home / "nibrasshell"
    data_dir = data_home / "nibrasshell"
    cache_dir = cache_home / "nibrasshell"

    data_python = data_dir / "venv" / "bin" / "python"
    legacy_python = legacy_cache / "venv" / "bin" / "python"
    py_path, py_source = xdg_paths.check_python(str(data_python), str(legacy_python))

    paths = {
        "configHome": str(config_home),
        "dataHome": str(data_home),
        "cacheHome": str(cache_home),
        "configDir": str(config_dir),
        "dataDir": str(data_dir),
        "cacheDir": str(cache_dir),
        "configFile": str(config_dir / "config.json"),
        "themeFile": str(config_dir / "theme.json"),
        "userThemesDir": str(config_dir / "themes"),
        "todoFile": str(data_dir / "todo.json"),
        "networkDbPath": str(data_dir / "network_usage" / "live_usage.sqlite"),
        "downloadedWallpapersDir": str(data_dir / "wallpapers"),
        "videoWallpapersDir": str(data_dir / "video_wallpapers"),
        "depthMasksDir": str(data_dir / "depth_masks"),
        "systemActionsCacheFile": str(cache_dir / "system_actions.json"),
        "pythonPath": py_path,
        "pythonPathSource": py_source,
    }

    legacy_py_path, legacy_py_source = xdg_paths.check_python(
        str(legacy_python), str(legacy_python)
    )
    legacy_paths = {
        "configHome": str(home / ".config"),
        "dataHome": str(home / ".local" / "share"),
        "cacheHome": str(home / ".cache"),
        "configDir": str(legacy_cache),
        "dataDir": str(legacy_cache),
        "cacheDir": str(legacy_cache),
        "configFile": str(legacy["configFile"]),
        "themeFile": str(legacy_cache / "theme.json"),
        "userThemesDir": str(legacy_cache / "themes"),
        "todoFile": str(legacy_cache / "todo.json"),
        "networkDbPath": str(legacy_cache / "network_usage" / "live_usage.sqlite"),
        "downloadedWallpapersDir": str(legacy_cache / "wallpapers"),
        "videoWallpapersDir": str(legacy_cache / "video_wallpapers"),
        "depthMasksDir": str(legacy_cache),
        "systemActionsCacheFile": str(legacy_cache / "system_actions.json"),
        "pythonPath": legacy_py_path,
        "pythonPathSource": legacy_py_source,
    }

    return paths, legacy_paths


def _manifest_pairs(paths, legacy_paths):
    return [
        ("settings", legacy_paths["configFile"], paths["configFile"]),
        ("theme", legacy_paths["themeFile"], paths["themeFile"]),
        ("user_themes", legacy_paths["userThemesDir"], paths["userThemesDir"]),
        ("todo", legacy_paths["todoFile"], paths["todoFile"]),
        ("network_db", legacy_paths["networkDbPath"], paths["networkDbPath"]),
        (
            "wallpapers",
            legacy_paths["downloadedWallpapersDir"],
            paths["downloadedWallpapersDir"],
        ),
        (
            "video_wallpapers",
            legacy_paths["videoWallpapersDir"],
            paths["videoWallpapersDir"],
        ),
        ("depth_masks", legacy_paths["depthMasksDir"], paths["depthMasksDir"]),
        (
            "system_actions_cache",
            legacy_paths["systemActionsCacheFile"],
            paths["systemActionsCacheFile"],
        ),
    ]


def _entry(item, source, destination, action, warning=None):
    entry = {
        "item": item,
        "source": str(source) if source is not None else "",
        "destination": str(destination) if destination is not None else "",
        "action": action,
    }
    if warning:
        entry["warning"] = warning
    return entry


# ---------------------------------------------------------------------------
# Path rewriting helpers
# ---------------------------------------------------------------------------

def _is_within(path, root):
    try:
        return os.path.commonpath([path, root]) == root
    except ValueError:
        return False


def _map_legacy_path(candidate, legacy_cache_dir, paths):
    old_cache = os.path.abspath(os.path.normpath(str(legacy_cache_dir)))
    cand = os.path.abspath(os.path.normpath(str(candidate)))
    if not _is_within(cand, old_cache):
        return None

    old_wallpapers = os.path.join(old_cache, "wallpapers")
    if _is_within(cand, old_wallpapers):
        rel = os.path.relpath(cand, old_wallpapers)
        return os.path.normpath(os.path.join(paths["downloadedWallpapersDir"], rel))

    old_video = os.path.join(old_cache, "video_wallpapers")
    if _is_within(cand, old_video):
        rel = os.path.relpath(cand, old_video)
        return os.path.normpath(os.path.join(paths["videoWallpapersDir"], rel))

    # Per PLAN.md §7.1, any direct file in the legacy cache root maps to
    # depth_masks/ with the same basename. This is intentionally not limited
    # to .png because §7.2 also selects custom-named root files referenced by
    # a theme JSON (control files like todo.json/theme.json are never used in
    # allowlisted path fields; if one were, it would follow §7.1 literally).
    if os.path.dirname(cand) == old_cache:
        return os.path.normpath(
            os.path.join(paths["depthMasksDir"], os.path.basename(cand))
        )
    return None


def _lexical_path_from_value(value, home):
    if not isinstance(value, str) or value == "":
        return None
    if value.startswith("file://"):
        raw_path = unquote(urlparse(value).path)
    elif value.startswith("~/"):
        raw_path = os.path.join(str(home), value[2:])
    elif value.startswith("/"):
        raw_path = value
    else:
        return None
    return os.path.abspath(os.path.normpath(raw_path))


def _convert_path_value(value, home, legacy_cache_dir, paths):
    """Return (new_value, changed). Preserves the original value format
    (file:// URL, ~/ path, or absolute path)."""
    if not isinstance(value, str) or value == "":
        return value, False

    if value.startswith("file://"):
        kind = "url"
        raw_path = unquote(urlparse(value).path)
    elif value.startswith("~/"):
        kind = "tilde"
        raw_path = os.path.join(str(home), value[2:])
    elif value.startswith("/"):
        kind = "abs"
        raw_path = value
    else:
        return value, False

    if not raw_path:
        return value, False

    candidate = os.path.abspath(os.path.normpath(raw_path))
    mapped = _map_legacy_path(candidate, legacy_cache_dir, paths)
    if mapped is None:
        return value, False

    mapped = os.path.normpath(mapped)
    if kind == "url":
        new_value = "file://" + quote(mapped)
    elif kind == "tilde":
        home_abs = os.path.abspath(os.path.normpath(str(home)))
        if _is_within(mapped, home_abs):
            rel = os.path.relpath(mapped, home_abs)
            new_value = "~/" + rel
        else:
            new_value = mapped
    else:
        new_value = mapped

    if new_value == value:
        return value, False
    return new_value, True


# ---------------------------------------------------------------------------
# sqlite helpers
# ---------------------------------------------------------------------------

def _find_open_pids(path):
    target = os.path.abspath(str(path))
    pids = []
    try:
        proc_entries = os.listdir("/proc")
    except OSError:
        return pids
    for name in proc_entries:
        if not name.isdigit():
            continue
        fd_dir = os.path.join("/proc", name, "fd")
        try:
            fds = os.listdir(fd_dir)
        except OSError:
            continue
        for fd in fds:
            try:
                link = os.readlink(os.path.join(fd_dir, fd))
            except OSError:
                continue
            if link == target:
                pids.append(name)
                break
    return pids


def _sqlite_backup_atomic(source, destination):
    parent = os.path.dirname(destination)
    os.makedirs(parent, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=parent, prefix=".migrate-")
    os.close(fd)
    src_con = None
    dst_con = None
    try:
        uri = "file:" + quote(os.path.abspath(source), safe="/") + "?mode=ro"
        src_con = sqlite3.connect(uri, uri=True)
        dst_con = sqlite3.connect(tmp)
        src_con.backup(dst_con)
        row = dst_con.execute("PRAGMA quick_check").fetchone()
        dst_con.commit()
        if not row or str(row[0]).lower() != "ok":
            raise SqliteIntegrityError(f"quick_check failed: {row!r}")
        dst_con.close()
        dst_con = None
        src_con.close()
        src_con = None

        f = os.open(tmp, os.O_RDONLY)
        try:
            os.fsync(f)
        finally:
            os.close(f)

        if os.path.exists(destination):
            raise FileExistsError(destination)
        os.replace(tmp, destination)
        tmp = None
        xdg_paths.fsync_dir(parent)
    finally:
        if dst_con is not None:
            try:
                dst_con.close()
            except Exception:
                pass
        if src_con is not None:
            try:
                src_con.close()
            except Exception:
                pass
        if tmp and os.path.exists(tmp):
            try:
                os.unlink(tmp)
            except OSError:
                pass


# ---------------------------------------------------------------------------
# Migrator
# ---------------------------------------------------------------------------

class Migrator:
    def __init__(self, home, paths, legacy_paths):
        self.home = Path(home)
        self.paths = paths
        self.legacy_paths = legacy_paths
        self.legacy_cache_dir = legacy_paths["cacheDir"]
        self.errors = []
        self.warnings = []
        self.migrated = []

    # -- diagnostics -------------------------------------------------------
    def add_error(self, item, message):
        self.errors.append(f"{item}: {message}")

    def add_warning(self, item, message):
        self.warnings.append(f"{item}: {message}")

    # -- manifest orchestration -------------------------------------------
    def run_all(self):
        self.migrate_settings()
        self.migrate_theme_file()
        self.migrate_user_themes()
        self.migrate_todo()
        self.migrate_network_db()
        self.migrate_tree(
            "wallpapers",
            self.legacy_paths["downloadedWallpapersDir"],
            self.paths["downloadedWallpapersDir"],
        )
        self.migrate_tree(
            "video_wallpapers",
            self.legacy_paths["videoWallpapersDir"],
            self.paths["videoWallpapersDir"],
        )
        self.migrate_depth_masks()
        self.migrate_system_actions_cache()

    def ensure_write_dirs(self):
        dirs = [
            self.paths["dataDir"],
            self.paths["userThemesDir"],
            self.paths["downloadedWallpapersDir"],
            self.paths["videoWallpapersDir"],
            os.path.dirname(self.paths["networkDbPath"]),
            self.paths["depthMasksDir"],
            self.paths["cacheDir"],
        ]
        for directory in dirs:
            try:
                os.makedirs(directory, exist_ok=True)
            except OSError as exc:
                self.add_error("dirs", f"cannot create {directory}: {exc}")

    # -- plain / JSON files ------------------------------------------------
    def migrate_plain_file(
        self,
        item,
        source,
        destination,
        validate_json=False,
        rewrite_allowlist=None,
        force_mode=None,
    ):
        src = str(source)
        dst = str(destination)

        if os.path.abspath(src) == os.path.abspath(dst):
            self.migrated.append(_entry(item, src, dst, "skipped_same_path"))
            return
        if os.path.lexists(dst):
            self.migrated.append(_entry(item, src, dst, "skipped_existing"))
            return
        if not os.path.isfile(src):
            self.migrated.append(_entry(item, src, dst, "missing"))
            return

        try:
            src_mode = stat.S_IMODE(os.stat(src).st_mode)
            dest_mode = force_mode if force_mode is not None else src_mode

            if validate_json or rewrite_allowlist is not None:
                with open(src, "rb") as fh:
                    original = fh.read()
                try:
                    parsed = json.loads(original.decode("utf-8"))
                except Exception as exc:
                    self.add_warning(item, f"corrupt JSON in {src}: {exc}")
                    self.migrated.append(_entry(item, src, dst, "skipped_corrupt"))
                    return
                if not isinstance(parsed, dict):
                    self.add_warning(item, f"corrupt JSON in {src}: expected object")
                    self.migrated.append(_entry(item, src, dst, "skipped_corrupt"))
                    return

                if rewrite_allowlist is not None:
                    changed = False
                    for key in rewrite_allowlist:
                        if key in parsed:
                            new_val, did = _convert_path_value(
                                parsed[key],
                                self.home,
                                self.legacy_cache_dir,
                                self.paths,
                            )
                            if did:
                                parsed[key] = new_val
                                changed = True
                    parent = os.path.dirname(dst)
                    if parent:
                        os.makedirs(parent, exist_ok=True)
                    if changed:
                        new_data = json.dumps(
                            parsed, ensure_ascii=False, indent=2
                        ).encode("utf-8")
                        xdg_paths.atomic_write_bytes(
                            dst + ".bak",
                            original,
                            mode=dest_mode,
                            overwrite=True,
                        )
                        xdg_paths.atomic_write_bytes(dst, new_data, mode=dest_mode)
                        self.migrated.append(_entry(item, src, dst, "rewritten"))
                    else:
                        xdg_paths.atomic_write_bytes(
                            dst, original, mode=dest_mode
                        )
                        self.migrated.append(_entry(item, src, dst, "copied"))
                    return

                parent = os.path.dirname(dst)
                if parent:
                    os.makedirs(parent, exist_ok=True)
                xdg_paths.atomic_write_bytes(dst, original, mode=dest_mode)
                self.migrated.append(_entry(item, src, dst, "copied"))
                return

            parent = os.path.dirname(dst)
            if parent:
                os.makedirs(parent, exist_ok=True)
            xdg_paths.atomic_copy(src, dst, mode=force_mode)
            self.migrated.append(_entry(item, src, dst, "copied"))
        except FileExistsError:
            self.migrated.append(_entry(item, src, dst, "skipped_existing"))
        except OSError as exc:
            self.add_error(item, f"{src} -> {dst}: {exc}")

    # -- manifest items ----------------------------------------------------
    def migrate_settings(self):
        self.migrate_plain_file(
            "settings",
            self.legacy_paths["configFile"],
            self.paths["configFile"],
            rewrite_allowlist=SETTINGS_REWRITE_KEYS,
            force_mode=0o600,
        )

    def migrate_theme_file(self):
        self.migrate_plain_file(
            "theme",
            self.legacy_paths["themeFile"],
            self.paths["themeFile"],
            validate_json=True,
        )

    def migrate_todo(self):
        src = self.legacy_paths["todoFile"]
        dst = self.paths["todoFile"]
        self.migrate_plain_file("todo", src, dst)
        src_bak = src + ".bak"
        if os.path.lexists(src_bak):
            self.migrate_plain_file("todo", src_bak, dst + ".bak")

    def migrate_system_actions_cache(self):
        self.migrate_plain_file(
            "system_actions_cache",
            self.legacy_paths["systemActionsCacheFile"],
            self.paths["systemActionsCacheFile"],
        )

    def migrate_user_themes(self):
        item = "user_themes"
        src_dir = self.legacy_paths["userThemesDir"]
        dst_dir = self.paths["userThemesDir"]

        if os.path.abspath(src_dir) == os.path.abspath(dst_dir):
            self.migrated.append(_entry(item, src_dir, dst_dir, "skipped_same_path"))
            return
        if os.path.islink(src_dir) or (
            os.path.lexists(src_dir) and not os.path.isdir(src_dir)
        ):
            self.add_warning(item, f"unsafe legacy themes path skipped: {src_dir}")
            self.migrated.append(
                _entry(item, src_dir, dst_dir, "skipped_corrupt", warning="unsafe path")
            )
            return
        if not os.path.isdir(src_dir):
            self.migrated.append(_entry(item, src_dir, dst_dir, "missing"))
            return

        try:
            with os.scandir(src_dir) as iterator:
                entries = sorted(iterator, key=lambda e: e.name)
        except OSError as exc:
            self.add_error(item, f"cannot list {src_dir}: {exc}")
            return

        for entry in entries:
            src = entry.path
            dst = os.path.join(dst_dir, entry.name)
            if entry.is_symlink():
                self._handle_symlink(item, src, dst, src_dir, dst_dir)
            elif entry.is_dir(follow_symlinks=False):
                self.add_warning(item, f"subdirectory skipped in themes dir: {src}")
                self.migrated.append(
                    _entry(
                        item,
                        src,
                        dst,
                        "skipped_corrupt",
                        warning="subdirectory not supported",
                    )
                )
            elif entry.is_file(follow_symlinks=False):
                if entry.name.lower().endswith(".json"):
                    self.migrate_plain_file(
                        item,
                        src,
                        dst,
                        rewrite_allowlist=THEME_REWRITE_KEYS,
                    )
                else:
                    self.migrate_plain_file(item, src, dst)
            else:
                self.add_warning(item, f"unexpected file skipped: {src}")
                self.migrated.append(
                    _entry(
                        item,
                        src,
                        dst,
                        "skipped_corrupt",
                        warning="unexpected file type",
                    )
                )

    # -- trees with symlinks ----------------------------------------------
    def _handle_symlink(self, item, src, dst, src_root, dst_root):
        if os.path.abspath(src) == os.path.abspath(dst):
            self.migrated.append(_entry(item, src, dst, "skipped_same_path"))
            return
        if os.path.lexists(dst):
            self.migrated.append(_entry(item, src, dst, "skipped_existing"))
            return

        try:
            raw_target = os.readlink(src)
        except OSError as exc:
            self.add_error(item, f"cannot read symlink {src}: {exc}")
            return

        root_abs = os.path.abspath(os.path.normpath(str(src_root)))
        if os.path.isabs(raw_target):
            target_abs = os.path.abspath(os.path.normpath(raw_target))
        else:
            target_abs = os.path.abspath(
                os.path.normpath(os.path.join(os.path.dirname(src), raw_target))
            )

        if not _is_within(target_abs, root_abs) or not os.path.exists(target_abs):
            self.add_warning(item, f"unsafe or broken symlink skipped: {src} -> {raw_target}")
            self.migrated.append(
                _entry(
                    item,
                    src,
                    dst,
                    "skipped_corrupt",
                    warning="unsafe or broken symlink",
                )
            )
            return

        rel_target = os.path.relpath(target_abs, root_abs)
        dest_target = os.path.abspath(
            os.path.normpath(os.path.join(dst_root, rel_target))
        )
        link_text = os.path.relpath(dest_target, os.path.dirname(os.path.abspath(dst)))

        try:
            parent = os.path.dirname(dst)
            if parent:
                os.makedirs(parent, exist_ok=True)
            tmp = xdg_paths.unique_tmp_path(parent)
            os.unlink(tmp)
            try:
                os.symlink(link_text, tmp)
                if os.path.lexists(dst):
                    os.unlink(tmp)
                    self.migrated.append(_entry(item, src, dst, "skipped_existing"))
                    return
                os.replace(tmp, dst)
                xdg_paths.fsync_dir(parent)
                self.migrated.append(_entry(item, src, dst, "copied"))
            except Exception:
                try:
                    os.unlink(tmp)
                except OSError:
                    pass
                raise
        except OSError as exc:
            self.add_error(item, f"symlink {src} -> {dst}: {exc}")

    def migrate_tree(self, item, src_root, dst_root):
        if os.path.abspath(src_root) == os.path.abspath(dst_root):
            self.migrated.append(_entry(item, src_root, dst_root, "skipped_same_path"))
            return
        if os.path.islink(src_root) or (
            os.path.lexists(src_root) and not os.path.isdir(src_root)
        ):
            self.add_warning(item, f"unsafe legacy tree path skipped: {src_root}")
            self.migrated.append(
                _entry(item, src_root, dst_root, "skipped_corrupt", warning="unsafe path")
            )
            return
        if not os.path.isdir(src_root):
            self.migrated.append(_entry(item, src_root, dst_root, "missing"))
            return

        stack = [("", src_root)]
        while stack:
            rel_dir, abs_dir = stack.pop()
            try:
                with os.scandir(abs_dir) as iterator:
                    entries = sorted(iterator, key=lambda e: e.name)
            except OSError as exc:
                self.add_error(item, f"cannot list {abs_dir}: {exc}")
                continue

            subdirs = []
            for entry in entries:
                rel = os.path.join(rel_dir, entry.name) if rel_dir else entry.name
                src = entry.path
                dst = os.path.join(dst_root, rel)
                if entry.is_symlink():
                    self._handle_symlink(item, src, dst, src_root, dst_root)
                elif entry.is_dir(follow_symlinks=False):
                    subdirs.append((rel, src))
                elif entry.is_file(follow_symlinks=False):
                    if os.path.abspath(src) == os.path.abspath(dst):
                        self.migrated.append(_entry(item, src, dst, "skipped_same_path"))
                        continue
                    if os.path.lexists(dst):
                        self.migrated.append(_entry(item, src, dst, "skipped_existing"))
                        continue
                    try:
                        parent = os.path.dirname(dst)
                        if parent:
                            os.makedirs(parent, exist_ok=True)
                        xdg_paths.atomic_copy(src, dst)
                        self.migrated.append(_entry(item, src, dst, "copied"))
                    except FileExistsError:
                        self.migrated.append(_entry(item, src, dst, "skipped_existing"))
                    except OSError as exc:
                        self.add_error(item, f"{src} -> {dst}: {exc}")
                else:
                    self.add_warning(item, f"unexpected file type skipped: {src}")
                    self.migrated.append(
                        _entry(
                            item,
                            src,
                            dst,
                            "skipped_corrupt",
                            warning="unexpected file type",
                        )
                    )
            for sub in reversed(subdirs):
                stack.append(sub)

    # -- depth masks -------------------------------------------------------
    def _collect_depth_references(self):
        referenced = set()
        themes_dir = self.legacy_paths["userThemesDir"]
        root = os.path.abspath(os.path.normpath(self.legacy_paths["depthMasksDir"]))
        if not os.path.isdir(themes_dir) or os.path.islink(themes_dir):
            return referenced
        try:
            with os.scandir(themes_dir) as iterator:
                theme_files = sorted(
                    (e for e in iterator if e.is_file(follow_symlinks=False) and e.name.lower().endswith(".json")),
                    key=lambda e: e.name,
                )
        except OSError:
            return referenced
        for entry in theme_files:
            try:
                with open(entry.path, "r", encoding="utf-8") as fh:
                    data = json.load(fh)
            except Exception:
                continue
            if not isinstance(data, dict):
                continue
            value = data.get("_desktopClockDepthOverlayPath")
            resolved = _lexical_path_from_value(value, self.home)
            if not resolved:
                continue
            if os.path.dirname(resolved) == root:
                referenced.add(os.path.basename(resolved))
        return referenced

    def migrate_depth_masks(self):
        item = "depth_masks"
        root = self.legacy_paths["depthMasksDir"]
        dst_dir = self.paths["depthMasksDir"]

        if not os.path.lexists(root):
            self.migrated.append(_entry(item, root, dst_dir, "missing"))
            return
        if os.path.islink(root) or not os.path.isdir(root):
            self.add_warning(item, f"unsafe legacy depth cache root skipped: {root}")
            self.migrated.append(
                _entry(item, root, dst_dir, "skipped_corrupt", warning="unsafe path")
            )
            return

        referenced = self._collect_depth_references()
        try:
            with os.scandir(root) as iterator:
                entries = sorted(iterator, key=lambda e: e.name)
        except OSError as exc:
            self.add_error(item, f"cannot list {root}: {exc}")
            return

        for entry in entries:
            name = entry.name
            src = entry.path
            is_regular = entry.is_file(follow_symlinks=False) and not entry.is_symlink()
            selected = is_regular and (
                DEPTH_PNG_RE.match(name) is not None or name in referenced
            )
            if selected:
                dst = os.path.join(dst_dir, name)
                if os.path.abspath(src) == os.path.abspath(dst):
                    self.migrated.append(_entry(item, src, dst, "skipped_same_path"))
                elif os.path.lexists(dst):
                    self.migrated.append(_entry(item, src, dst, "skipped_existing"))
                else:
                    try:
                        os.makedirs(dst_dir, exist_ok=True)
                        xdg_paths.atomic_copy(src, dst)
                        self.migrated.append(_entry(item, src, dst, "copied"))
                    except FileExistsError:
                        self.migrated.append(_entry(item, src, dst, "skipped_existing"))
                    except OSError as exc:
                        self.add_error(item, f"{src} -> {dst}: {exc}")
            elif name.lower().endswith(".png"):
                self.add_warning(
                    item,
                    f"unrecognized depth image left untouched in legacy cache: {src}",
                )

    # -- network sqlite ----------------------------------------------------
    def migrate_network_db(self):
        item = "network_db"
        src = self.legacy_paths["networkDbPath"]
        dst = self.paths["networkDbPath"]

        if os.path.abspath(src) == os.path.abspath(dst):
            self.migrated.append(_entry(item, src, dst, "skipped_same_path"))
            return
        if os.path.lexists(dst):
            self.migrated.append(_entry(item, src, dst, "skipped_existing"))
            return
        if not os.path.isfile(src):
            self.migrated.append(_entry(item, src, dst, "missing"))
            return

        open_pids = _find_open_pids(src)
        if open_pids:
            self.add_warning(
                item,
                "legacy sqlite database open in pids: " + ", ".join(sorted(open_pids)),
            )

        try:
            os.makedirs(os.path.dirname(dst), exist_ok=True)
        except OSError as exc:
            self.add_error(item, f"cannot create destination dir: {exc}")
            return

        try:
            _sqlite_backup_atomic(src, dst)
            self.migrated.append(_entry(item, src, dst, "copied"))
            return
        except SqliteIntegrityError as exc:
            self.add_error(item, str(exc))
            return
        except Exception as exc:
            self.add_warning(item, f"sqlite_fallback_copy: backup failed: {exc}")

        # Fallback: copy main file + any sidecars located next to it.
        try:
            xdg_paths.atomic_copy(src, dst)
        except FileExistsError:
            self.migrated.append(_entry(item, src, dst, "skipped_existing"))
            return
        except OSError as exc:
            self.add_error(item, f"{src} -> {dst}: {exc}")
            return
        sidecar_failed = False
        for suffix in SQLITE_SIDECARS:
            side = src + suffix
            if os.path.isfile(side):
                try:
                    xdg_paths.atomic_copy(side, dst + suffix, overwrite=True)
                except OSError as exc:
                    sidecar_failed = True
                    self.add_error(item, f"{side} -> {dst + suffix}: {exc}")
        if not sidecar_failed:
            self.migrated.append(_entry(item, src, dst, "copied"))


# ---------------------------------------------------------------------------
# Entrypoint
# ---------------------------------------------------------------------------

def run_migration():
    home = xdg_paths.home_dir()
    paths, legacy_paths = compute_paths(home)

    marker_path = os.path.join(paths["configDir"], MARKER_NAME)
    lock_path = os.path.join(paths["configDir"], LOCK_NAME)

    migrator = Migrator(home, paths, legacy_paths)
    marker_written = False
    locked = False
    lock_fd = None

    try:
        os.makedirs(paths["configDir"], exist_ok=True)
    except OSError as exc:
        migrator.add_error("configDir", f"cannot create {paths['configDir']}: {exc}")

    if not migrator.errors:
        try:
            lock_fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
        except OSError as exc:
            migrator.add_error("lock", f"cannot open {lock_path}: {exc}")

    if lock_fd is not None:
        try:
            fcntl.flock(lock_fd, fcntl.LOCK_EX)
            locked = True
            fast_path = os.path.exists(marker_path)
            if fast_path:
                for item, src, dst in _manifest_pairs(paths, legacy_paths):
                    migrator.migrated.append(
                        _entry(item, src, dst, "skipped_marker")
                    )
            else:
                migrator.run_all()

            if not migrator.errors:
                migrator.ensure_write_dirs()

            if not migrator.errors and not fast_path:
                try:
                    xdg_paths.atomic_write_bytes(
                        marker_path,
                        b'{"version":1,"mode":"xdg"}',
                        mode=0o644,
                    )
                    marker_written = True
                except OSError as exc:
                    migrator.add_error("marker", f"cannot write {marker_path}: {exc}")
        finally:
            if locked:
                try:
                    fcntl.flock(lock_fd, fcntl.LOCK_UN)
                except OSError:
                    pass
            os.close(lock_fd)

    if migrator.errors:
        status = "errors"
        mode = "legacy"
    elif migrator.warnings:
        status = "warnings"
        mode = "xdg"
    else:
        status = "ok"
        mode = "xdg"

    contract = {
        "status": status,
        "mode": mode,
        "errors": migrator.errors,
        "warnings": migrator.warnings,
        "migrated": migrator.migrated,
        "paths": paths,
        "legacyPaths": legacy_paths,
        "markerWritten": marker_written,
        "markerPath": marker_path,
    }
    print(json.dumps(contract, ensure_ascii=False, separators=(",", ":")))
    return contract


if __name__ == "__main__":
    run_migration()
