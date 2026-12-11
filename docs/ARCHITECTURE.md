# Architecture

[Back to the plan](../PLAN.md)

## 1. Parts

```
┌──────────────────── Phone: HUD app (Flutter) ────────────────────┐
│  Screen renderer: draws a screen's grid, one widget per cell      │
│  Widgets: Clock, Machine switcher, Weather, Music, Process list … │
│  Connection layer: discovery, pairing, USB, selected machine      │
│  Layout store: the layout document + cached data                  │
└──────┬──────────────────────────────────────────┬─────────────────┘
       │ USB: adb reverse → 127.0.0.1:47801       │ Wi-Fi: https://<pc-ip>:47801
┌──────▼──────────────────────────┐   ┌───────────▼─────────────────┐
│ HUD agent (Python): Desktop     │   │ HUD agent: Laptop           │
│  • data providers               │   │  (same program)             │
│  • layout store (layout.json)   │   │                             │
│  • screen editor (web page)     │   │                             │
│  • tray icon                    │   │                             │
└─────────────────────────────────┘   └─────────────────────────────┘
        ▲
        │ http://127.0.0.1:47803/   (editor, browser on the same computer only)
   You, designing screens
```

- **Agent**: one Python program, the same on both computers. Reads data, keeps the layout document, answers the
  phone, serves the editor, sits in the tray.
- **Screen editor**: a web page served by the agent, opened from the tray (*Settings…*). Since 2026-12-11 it is a set-up and settings page only (pairing, phone
  options, weather, games, Discord, diagnostics); changing the screens is switched off (`LAYOUT_EDITING` in
  `editor.js`, ROADMAP backlog). Reachable **only from
  the computer itself** ([AGENT.md §4](AGENT.md#4-editor-security)). It edits the whole layout: shared screens and
  every machine's own screens.
- **Phone app**: draws the shared screens plus the selected machine's screens and updates live when the layout
  changes. Weather and the clock work with no computer on.
- **Layout document**: one JSON document held by both agents and the phone; sections are synced by revision
  ([CONNECTION.md §6](CONNECTION.md#6-layout-sync)).

## 2. Agent (Python 3.13)

| Need | Package |
|---|---|
| Web server, JSON API, the editor's files | `starlette`, `uvicorn` (not FastAPI: its import alone added ~12 MB RAM, mostly API-documentation models HUD never serves; dropped in phase 1) |
| Live updates (server-sent events) | Starlette's `StreamingResponse` (no extra package; `sse-starlette` dropped in phase 1) |
| Outgoing HTTP (LibreHardwareMonitor, city search) | built-in `urllib` (not `httpx`: less memory; changed in phase 2) |
| CPU, RAM, disks, network, battery, ending processes | `psutil` |
| The process list (all processes in one call, like Task Manager) | built-in `ctypes`: `NtQuerySystemInformation` (`providers/winproc.py`) |
| GPU load and memory on any GPU (Windows counters) | `pywin32` (`win32pdh`) |
| NVIDIA temperature, power, fan, VRAM | `nvidia-ml-py` (only if an NVIDIA GPU is found) |
| CPU, motherboard and drive temperatures | LibreHardwareMonitor's web server (optional) |
| Now playing and media controls | `winrt-Windows.Media.Control`, `winrt-Windows.Foundation`, `winrt-Windows.Storage.Streams` |
| Master volume and mute | `pycaw`, `comtypes` |
| Tray icon, pairing code, menu | `pystray`, `Pillow` |
| Validating layouts and every request body | `pydantic` |
| HTTPS certificate (self-signed, pinned by the phone) | `cryptography` |
| Wi-Fi discovery | built-in `socket` |
| USB tunnel | built-in `subprocess` running `adb` (the copy next to `HUD.exe` first, then `PATH`) |
| Tests | `pytest` (dev only) |
| Building `HUD.exe` | `pyinstaller`, `nuitka` as fallback (dev only) |

**Threads:** `pystray` owns the main thread (Windows needs this for the tray icon); `uvicorn` runs in a second
thread with its own asyncio loop; providers, discovery and USB watching are tasks in that loop.

**Running:** from source while developing (`.venv`, `pythonw -m hud`); everywhere else the packaged `HUD.exe`
([SETUP.md](SETUP.md)).

**Files on each computer:**

| Path | Contents |
|---|---|
| `%APPDATA%\HUD\settings.json` | Agent id, machine name, paired phones (key hashes), options |
| `%APPDATA%\HUD\layout.json` (+ `.bak`) | The layout document |
| `%APPDATA%\HUD\tls\` | The agent's certificate and private key (current user only) |
| `%LOCALAPPDATA%\HUD\hud.log` | Log, rotated at 1 MB |
| `%LOCALAPPDATA%\HUD\app\` | The installed `HUD.exe` folder |

## 3. Screen editor (web page)

| Need | Choice |
|---|---|
| Drag and resize on a grid | **GridStack.js** 14.1.1 (MIT), copied into `agent/hud/editor/vendor/gridstack/` with its licence and hashes (`VERSION`), no build step |
| Everything else | Plain HTML, CSS and JavaScript, no framework |
| Widget previews | Drawn by `editor.js` with sample data, simpler for small sizes (like the phone's size classes) |
| Widget settings forms | Generated from the widget registry |

**Editor layout:**

```
┌──────────────────────────────────────────────────────────────────────┐
│ HUD editor        Editing: [Shared screens ▾ | Desktop | Laptop]  Save│
├───────────────┬───────────────────────────────┬──────────────────────┤
│ Screens       │   [Portrait | Landscape]      │ Widget settings      │
│  Home         │   ┌─────────────┐             │  Clock               │
│  Processes    │   │  phone frame │            │  ☑ 24-hour           │
│  ▸ machine    │   │  with grid   │            │  ☑ Seconds           │
│    screens    │   │              │            │  Date format …       │
│ + Add screen  │   └─────────────┘             │                      │
│ Widgets       │                               │                      │
│  Time ▸ Clock │                               │                      │
│  Media ▸ Music│                               │                      │
│  …            │                               │                      │
├───────────────┴───────────────────────────────┴──────────────────────┤
│ Weather location · Phone options · Export / Import · Diagnostics      │
└──────────────────────────────────────────────────────────────────────┘
```

## 4. Phone app (Flutter)

| Need | Package |
|---|---|
| Swiping screens | built-in `PageView` |
| Grid layout | built-in `Stack` + `Positioned`, computed from the grid |
| Responsive widgets | built-in `LayoutBuilder` + `FittedBox` |
| Portrait and landscape | built-in `OrientationBuilder`, `SystemChrome.setPreferredOrientations` |
| HTTP and the event stream | `http` |
| Weather | Open-Meteo forecast API (no key) |
| Wi-Fi discovery | built-in `dart:io` `RawDatagramSocket` |
| Certificate pin | `crypto` (SHA-256), Dart `HttpClient` with an empty trust store |
| Stored keys | AES-GCM with an Android Keystore key, in `MainActivity.kt` (no plugin) |
| Settings | a small JSON file in the app's folder (`prefs.dart`) |
| Layout document and caches | JSON files in the app's folder (path from `MainActivity.kt`) |
| Keep the screen on | `FLAG_KEEP_SCREEN_ON` in `MainActivity.kt` |
| Night dim | the window's brightness, set in `MainActivity.kt` |
| Screen off in the dark | the light sensor and a device-admin screen lock, in `DarkOff.kt`; countdown in `data/dark_off.dart` |
| Line charts, core bars | built-in `CustomPainter` (`widgets/common.dart`) |
| State | built-in `ChangeNotifier`, one per topic |

The only native code is `MainActivity.kt` (and `DarkOff.kt` for screen off in the dark): it keeps the screen on, gives Dart the app's folder (channel
`hud/platform`), and later takes a `WifiManager.MulticastLock`
([CONNECTION.md §2](CONNECTION.md#2-finding-computers-on-wi-fi)). Phase 4 replaced `shared_preferences`,
`path_provider` and `wakelock_plus` with these few lines: together they added 0.7 MB to the APK (a JNI library, Android
DataStore) for three strings, one folder path and one window flag.

## 5. Project layout

```
hud/
├── CLAUDE.md                        notes for Claude
├── PLAN.md                          overview, decisions, risks
├── README.md                        (phase 8)
├── docs/                            the detailed plan
├── shared/
│   └── widgets.json                 the widget registry
├── agent/                           Python
│   ├── requirements.txt
│   ├── requirements-dev.txt
│   ├── hud.spec                     PyInstaller recipe (icon from the tray drawing, editor + widgets.json as data)
│   ├── hud_main.py                  HUD.exe's entry script
│   ├── hud/
│   │   ├── __main__.py              start-up: tray on the main thread, server in a thread
│   │   ├── server.py                Starlette app, routes, request guard
│   │   ├── auth.py                  pairing window, codes, keys, lockout, rate limits
│   │   ├── tls.py                   certificate creation, fingerprint
│   │   ├── editor_server.py         the 127.0.0.1:47803 listener and its checks
│   │   ├── topics.py                subscriptions, server-sent events
│   │   ├── layout/
│   │   │   ├── model.py             pydantic models of the layout document
│   │   │   ├── store.py             load, validate, save, backup, revisions
│   │   │   ├── sync.py              merging sections by revision
│   │   │   └── defaults.py          Home, Processes, this machine's Resources
│   │   ├── providers/
│   │   │   ├── system.py            cpu, memory, disks, network, battery, system
│   │   │   ├── gpu.py               Windows counters (all GPUs)
│   │   │   ├── nvidia.py            NVML extras
│   │   │   ├── temps.py             LibreHardwareMonitor reader
│   │   │   ├── processes.py         list, group, end, protected names
│   │   │   ├── winproc.py           all processes in one system call (ctypes)
│   │   │   ├── pdh.py               Windows performance counter query
│   │   │   ├── media.py             now playing + controls (winrt)
│   │   │   ├── volume.py            master volume (pycaw)
│   │   │   ├── discord.py           Discord voice through Discord's local RPC pipe
│   │   │   ├── game.py              the game in front, if any (ctypes, Game Bar's list)
│   │   │   ├── rtss.py              FPS from RivaTuner's shared memory (read-only)
│   │   │   └── capabilities.py      drives, sensors, GPU kind, battery (for the editor)
│   │   ├── discovery.py             UDP beacon and probe answers
│   │   ├── usb.py                   adb track-devices + adb reverse (bundled adb first; tied to HUD by a job)
│   │   ├── tray.py                  icon, Settings…, Pair a phone…, quit
│   │   ├── window.py                opens the editor in an Edge app window (else the default browser)
│   │   ├── settings.py
│   │   ├── pool.py                  the 2-thread pool for blocking calls
│   │   ├── diagnostics.py           HUD's own CPU, RAM, threads
│   │   └── editor/                  index.html, editor.css, editor.js, vendor/gridstack/
│   └── tests/
├── app/                             Flutter
│   ├── pubspec.yaml
│   ├── assets/widgets.json          copied from shared/ by the build
│   ├── lib/
│   │   ├── main.dart                start, full screen, rotation, pause when hidden
│   │   ├── platform.dart, prefs.dart  app folder (from MainActivity.kt), the phone's own settings
│   │   ├── frame_stats.dart         profile builds only: frame times to logcat (HUDSTAT)
│   │   ├── connection/              agent_client.dart (pinned HTTPS + event stream), link.dart (find, connect,
│   │   │                            sync, stream, reconnect), finder.dart (beacons, probes), secrets.dart (paired
│   │   │                            computers, sealed)
│   │   ├── layout/                  layout_store.dart (cache, merge, shared + machine screens), layout_sync.dart,
│   │   │                            widget_registry.dart, size_class.dart
│   │   ├── data/                    topics.dart (patches, 60-point histories), weather.dart, home_mode.dart (Full
│   │   │                            Clock / Now Playing), phone_status.dart (the phone's battery), dark_off.dart (screen
│   │   │                            off in the dark: the countdown)
│   │   ├── widgets/gaming.dart      Home's Gaming panel (the Resources cards)
│   │   ├── widgets/voice.dart       Home's Discord voice panel
│   │   ├── widgets/                 common.dart (look: colours, glass card, pills, charts), registry.dart, clock,
│   │   │                            now_playing, switcher, weather_tile, music, process_list, resources (CPU,
│   │   │                            Memory, GPU, Temperatures, Disks, Network, Battery)
│   │   └── ui/                      hud_page.dart (PageView), screen_view.dart (grid, glows), top_bar.dart,
│   │                                settings_page.dart, pair_page.dart
│   ├── assets/fonts/                Inter and JetBrains Mono, subset (SIL OFL, licences next to them)
│   ├── test/                        layout_test.dart (merge rules as the agent, size classes, patches)
│   └── android/app/src/main/kotlin/.../MainActivity.kt   keep screen on, app folder, MulticastLock, sealed keys
│       └── DarkOff.kt               screen off in the dark: device-admin lock, light checks while off, wake-up
└── scripts/
    ├── setup-dev.ps1                laptop: .venv + pip install
    ├── build-agent.ps1              HUD.exe + bundled adb → dist/HUD-<version>.zip
    ├── make_icons.py                the icon: Android launcher sizes, editor/tray/HUD.exe icon.png
    ├── bench-agent.ps1              5-minute load test against the PERFORMANCE budgets
    ├── install-agent.ps1            shipped in the zip
    ├── uninstall-agent.ps1          shipped in the zip
    └── build-app.ps1                copies widgets.json, arm64 release APK, size check; -Install
```
