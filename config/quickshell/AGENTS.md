# AGENTS.md — Quickshell (NibrasShell UI)

Scope: everything under `config/quickshell/` (the source copied by the
installer to `~/.config/quickshell`). Read the repository-root `AGENTS.md`
first for project-wide context (Hyprland, installer, XDG overview, CI). This
file is authoritative for files in this directory.

Paths below are relative to `config/quickshell/` unless they start with
`config/`/`scripts/` at the repository root.

## Entry point and runtime lifecycle

- Launch from a Hyprland session with `./run.fish` (runs
  `qs -p <this dir> --log-rules ...` and filters known harmless reload noise).
  Manual equivalent: `qs -p <path-to-this-dir>`.
- `shell.qml` (`ShellRoot`, `//@ pragma UseQApplication`,
  `pragma ComponentBehavior: Bound`) is the single root:
  - sets `Qt.uiLanguage = "ar"` at startup;
  - waits for `ThemeManager.initialThemeReady`, then a 1s timer activates
    `mainUiLoader` (asynchronous `Loader`), hiding `SplashScreen` shortly after;
  - creates per-screen instances via `Variants` over `Quickshell.screens`:
    `Desktop`, `SmartCapsule`, `Topbar`, `LeftBar`, `OverlayWindow`,
    `DimOverlay`, `BottomLauncher`, `Dock`;
  - creates single-instance windows/panels: `LeftWindowFull`, `Cheatsheet`,
    `PowerMenuWindow`, and lazily/async (`Component.incubateObject`) the
    Settings window and Notifications instance;
  - registers `IpcHandler` targets `LeftBar` (`toggleMenu`, `toggle*Menu`),
    `SmartCapsule` (`previewSystemAction`), `NibrasLock` (`lock`, `unlock`,
    `pamTest` — guarded by `LockService.testGate`);
  - reacts to Hyprland raw events (`openwindow`, `closewindow`, `movewindow`,
    `focusedmon`, `moveworkspacev2`, ...) by refreshing toplevels/monitors/
    workspaces.
- Global shortcuts use `GlobalShortcut { appid: "nibrasshell" }`
  (`config/NibrasShellShortcut.qml`), matching `nibrasshell:*` bindings in the
  repository-root `lua/binds.lua`.

## Directory map

| Path | Contents |
|---|---|
| `config/` | Core singletons and constants (see below). |
| `bars/` | `Topbar.qml`, `LeftBar.qml`, `ButtonGroup.qml`, `widgets/` (ActiveWindow, ClockWidget, Monitors, NetworkSpeedIndicator, Workspaces), `systemtray/`. Files ending `__` are backups. |
| `components/` | Reusable UI: `app_launcher/`, `eye_shapes/`, `monitors/`, `notifications/`, `settings/` (EditableField, FontPickerDialog, M3GroupBox, SettingsComboBox, SettingsHelperText, SettingSwitch, SliderWithLabel), `tab/`, `unified/`, and top-level components. |
| `windows/` | Panels/windows by feature: `leftwindow/` (menus: ai, base, clipboard, dashboard, monitoring, network, notifications, todo, weather, ...), `smart_capsule/` (`SmartCapsule.qml`, `logic/`, `ui/`), `settings/` (settings window, SidePanel, `components/`, `audio/`, `monitors/`), `bottomlauncher/`, `cheatsheet/`, `dock/`, `lock/`, `overlay/`, `poweroption/`, `processdetail/`. |
| `desktop/` | Per-screen desktop: `Desktop.qml`, `Wallpaper.qml`, `DesktopClock.qml`, `Widgets.qml`, `NotchShape.qml`. |
| `osd/` | OSD components (`Notifications.qml` live; `*.qml__` backups). |
| `themes/` | `ThemeManager.qml` (singleton), `BaseTheme.qml`, `variants/` (M3Dark/Light, Catppuccin, Dracula, Gruvbox, Nord, Oxocarbon, RosePine, Solarized, TokyoNight, ...), `modules/` (ThemeLoader, ThemeSerializer, WallpaperController, DepthEffectController, HyprlandBridge, SystemBridge, AiThemeAssistant). |
| `services/` | Singletons: `AiService`, `AiAnalysisService`, `Audio`, `Brightness`, `ClipboardService`, `IconService`, `LockService`, `MusicService`, `NetworkService`, `NotifManager`, `OverlayService`, `SystemService`, `TodoService`, `Weather`. Subpackages: `services/system/` (ActionResponses, BootAnalyzer, HardwareState, ResourceDiagnostics, ResourceMonitor), `services/analyzers/` (CooldownManager, DiagnosticsCollector, EventStore, SpikeDetector). |
| `utils/` | `Helper.qml`, `helpers.js`, `IconCache.js`, `LeftMenuStatus.qml`, `Markdown.js` (covered by Node tests). |
| `assets/` | Icons, audio, wallpapers. |
| `translations/` | `ar.ts` source and compiled `ar.qm`. |
| `scripts/python/` | All Python helpers (`ai/`, `network/`, `m3/`, system/theme scripts, `xdg_paths.py`, `migrate_xdg.py`, see below). |
| `scripts/*.sh` | `get_wallpapers.sh`, `internet.sh`, `temp.sh` (shellcheck-checked). |
| `tests/` | Python tests (`test_ai_service.py`, `test_ai_main_validation.py`, `test_system_action_prompt.py`) and `test_markdown.js`. |
| `scripts/python/tests/` | `test_migrate_xdg.py`, `test_xdg_paths.py`, `test_m3_matugen_wrapper.py`, `test_overlay_cleaner_xdg.py`. |

Local-only/ignored artifacts such as `graphify-out/`, `.qmlls.ini`,
`__pycache__/`, `.pytest_cache/`, `.ruff_cache/` may exist in a deployed copy;
do not rely on them or commit them.

## Core singletons and patterns

- QML imports use the `root:/` alias (e.g. `import "root:/config"`,
  `import "root:/themes"`). Singletons declare `pragma Singleton` and
  `Singleton { ... }`; the type name is the filename (`App`, `ConfigStore`,
  `ThemeManager`, `EventBus`, `NetworkService`, ...).
- **`config/App.qml`** — XDG path state (`pathsReady`, all path properties),
  ConfigStore instance and config aliases, asset paths, centralized script
  paths/commands (`scripts` object), command dispatch, Python model fetching.
- **`config/ConfigStore.qml`** — reactive settings object. Watches
  `config.json` with `FileView` (`watchChanges`, `atomicWrites`,
  `onFileChanged: reload()`), validates values against `Defaults.js`, merges
  changed keys with on-disk JSON, writes full JSON on `set`/`setMultiple`.
- **`config/Defaults.js`** — single source of truth for default settings and
  `isValid()` type checks. Keep AI fallback values in sync with
  `scripts/python/ai/config.py` (that file has an explicit sync comment).
- **`config/EventBus.qml` + `config/EventNames.js`** — global pub/sub. Always
  pass `owner` as the third argument: `EventBus.on(Events.X, cb, owner)` so
  destroyed objects are cleaned up; use constants from `EventNames.js`.
- **`config/ConstValues.js`** — menu indices, Smart Capsule priorities
  (`IDLE=0`, `HOVER=1`, `TRANSIENT=2`, `NOTIFICATION=3`, `WARNING=4`,
  `CRITICAL=5`), sources (`SRC_*`), `SILENT_AI_FAILURES`,
  `AI_SOURCE_KIND_MAP`/`aiSourceKind`, layout constants.
- **`config/CommandsRegistry.qml`** — launcher command registry/filtering.
- **`config/NibrasShellShortcut.qml`**, `config/AnimationConfig.qml`,
  `config/BottomLauncherState.qml`, and `config/nibras-lock` (PAM config:
  `auth required pam_unix.so`, used by `LockService`'s `PamContext`).

### Adding a setting (checklist)

1. Add the default value/type in `config/Defaults.js`.
2. Add the property in `config/ConfigStore.qml` initialized from
   `D.defaults`/`D.defaultFor`.
3. Add an alias in `config/App.qml` if UI/services use it (writes go through
   `App.updateConfig`/`ConfigStore.set`).
4. Add/adjust the control in `windows/settings/components/...`; for a new
   settings page wire it in `windows/settings/Main.qml` and `SidePanel.qml`.
5. If AI-related, mirror the fallback in `scripts/python/ai/config.py` and
   update/add tests.

### UI and theming conventions

- Always use `ThemeManager.selectedTheme.colors.*` and
  `dimensions.*` for colors/spacing/radii; do not hardcode themeable colors.
  Theme changes may update Hyprland dynamically through `HyprlandBridge`.
- `ThemeManager` exposes `selectedTheme`, wallpaper APIs/current wallpaper,
  M3 apply signals, Wallhaven/download operations, and theme preview state.
  User themes live in the XDG config `themes` directory.
- Use `Quickshell.Io` `Process` + `StdioCollector`/`SplitParser` for external
  commands; never block the UI thread. Parse JSON from stdout and log with
  `console.*` tags; send script diagnostics to stderr.
- Cross-component events: use `EventBus` + `EventNames.js` for global events,
  direct signals/properties for local communication.
- **Lock:** `services/LockService.qml` uses Quickshell `WlSessionLock` and
  `PamContext` with `config/nibras-lock`. PAM user comes from OS identity
  (`id -un`), never `App.username`. Never log passwords; `pamTest` IPC is only
  allowed when `LockService.testGate` is true.
- **Smart Capsule:** state/priority/source constants live in `ConstValues.js`;
  logic in `windows/smart_capsule/logic/` (`CapsuleCoordinator`,
  `CapsuleManager`, `CapsuleTester`, `EyeController`,
  `HoverResponseManager`), UI in `windows/smart_capsule/ui/`
  (`ExpandedCard.qml`, `IdleBar.qml`). Failures for
  `MusicService`/`music`/`weather`/`system` are intentionally silent
  (`SILENT_AI_FAILURES`).
- Spike detection pipeline: `services/analyzers/` (`SpikeDetector` ->
  `DiagnosticsCollector`/`EventStore`/`CooldownManager`) feeds system
  diagnostics/AI analysis in `services/system/` and `SystemService`.

## XDG paths and migration (critical)

- At startup `App.qml` runs `scripts/python/migrate_xdg.py` with
  `/usr/bin/env python3`, enforces a timeout, and validates a strict JSON
  contract before setting `pathsReady`. Consumers must guard on
  `App.pathsReady` / only use `App.*` paths afterward.
- Fields on `App`: `xdgConfigHome`, `xdgDataHome`, `xdgCacheHome`,
  `configFolderPath`, `dataFolderPath`, `cacheFolderPath`, `configFilePath`,
  `themeFilePath`, `userThemesFolderPath`, `todoFilePath`,
  `networkUsageDbPath`, `downloadedWallpapersPath`, `videoWallpapersDir`,
  `depthMasksPath`, `systemActionsCachePath`, `pythonPath`,
  `pythonPathSource`.
- Required contract keys (`paths` and `legacyPaths`):
  `configHome`, `dataHome`, `cacheHome`, `configDir`, `dataDir`, `cacheDir`,
  `configFile`, `themeFile`, `userThemesDir`, `todoFile`, `networkDbPath`,
  `downloadedWallpapersDir`, `videoWallpapersDir`, `depthMasksDir`,
  `systemActionsCacheFile`, `pythonPath`, `pythonPathSource`.
- To add a path/file, update all of:
  `scripts/python/xdg_paths.py` + `scripts/python/migrate_xdg.py`
  (`compute_paths`, manifest/rewrite rules), `config/App.qml`
  (`_requiredPathKeys`, `_applyPathValues`, properties), consumers, and tests
  in `scripts/python/tests/test_xdg_paths.py` / `test_migrate_xdg.py`.
- Migration is copy-only and atomic (temp + fsync + rename), marker
  `.xdg_migrated_v1`; it never deletes/moves legacy data. On contract/process
  failure, `App` falls back to `legacyPaths` and surfaces `pathsError`; do not
  "fix" migration failures by deleting legacy files.
- Python code that touches user data must import `xdg_paths` (stdlib-only) and
  accept explicit path arguments from `App.qml` command arrays
  (e.g. `--db-path`), not hardcode legacy paths.

## AI subsystem (QML + Python)

### QML side

- `services/AiService.qml` (singleton) exposes
  `sendRequest(request, callback, errorCallback, requestId, priority)`:
  - priorities: `0` low (background hover/system actions), `1` normal
    (weather/todo/boot), `2` high (music changes/spikes/direct actions);
  - priority queue, global cooldown (`requestCooldownMs`, 3s), per-requestId
    throttle (`requestThrottleMs`, 15s), dedupe by requestId;
  - persistent backend `Process` (`scripts/python/ai/service.py`) using JSONL
    on stdin/stdout, one in-flight request at a time, pending/outbox handling,
    backend-ready state;
  - `requestFailed(requestId, preset, errorMessage, details)` signal for
    Smart Capsule/System Guard.
- `services/AiAnalysisService.qml` coordinates higher-level analysis;
  `SystemService` boot/spike/action-response flows call AI through `AiService`.
  Preserve the request/response envelope and error callback contract when
  editing.

### Protocol

- Request line (stdin):
  `{"id": "...", "preset": "...", "message": "...", "message_key": null, "message_vars": {}}`
- Response line (stdout):
  `{"id": "...", "success": true, "response": {...}, "error": ""}` or
  `{"id": "...", "success": false, "response": null, "error": "...", "details": {...}}`
- `scripts/python/ai/service.py` owns the JSONL loop, config loading (cached
  by mtime/size, reloads on change), per-preset conversation history (reset
  when persona changes), timeout handling (`REQUEST_TIMEOUT_S = 600`),
  error classification (`timeout`, `connection`, `http`, `json`, `provider`),
  error sanitization/truncation (secrets replaced, never leak API keys), and
  emits no persistent error log. All diagnostics go to stderr.

### Python side (`scripts/python/ai/`)

- `config.py`:
  - `PRESETS` — per-preset request shape/JSON mode;
  - `PRESET_RUNTIME` — maps each preset to config fields
    (`key_field`, `model_field`, `persona_field`, optional
    `history_turns_field`, `history_key`), `resolve_preset_request(preset, app_config)`,
    `get_provider(args, system_instruction, temperature, json_mode)`;
  - `REQUEST_TIMEOUT_S = 600`; fallback defaults mirror `Defaults.js` (keep
    synced).
- `main.py` — `execute_request`, prompt assembly, JSON extraction/repair
  (`json_repair` optional), validation; `prompt.py` is a backward-compatible
  shim over `prompts/`.
- `prompts/` — task-specific prompts: `_base.py` (shared constants/rules:
  `PERSONA`, `LANGUAGE_RULE`, `NO_PREAMBLE`, `PACKAGE_MANAGERS`, icons, etc.),
  `weather.py`, `music.py`, `todo.py`, `system_analyst.py` (`SYSTEM_ANALYST_PROMPT`),
  `system_action.py` (`SYSTEM_ACTION_PROMPT`, `validate_system_action`),
  `spike_analyst.py`, `boot_solution.py`, `idle_capsule.py` (templates +
  `build_idle_user_message`), `color_palette.py`, `simple.py`, `_few_shots.py`;
  `prompts/__init__.py` re-exports everything. Add new prompts here and export
  them there.
- `providers`:
  - `base_provider.py` — `LLMProvider` ABC.
  - `local_provider.py` — OpenAI-compatible `/v1/chat/completions` via
    `requests`; base URL default `http://127.0.0.1:8080`; request timeout
    tuple `(10, timeout_s)`; sends `chat_template_kwargs.enable_thinking =
    False` to avoid wasting tokens on thinking.
  - `ollama_provider.py` — `ollama.Client`; host defaults to
    `https://ollama.com` when an API key is set, otherwise
    `http://127.0.0.1:11434`.
  - `gemini_provider.py` — `google.generativeai`.
  - `openai_provider.py` — `openai.OpenAI`; also used for `deepseek` with
    `base_url = https://api.deepseek.com` when unset.
  - `openrouter_provider.py` — OpenAI-compatible; retries only when a 400
    explicitly blames `response_format`/`json_object`/structured output.
  - Dispatch in `get_provider`: `local`, `ollama`, `gemini`, `openrouter`,
    `deepseek`, otherwise fallback `OpenAIProvider`.
- `tools/boot_analyzer.py` collects boot/log data; `list-gemini.py` lists
  Gemini models for settings.
- Tests: `tests/test_ai_service.py`, `tests/test_ai_main_validation.py`,
  `tests/test_system_action_prompt.py`. Mock provider clients; do not hit the
  network. CI installs `requests`, `openai`, `ollama` (and `psutil` for other
  tests). Add tests when changing presets, protocol, validation, or
  providers.
- Secrets: API keys come from `config.json`; never log them. Sanitization and
  secret-redaction behavior is tested; keep it intact.

## Python scripts conventions

- Two environments:
  1. System/CI Python (stdlib + test deps only; tests install
     `pytest`, `requests`, `openai`, `ollama`, `psutil`).
  2. App venv at `$XDG_DATA_HOME/nibrasshell/venv/bin/python` with heavy
     deps pinned in `scripts/python/requirements-3.13.txt`
     (`rembg[gpu]`, `pillow`, `psutil`, `google-generativeai`, `openai`,
     `requests`, `json_repair`, `ollama`, `PyQt6`).
  QML executes scripts with `App.pythonPath` from the XDG contract; if it is
  empty, paths are not ready and scripts/daemon should not run.
- `xdg_paths.py` must stay stdlib-only (it runs before any venv exists).
- Every CLI script should:
  - work from any working directory (tests run from `/tmp` with neutral
    `HOME`/XDG env);
  - support `--help` (smoke-tested for `network/live_usage.py`,
    `network/data_usage.py`, `overlay_cache_images_cleaner.py`);
  - print machine-readable JSON to stdout and diagnostics to stderr;
  - accept explicit paths from `App.qml` command arrays rather than assuming
    locations.
- Script groups: monitoring/system (`battery_info.py`, `system_monitor.py`,
  `system_diagnostics.py`, `disk_usage.py`), themes
  (`m3/dynamic-m3.py` + `m3/plasma_color.py`, `list_*_themes.py`,
  `apply_konsole_profile_open_sessions.py`, `resolve_theme_icons.py`,
  `scan_wallpapers.py`), wallpaper depth/cleanup
  (`create_depth_image_rembg.py`, `create_depth_image_opencv.py`,
  `overlay_cache_images_cleaner.py`), network (`network/list_wifi.py`,
  `connect_wifi.py`, `data_usage.py`, `live_usage.py` with `--db-path`),
  clipboard (`get_clipboard.py`), XDG (`xdg_paths.py`, `migrate_xdg.py`), AI
  (`ai/`).
- Register new scripts' path/command in `config/App.qml`'s `scripts` object
  and call them through `App.scripts.*` instead of spawning ad-hoc commands.

## Shell and Fish

- `run.fish` launches `qs -p <dir> --log-rules ...` and filters known harmless
  reload warnings (QProcess destroyed, dbus/notifications/SNI warnings). Keep
  filters narrow.
- `scripts/*.sh` must pass `shellcheck` (quote variables, handle exit codes
  correctly, no masking with pipelines).
- `config.fish` (repo root `config/config.fish`) and `run.fish` must pass
  `fish --no-execute`.

## Translations

- Qt strings use `qsTr(...)`; translation source is `translations/ar.ts` and
  compiled binary is `translations/ar.qm` (both tracked). `shell.qml` sets
  `Qt.uiLanguage = "ar"`.
- Do not hand-edit the binary `.qm`; update `.ts` and regenerate with
  `lrelease` if translations change. Some QML text is Arabic inline; match
  surrounding style.

## Tests and validation

Run from the repository root:

```bash
# Targeted Quickshell tests
pytest config/quickshell/tests -q
pytest config/quickshell/scripts/python/tests -q
node config/quickshell/tests/test_markdown.js

# Lint / syntax
ruff check .
shellcheck scripts/*.sh config/quickshell/scripts/*.sh
fish --no-execute config/config.fish config/quickshell/run.fish
for f in hyprland.lua lua/*.lua; do luac5.4 -p "$f"; done
git ls-files -z '*.json' | xargs -0 -n1 sh -c 'python3 -m json.tool "$1" > /dev/null' _
git ls-files -z '*.qml' | xargs -0 -n1 qmlformat --ignore-settings > /dev/null
```

- `qmlformat --ignore-settings` checks QML syntax/parse only (requires Qt 6;
  CI runs it in an Arch container with `qt6-declarative`). It does not validate
  property types, imports, or Quickshell APIs; verify runtime behavior manually
  with `./run.fish` inside Hyprland.
- Tests run without Hyprland/Wayland/Quickshell runtime.
- Python tests must be invoked per directory (root `pytest tests -q` separately
  from the two Quickshell test dirs) because of the `config.py` module name
  collision between `nibras_installer` and `scripts/python/ai`.
- Ruff config: repository-root `ruff.toml`, target `py313`, rules
  `E4,E9,F,I`, excludes `archive`, `**/graphify-out`, `**/__pycache__`. Avoid
  format-only churn.

## Pitfalls and do-nots

- Do not edit backup/dead files: `*.qml__`, `*.backup` (not loaded by
  Quickshell), or repository-root `archive/`.
- Do not edit generated/ignored artifacts (`__pycache__`, `.pytest_cache`,
  `.ruff_cache`, `graphify-out/`, `.qmlls.ini`).
- Do not read/write config or data paths before `App.pathsReady`; do not bypass
  the XDG contract with hardcoded legacy paths or delete legacy data.
- Keep `config/Defaults.js` and `scripts/python/ai/config.py` defaults in sync;
  `ConfigStore` validates types against `Defaults.js` and ignores unknown or
  mistyped keys (with a warning).
- `EventBus` listeners must pass an `owner` for QML objects so stale listeners
  are dropped after object destruction.
- `ConfigStore` writes the full JSON using on-disk data plus changed keys;
  external edits are picked up via `FileView` watching.
- Never log API keys, passwords, or secrets; error details are intentionally
  sanitized and tested for non-leakage.
- Keep singletons with `pragma Singleton`; avoid renaming QML files without
  updating all `root:/` imports and singleton references.
- Keep the persistent AI daemon protocol compatible between `AiService.qml`
  and `ai/service.py`; update tests with any envelope/protocol change.
