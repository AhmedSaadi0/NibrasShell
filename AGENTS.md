# AGENTS.md — NibrasShell (Hyprland + Quickshell project)

This file explains the **whole repository**. For any work inside
`config/quickshell/`, also read `config/quickshell/AGENTS.md`; that file is
more specific and takes precedence for files under that directory.

## Project overview

NibrasShell is an AI-integrated Hyprland desktop shell. It combines:

1. **Hyprland configuration in Lua** (`hyprland.lua` + `lua/*.lua`) for
   monitors, environment, autostart, settings, animations, keybinds, and rules.
2. **Quickshell UI** (`config/quickshell/`, QML/Qt 6) for the top bar, left
   panel, smart capsule, dock, launcher, notifications, lock screen, settings,
   theming, and AI features. It is paired with Python and Bash helper scripts.
3. **Interactive installer** (`nibras_installer/`, Python) that backs up and
   deploys the configuration on Arch/Fedora/Void systems.

Additional directories hold tests, CI, the documentation website, and wiki
pages.

## Repository layout

| Path | Purpose |
|---|---|
| `hyprland.lua` | Hyprland Lua entry point. Sets `package.path` and only `require`s modules from `lua/`. No config logic lives here. |
| `lua/monitors.lua` | Monitor outputs/modes/positions/scales. |
| `lua/env.lua` | Hyprland/session environment variables. |
| `lua/autostart.lua` | Startup commands via `hl.on("hyprland.start", ...)`: launches `quickshell`, agents, cliphist, etc. |
| `lua/settings.lua` | Input, general, dwindle, gestures, misc/debug settings. |
| `lua/animations.lua` | Bezier curves and animation definitions. |
| `lua/binds.lua` | Keybinds. Media/brightness keys dispatch `nibrasshell:*` globals handled by Quickshell. |
| `lua/rules.lua` | Window and workspace rules (`hl.window_rule(...)`). |
| `hypridle.conf` | Idle daemon config. `hyprlock` is intentionally disabled; Quickshell provides the lock screen. |
| `config/quickshell/` | Quickshell source, tracked in this repo and deployed to `~/.config/quickshell`. See nested `AGENTS.md`. |
| `config/` | Other dotfiles/templates: `config.fish`, alacritty, kitty, konsole, gtk-3.0/4.0, matugen, plasma-colors, easyeffects, kvantum-themes, gtk-themes, icons, `.fonts`. |
| `scripts/` | Root Bash/Python helpers (`battery.sh`, `convert_to_png.sh`, `save-debug.sh`, `playerctl.sh`, `wrapper.sh`, `convert_1080p.py`, ...). |
| `nibras_installer/` | Python installer: `main.py` menu, `modules/` (`installer.py`, `dependencies.py`, `i18n.py`, `user_config.py`, `utils.py`), `data/locales.json` (en/ar/cs). |
| `tests/` | Pytest tests for installer, i18n, dependencies, user config, utils. |
| `config/quickshell/tests/` | Python/JS tests for the shell UI and AI subsystem. |
| `config/quickshell/scripts/python/tests/` | Tests for XDG migration, XDG paths, M3 wrapper, overlay cleaner. |
| `docs/` | Static documentation/roadmap website (HTML/CSS/JS). |
| `wiki/` | Markdown documentation pages mirrored in the wiki/docs. |
| `archive/` | Old Hyprlang config backups. Excluded from linting; do not edit or wire in. |
| `.github/workflows/ci.yml` | GitHub Actions CI. Also issue/PR templates and Dependabot config. |
| `ruff.toml` | Ruff config: target Python 3.13, rules `E4,E9,F,I`, excludes `archive`, `**/graphify-out`, `**/__pycache__`. |
| `PLAN.md` | Historical CI hardening plan (Arabic); not a runtime file. |

## Runtime flow

1. The installer (`nibras_installer/main.py`) copies the repository to
   `~/.config/hypr` and copies `config/quickshell` to `~/.config/quickshell`.
   It also backs up/installs themes, icons, fonts, konsole/plasma colors, and
   other config folders.
2. Hyprland loads `hyprland.lua`; `lua/autostart.lua` launches `quickshell`.
3. `config/quickshell/shell.qml` starts the UI. Before using any data path,
   `config/App.qml` runs `scripts/python/migrate_xdg.py` to resolve the XDG
   path contract (`pathsReady`).
4. Quickshell calls Python scripts with the interpreter resolved in that
   contract, and Bash helpers from the shell scripts directory.
5. AI requests flow from QML `AiService` to the persistent Python backend
   `scripts/python/ai/service.py` over JSONL on stdin/stdout.
6. Hyprland keybinds in `lua/binds.lua` call Quickshell globals
   `nibrasshell:*`; the matching `GlobalShortcut` uses `appid: "nibrasshell"`.

## Data and XDG paths (important)

NibrasShell migrated user data from legacy paths to XDG locations:

| Data | XDG path (defaults) | Legacy path |
|---|---|---|
| Settings | `$XDG_CONFIG_HOME/nibrasshell/config.json` (`~/.config/nibrasshell/config.json`) | `~/.nibrasshell.json` |
| Theme | `$XDG_CONFIG_HOME/nibrasshell/theme.json` | `~/.cache/nibrasshell/theme.json` |
| User themes | `$XDG_CONFIG_HOME/nibrasshell/themes` | `~/.cache/nibrasshell/themes` |
| Todo | `$XDG_DATA_HOME/nibrasshell/todo.json` | `~/.cache/nibrasshell/todo.json` |
| Network DB | `$XDG_DATA_HOME/nibrasshell/network_usage/live_usage.sqlite` | under `~/.cache/nibrasshell` |
| Wallpapers / video / depth masks | `$XDG_DATA_HOME/nibrasshell/{wallpapers,video_wallpapers,depth_masks}` | under `~/.cache/nibrasshell` |
| System actions cache | `$XDG_CACHE_HOME/nibrasshell/system_actions.json` | `~/.cache/nibrasshell/system_actions.json` |
| Python venv | `$XDG_DATA_HOME/nibrasshell/venv/bin/python` | `~/.cache/nibrasshell/venv/bin/python` |

Rules:

- `config/quickshell/scripts/python/xdg_paths.py` is the stdlib-only source of
  truth for XDG resolution and atomic helpers. Do not add third-party imports.
- `config/quickshell/scripts/python/migrate_xdg.py` is a **copy-only**,
  one-shot migration. It never deletes or moves legacy files. It emits exactly
  one JSON contract line on stdout (`status`, `mode`, `errors`, `warnings`,
  `migrated`, `paths`, `legacyPaths`, `markerWritten`, `markerPath`) and writes
  diagnostics to stderr. Marker: `.xdg_migrated_v1`.
- When adding a path or file: update `xdg_paths.py`/`migrate_xdg.py`, the
  `App.qml` required keys/`_applyPathValues`, consumers, and the tests in
  `scripts/python/tests/test_migrate_xdg.py` and `test_xdg_paths.py`.
- Never hardcode `~/.cache/nibrasshell` or `~/.nibrasshell.json` in new QML or
  Python code; use the `App.*` path properties or `xdg_paths` helpers.
- `nibras_installer/modules/user_config.py` still writes the legacy
  `~/.nibrasshell.json`; this is intentionally preserved and handled by the
  migration. Do not assume it writes XDG config directly.

## Hyprland Lua conventions

- `hyprland.lua` only requires modules; add a new concern in its own `lua/*.lua`
  module and require it there (or extend an existing module).
- Lua API used includes `hl.config`, `hl.bind`, `hl.window_rule`, `hl.env`,
  `hl.monitor`, `hl.curve`, `hl.animation`, `hl.gesture`, `hl.exec_cmd`,
  `hl.dsp.*`, and `hl.on("hyprland.start", ...)`.
- `hl.on("hyprland.start")` runs once at session start, not on every reload.
- Bind options: description -> `{ description = "..." }`, locked ->
  `{ locked = true }`, mouse -> `{ mouse = true }`.
- Do not edit `archive/hyprlang-2026-09-16/` backups; `hyprland.lua` + `lua/`
  are the source of truth.
- Verify syntax: `luac5.4 -p hyprland.lua lua/*.lua`.
  Live verification: `hyprctl reload && hyprctl configerrors && hyprctl binds && hyprctl clients -j`.

## Installer and translations

- `nibras_installer/main.py` checks for root, prompts language (English,
  Arabic, Czech), and offers dependency install, local install, update
  Quickshell, uninstall, and user config creation.
- `modules/installer.py` backs up target config dirs to
  `~/.config/nibrasshell_backups/backup-<timestamp>`, copies the repo to
  `~/.config/hypr`, copies `config/quickshell` to `~/.config/quickshell`, and
  syncs themes/icons/fonts/colors. `update_quickshell()` requires `.git` in
  `PROJECT_ROOT`.
- UI strings live in `nibras_installer/data/locales.json` with `en`, `ar`,
  `cs` sections. Add keys to all three languages; `tests/test_i18n.py` checks
  key parity.

## Tests, lint, and CI

Run from the repository root. **Python test groups must be run separately**
because `config/quickshell/scripts/python/ai/config.py` shadows
`nibras_installer/config.py` if collected together:

```bash
pytest tests -q
pytest config/quickshell/tests -q
pytest config/quickshell/scripts/python/tests -q
node config/quickshell/tests/test_markdown.js

ruff check .

shellcheck scripts/*.sh config/quickshell/scripts/*.sh
fish --no-execute config/config.fish config/quickshell/run.fish

for f in hyprland.lua lua/*.lua; do luac5.4 -p "$f"; done
git ls-files -z '*.json' | xargs -0 -n1 sh -c 'python3 -m json.tool "$1" > /dev/null' _

# QML parse-only check (needs Qt 6 qmlformat; CI runs it in an Arch container):
git ls-files -z '*.qml' | xargs -0 -n1 qmlformat --ignore-settings > /dev/null
```

- CI (`.github/workflows/ci.yml`) triggers on pushes to `quickshell`,
  pull requests, and manual dispatch. Jobs: Python & JS tests, Ruff, Shell &
  Fish, Lua & JSON, QML syntax (Arch container with `qt6-declarative`),
  SonarCloud, and Cloudflare Workers build.
- CI installs these Python packages for the tests:
  `pytest==9.2.0`, `requests==2.34.2`, `openai==2.9.0`, `ollama==0.6.1`,
  `psutil==7.1.3`. Update the install line if tests start importing another
  top-level third-party module.
- Heavy runtime dependencies live in
  `config/quickshell/scripts/python/requirements-3.13.txt` and are expected in
  the app venv (`rembg[gpu]`, `pillow`, `psutil`, `google-generativeai`,
  `openai`, `requests`, `json_repair`, `ollama`, `PyQt6`).
- CI has no Wayland/Hyprland/Quickshell runtime; QML changes need manual
  verification inside a real session.

## Conventions and guardrails

- Default branch is `quickshell`.
- Do not edit backup/obsolete files: `*.qml__`, `*.backup`, `archive/`.
  Ignore generated/cache artifacts: `__pycache__`, `.pytest_cache`,
  `.ruff_cache`, `graphify-out/`, `.qmlls.ini`.
- Keep `config/quickshell/config/Defaults.js` and
  `config/quickshell/scripts/python/ai/config.py` AI fallback defaults in sync.
- Never log API keys, passwords, or secrets. Error handling in
  `scripts/python/ai/service.py` sanitizes secret values; tests assert no key
  leakage.
- Do not make the migration delete/move legacy data; it is copy-only by
  contract.
- Python targets 3.13. Scripts should work from any cwd and support `--help`;
  machine-readable output goes to stdout as JSON, diagnostics to stderr.
- Keep changes minimal and match surrounding style; comments/docs mix English
  and Arabic. Ruff format is not enforced (`ruff check` only checks
  `E4,E9,F,I`).
- `docs/` and `wiki/` may lag behind code; update them when user-facing
  behavior or configuration changes.
