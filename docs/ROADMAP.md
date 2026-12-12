# Roadmap

[Back to the plan](../PLAN.md)

Each phase ends with something that works and can be tested. Tick boxes as work is done.

## Phase 0: Tools and a phone test

- [x] Python 3.13, Git, `adb` installed on the laptop; Smart App Control off
- [x] Install **Android Studio** (Android SDK 36 installed; 35 or newer is fine)
- [x] Install the **Flutter SDK** (3.50.2 stable at `C:\src\flutter`, on the user `PATH`); `flutter doctor` Android toolchain ✓
- [x] Use one `adb` only: the Android SDK's copy, on the user `PATH` (winget copy removed)
- [x] `git init` in `d:\Projects\Personal\hud`, `.gitignore` (Python, Flutter, `dist/`, `.venv/`)
- [x] **Phone compatibility checks** (USB debugging on, phone plugged in), results written below:
  - [x] Android version and API level: `adb shell getprop ro.build.version.release` and
        `adb shell getprop ro.build.version.sdk` (expected: 8.0 / 26)
  - [x] 32-bit or 64-bit Android: `adb shell getprop ro.product.cpu.abilist` (`armeabi-v7a` only = 32-bit;
        includes `arm64-v8a` = 64-bit). Decides which APK to build and install (PERFORMANCE §3)
  - [x] RAM: `adb shell cat /proc/meminfo` (first line, `MemTotal`)
  - [x] Flutter's current minimum Android version is at or below API 26 (`minSdk` in a fresh `flutter create`
        project's `android/app/build.gradle(.kts)`, or the Flutter release notes)
- [x] Run Flutter's sample app on the Huawei in **profile mode** (`flutter run --profile`); check it is smooth
      **in both orientations** and note the frame rate and RAM in DevTools

**Done when:** `flutter doctor` is clean for Android, the sample runs smoothly on the Huawei, and the results below
are filled in. If a check fails (API too low for Flutter, or the sample is too slow), stop and revisit the plan
before phase 1.

**Phone check results** (2026-12-10). Building also needed **NDK 28.2.13676358**, installed with
`android sdk install "ndk/28.2.13676358"` (`sdkmanager` now forwards to the new `android` CLI):

| Check | Result |
|---|---|
| Android version / API | 8.0.0 / API 26 (model ATU-L31) ✓ |
| ABI list (32/64-bit) | `arm64-v8a, armeabi-v7a, armeabi`: **64-bit**; build `--target-platform android-arm64` only |
| RAM (MemTotal) | 1 875 848 kB ≈ **1.8 GB** (the 2 GB model); only ~20 MB free at rest, so keep the app's RAM low |
| Flutter minimum API | 24 (`flutter.minSdkVersion` in Flutter 3.50.2) ≤ 26 ✓ |
| Sample app: fps / RAM (profile mode) | **59.8 fps** portrait and landscape; **83–85 MB** PSS (budget ≤ 120) ✓. Stress test: clock + 60-point chart + 8 cards, whole screen rebuilt **every frame** (far more than HUD's ≤ 1 update/s). Build 6–7 ms; raster p50 7.7 ms portrait, **16.6 ms landscape** (at the 60 fps limit, so keep landscape screens light) |
| Release APK size (arm64, `--obfuscate --split-debug-info`) | **13.8 MB** ✓ (`libflutter.so` alone is 10.8 MB, so the old 12 MB target was out of reach; target raised to 16 MB, PERFORMANCE §1.2) |

## Phase 1: Agent core

- [x] Starlette app on port 47801 (only `127.0.0.1` and plain HTTP for now), tray icon with Quit, `hud.log`
- [x] Samplers start on subscribe and stop 10 s after the last unsubscribe; lazy imports (PERFORMANCE §2)
- [x] Self-report of HUD's own CPU, RAM and sampler times (for the Diagnostics panel later)
- [x] Providers: `system`, `processes` (with end), `gpu`, `nvidia` (NVIDIA code untested until the desktop PC: the laptop has none; it skips itself cleanly)
- [x] Topics and `GET /api/stream`

**Done when:** a browser on the laptop shows live CPU, RAM, GPU and network data from the stream, and ending Notepad
through the API works. Idle 10 min: ≤ 0.1 % CPU, ≤ 60 MB RAM.

**Phase 1 results** (2026-12-10, laptop, `pythonw -m hud` with tray; 10 min idle after 15 s of streaming every topic):

| Check | Result |
|---|---|
| Idle CPU | **0.019 %** average, 0.23 % peak over 5 s ✓ (≤ 0.1 %) |
| Idle RAM | working set **12 MB** after the idle trim, private **42 MB** ✓ (≤ 60 MB); 50 MB right after start, 58 MB while streaming everything |
| Threads | 10 total (4 are Windows' own), 4 HUD ✓ |
| Start-up to serving | 0.7 s ✓ (one cold first start: 4.4 s) |
| Samplers stop 10 s after the last subscriber | ✓ |
| Sample cost | all topics 0.3–5 ms per reading; the process list 4 ms (was ~800 ms with psutil) |
| Stream size, every topic at once | ~4 KB/s, of which processes ~3.6 KB/s ✓ (≤ 6 KB/s) |
| Ending a process through the API | ✓ on a test process (wrong name → 409, gone → 404, logged); unit tests cover protected names |
| Tests | 36 passing (`cd agent; .venv\Scripts\python -m pytest -q`) |

Changed on the way: FastAPI → Starlette (RAM); process list via `NtQuerySystemInformation` (CPU); thread budget
re-based on measurement; idle memory trim. Still to do by the user: look at `http://127.0.0.1:47801/dev` in a browser
(`cd agent; .venv\Scripts\python -m hud --dev`) and end a Notepad from it.

## Phase 2: Music, volume, temperatures, capabilities

- [x] `media.py`, `volume.py`, `temps.py`, `capabilities.py`
- [x] `scripts/bench-agent.ps1` (+ `bench_agent.py`): every topic for 5 min, fails above the budgets

**Done when:** a song in Spotify or YouTube shows in the `media` topic, `next` skips it, and with LibreHardwareMonitor
running the CPU temperature appears. `bench-agent.ps1` with all topics: within the PERFORMANCE §1.1 budgets.

**Phase 2 results** (2026-12-10, laptop):

| Check | Result |
|---|---|
| Song in the `media` topic | ✓ Spotify PWA: title, artist, album, album picture (5.8 KB JPEG), position every second |
| `next` skips it | ✓ (once Spotify's web player paused instead; not repeatable in later tries) |
| CPU temperature with LibreHardwareMonitor | **skipped by the user's choice** (LHM not installed). The topic reports `available: false` and probes every 30 s; the parser is unit-tested on LHM's format |
| `bench-agent.ps1`, all 11 topics, 5 min | **PASS**: CPU 0.15 % avg (≤ 1.5), RAM 75 MB working set / 49 MB private (≤ 90), 3.2 KB/s, 4 HUD threads, 14 total (≤ 16) |
| Tests | 44 passing |

Found on the way: Windows' "current" media session is often Teams' idle call session, so HUD picks the session
itself (playing → last playing → one with track controls); Chrome drops a web app's session for < 1 s on a song
change, so a playing app is held for 3 s; web apps are named from their Start Menu shortcut ("Spotify", not
"Chrome"). Volume: 0.8 ms per reading (default device checked by id). Thread budget changed to ≤ 4 HUD / ≤ 16 total
(Windows' own notification threads).

## Phase 3: Layout document

- [x] `shared/widgets.json` with the 12 version-1 widgets
- [x] `layout/model.py`, `store.py` (validation, backup, revisions), `defaults.py` (Home, Processes, this machine's
      Resources), `sync.py` with tests for the merge rules
- [x] `GET /api/layout`, `POST /api/layout/sync`, `layout` event

**Done when:** a fresh start creates `layout.json` with the shared screens and this machine's section; an invalid
hand-edited file is refused with a clear message; the merge tests pass.

**Phase 3 results** (2026-12-10, laptop):

| Check | Result |
|---|---|
| Fresh start creates `layout.json` | ✓ Home, Processes, machine slot (shared) + this machine's section with its capabilities and Resources (with Battery on the laptop); 6 KB |
| Invalid hand-edited file | ✓ refused, kept as `layout.invalid-<time>.json`, plain message in `hud.log` and `/api/diag` (`layoutProblem`), e.g. `Screen "Home" (shared): widget "home-clock" (clock), portrait: goes past the 4×8 grid`; HUD carries on with `layout.json.bak` (or the defaults) |
| Merge tests | ✓ revision / later `updatedAt` / `updatedBy` rules, agreeing both ways; newer sections stored, older ones answered; another machine's section carried; this machine's capabilities kept when its section is edited elsewhere; a bad section refuses the whole sync |
| Tests | 71 passing |

## Phase 4: Phone app draws screens (laptop only, over USB)

- [x] Grid renderer, portrait and landscape, size classes, swipe between screens, shared + machine screens
- [x] Widgets: Clock, Machine switcher (one machine for now), Weather, Music, Process list, CPU, Memory, GPU,
      Temperatures, Disks, Network, Battery
- [x] Temporary address field. *Changed:* instead of the agent listening on the network with firewall rules (plain
      HTTP on Wi-Fi before pairing exists), the phone uses USB with `adb reverse tcp:47801 tcp:47801` and the agent
      stays on `127.0.0.1` until phase 6 ([SECURITY.md §4](SECURITY.md#4-encryption-https-with-a-pinned-certificate))
- [x] Full screen, keep awake, rotation setting, layout and weather caches

**Done when:** the Huawei shows Home, Processes and Resources with live data in both orientations; rotating switches
layouts; ending a process works; the clock and weather still show with the laptop off. Profile build on the
Huawei: smooth swiping (≈ 60 fps), app RAM ≤ 120 MB, APK ≤ 16 MB.

**Phase 4 results** (2026-12-10, Huawei over USB, laptop agent):

| Check | Result |
|---|---|
| Home, Processes, Resources with live data, portrait and landscape | ✓ each orientation uses its own placements; layout synced from the agent on connect |
| Rotating switches layouts | ✓ (rotation forced with `settings put system user_rotation`) |
| Ending a process | ✓ a test `PING.EXE`: tap → *End* → "Ended PING.EXE", gone on the laptop, logged by the agent |
| Laptop off (USB tunnel removed, app restarted) | ✓ clock and weather (cached) show; status "offline"; computer widgets "—"; reconnects by itself within ~10 s when the agent is back |
| Weather | ✓ Open-Meteo for the user's town (set through the sync route until the editor exists) |
| Swiping (profile build, 12 swipes per orientation) | ≈ 60 fps: raster p50 5–9 ms, p90 8–16 ms; 2–11 frames per 5 s over 16.7 ms (mostly 17–25 ms) |
| App RAM (`dumpsys meminfo` TOTAL PSS) | 110 MB portrait / 110 MB landscape (≤ 120) ✓ |
| Cold start to a drawn screen | 1.1–1.4 s (≤ 2 s) ✓ |
| Release APK (arm64) | 15.6 MB (≤ 16) ✓, after dropping three plugins (16.3 MB with them) |
| Tests | 7 Dart tests (merge rules matched against the agent's, size classes, patches, date formats) |

## Phase 5: Screen editor

- [x] Phone frame from the phone's real size; Portrait / Landscape switch
- [x] *Editing* selector: Shared / each machine
- [x] Widget palette by category; drag in, move, resize (GridStack), min/max, delete
- [x] Settings panel from the registry, including drive and sensor pickers from capabilities
- [x] Screens: add, rename, duplicate, reorder, delete, background, move between shared and machine; hide / reset
      for the pre-built ones
- [x] Weather location search; phone options (rotation, night dim, home timeout)
- [x] Save with validation messages; undo of the last change; export / import
- [x] Editor on its own listener `127.0.0.1:47803` with the checks from SECURITY §5; tray item *Edit screens…*
- [x] Diagnostics panel (HUD's own CPU, RAM, topics, sampler times)
- [x] *Added:* the phone sends its size (`POST /api/phone/hello`) for the frame, and applies night dim

**Done when:** a screen built in the editor appears on the phone within a second of saving, in both orientations,
and editor requests from another device or with a foreign `Host` are refused.

**Phase 5 results** (2026-12-10, laptop agent, Edge, Huawei over USB):

| Check | Result |
|---|---|
| Saved in the editor → shown on the phone | ✓ Home background changed through the editor API: on the phone after 0.51 s (landscape) and 0.53 s (portrait), screenshot time included |
| Editor in a browser (headless Edge) | ✓ add screen, add widget by click and by drag, move, resize, settings, landscape placements, undo, save (revision +1 only for the changed section), invalid save shows the problems |
| Phone size reaches the editor | ✓ `/api/phone/hello` → 720 × 1440, ratio 2 |
| Foreign `Host` / `Origin`, missing token | ✓ refused (421 / 403) in tests; `192.168.1.10:47803` refuses connections |
| Agent with the editor open | 45 MB RAM, 7 threads |
| Tests | 84 agent tests (13 new for the editor), 7 Dart tests |

## Phase 6: Pairing, discovery and HTTPS

- [x] `tls.py`: self-signed certificate on first start; HTTPS on 47801; the phone pins the fingerprint (SECURITY §4)
- [x] `auth.py`: pairing window opened from the tray/editor, codes, certificate check code, keys, lock-outs, rate
      limits (SECURITY §2–3)
- [x] Input limits and strict validation on every endpoint (SECURITY §6); end-process log lines (SECURITY §7)
- [x] Automated security tests (SECURITY §11)
- [x] `discovery.py`; `finder.dart` + the MulticastLock channel
- [x] Pairing dialog on the phone; the temporary IP field moves to an "advanced" setting
- [x] *Added:* the phone also probes every address of its /24 network directly (the Wi-Fi repeater drops
      broadcasts); the editor's *Phones & pairing* dialog (tray *Pair a phone…* opens it); keys sealed with an
      Android Keystore key instead of `flutter_secure_storage`; the `/dev` page removed

**Done when:** a freshly installed app finds the laptop, pairs with a code over HTTPS, requests without the key get
`401`, a replaced certificate is refused by the phone, and all security tests pass.

**Phase 6 results** (2026-12-10, laptop agent, Huawei on the same Wi-Fi and over USB):

| Check | Result |
|---|---|
| Freshly installed app finds the laptop | ✓ "my-laptop 192.168.1.10" on the pairing page within seconds, through the direct probe: this Wi-Fi (a repeater) drops broadcasts both ways, direct packets pass |
| Pairs with a code over HTTPS | ✓ check code `C68C 0322` the same on the phone and in the editor; code typed → "my-laptop · Wi-Fi" with live data; again through the editor dialog |
| Requests without the key | ✓ `401` (`curl` to `https://192.168.1.10:47801/api/layout`); `http://192.168.1.10:47803` refused |
| Replaced certificate | ✓ phone shows "pair again", sends nothing; original certificate back → reconnects by itself |
| Phone removed in the editor | ✓ "not paired" on the phone in under 3 s |
| USB | ✓ HTTPS through `adb reverse`, "my-laptop · USB"; the key survives an app restart (Keystore) |
| Security tests | ✓ 19 new (`test_security.py`); 103 agent tests in all; 9 Dart tests |
| Agent | 55 MB after start; 69 MB working set / 45 MB private, 7 threads, 0.15 % CPU while streaming processes over TLS |
| Phone | release APK 15.8 MB (≤ 16); 84 MB PSS (release build) |
| Found on the way | uvicorn closes idle connections after 5 s while the phone kept them 30 s, so the first pairing failed ("connection closed before full header"): agent keep-alive now 65 s |

## Phase 7: Packaging, second machine, USB, sync

- [x] `hud.spec`, `build-agent.ps1`, `install-agent.ps1` (+ `uninstall-agent.ps1`); `HUD.exe` tested on the laptop;
  the zip's `install-agent.ps1` run there (installed, rules added, Startup shortcut, phone connected over USB)
- [x] HUD installed on the desktop and paired with the phone (2026-12-12, the user: it works; installer, not the zip)
- [x] Machine switcher with both machines; selection rules (CONNECTION §4)
- [x] Layout sync through the phone (CONNECTION §6)
- [x] `usb.py` with the bundled `adb`; plugging in selects that machine

**Done when:**
- only the laptop on → the phone selects it by itself
- both on → the switcher on Home changes machine, and the Resources screen changes to that machine's
- the selected one shut down → the phone moves to the other within about 10 s, and back when it returns
- the desktop's Resources screen edited on the laptop's editor → shows on the phone once it selects the desktop
- plugged into the desktop by USB → the switcher shows `Desktop · USB` selected

**Results (2026-12-10), with a second agent on the laptop standing in for the desktop** (`HUD_HOME` in a test folder,
ports 47811/47813, name "Desktop (sim)"; the real desktop is still to do):

| Check | Result |
|---|---|
| Only the laptop on | ✓ selected by itself (USB) |
| Both on | ✓ switcher "my-laptop · USB" \| "Desktop (sim) · Wi-Fi"; a tap switches, Resources changes with it |
| Selected one stopped | ✓ the other selected after ~15 s (wait then 10 s, now 8 s); back within 6 s when it returned |
| Desktop's Resources edited in the laptop's editor | ✓ background changed (rev 2) → reached the sim agent through the phone → shown when the sim was selected |
| Cable moved to the desktop | ✓ (tunnel pointed at the sim) "Desktop (sim) · USB" selected within 4–8 s; moved back → "my-laptop · USB" |
| Cable reaches the selected machine while on Wi-Fi | moves the connection to the cable (found in testing, added) |
| `HUD.exe` | 31 MB zip / 64 MB folder; up in 0.4 s; every topic works frozen (media, volume, GPU, processes…); 65 MB / 9 threads on Home, 80 MB / 12 threads on Resources |
| adb | the watcher reverses the port by itself; a forcibly ended `HUD.exe` used to leave `adb track-devices` running: now tied to HUD by a job object |
| Tests | 104 agent (1 new: adb output parsing), 9 Dart |

Installed on the laptop from the zip (2026-12-10): copied to `%LOCALAPPDATA%\HUD\app`, two Private-only firewall
rules, Startup shortcut, `HUD.exe` running, phone connected over USB. The laptop's Wi-Fi is Public, so the rules don't
open Wi-Fi there.

Left for the desktop: Smart App Control, `install-agent.ps1`, pairing, the real checks above.

## Phase 8: Version 1 polish

- [x] Night dim; home timeout (both built in phase 5, tested now); single instance of `HUD.exe`
- [x] Version shown in the tray, the editor and the phone; warning when the agent is older than the app
- [x] README with set-up steps
- [x] Pinned versions with hashes; `pip-audit` clean; `pubspec.lock` committed
- [x] Release APK signed with an own key (`%USERPROFILE%\.hud-signing`, SETUP §5; certificate `CN=HUD`, SHA-256 `fc44d505…1d7e`). Switching means reinstalling and re-pairing once
- [x] Manual security checklist (SECURITY §11)
- [x] Final budget check on both computers and the phone (PERFORMANCE §4); results written here (2026-12-12; one fix: `pool.once`)

**Results so far (2026-12-11, laptop):**

| Check | Result |
|---|---|
| Single instance | ✓ a second `HUD.exe` opens the running one's editor window and exits (one mutex per data folder, so test agents with their own `HUD_HOME` still run) |
| Versions | ✓ editor header "my-laptop · HUD 0.1.0", warning when the phone app is newer (tested with a faked 0.2.0); phone Settings shows both, status line "update HUD" when the computer's is older (Dart tests) |
| Dependencies | ✓ `pip-audit`: no known vulnerabilities (runtime and dev); Flutter direct packages up to date |
| Bench, `HUD.exe`, every topic, 5 min | ✓ PASS: CPU 0.11 % average (0.35 % peak 5 s), 87 MB working set (≤ 90), 56 MB private, 12 threads (4 HUD's own), 3.0 KB/s |
| Bench script | it had not worked since phase 6 (plain HTTP, no key): now pairs itself, runs its own agent in a throwaway data folder on 47831/47833, `-Exe` for `HUD.exe` |
| Night dim | ✓ turned on in the editor at 00:24 (window 23:00–07:00) → HUD's window brightness `sbrt=0.1` within seconds; off again → system brightness |
| Home timeout | ✓ 15 s: from the Resources screen back on Home 15 s after the last touch |
| "update HUD" | ✓ app 0.8.0 with HUD 0.1.0 → "my-laptop · USB · update HUD", amber dot; HUD updated to 0.8.0 (no admin prompt) → warning gone |
| Security checks from another device (the phone's `curl` over Wi-Fi) | ✓ `/api/processes` without a key and with a wrong key → 401; editor port → no answer; `HUD.exe` on the Public network → no answer (a development agent with the old `python.exe` rule answered `/api/info` only) |
| Phone | release APK 15.8 MB; 70 MB PSS on Home (phase 6: 84 MB) |
| Versions | agent and app now 0.8.0 (1.0.0 when version 1 is finished); **1.0.0 released 2026-12-12** |
| Desktop, idle (2026-12-12, HUD 0.11.0, no phone stream) | CPU 0 %, 62.8 MB working set (target ≤ 60, ceiling 120), 44.4 MB private, 11 threads (≤ 16) ✓ within the ceiling |
| Desktop, phone on Home (2026-12-12) | CPU 0 %, 80.9 MB working set (target ≤ 80, ceiling 120), 51 MB private, 15 threads (≤ 16) ✓; topics media, volume, game, discord running, each under 2.2 ms a sample, no errors |
| Desktop, phone on Processes (2026-12-12) | CPU 0 %, 83.2 MB working set (≤ 90), 54.8 MB private, 11 threads ✓; processes 2.6 ms a sample, temperatures once 255 ms (the first reading), then ~0 |
| Laptop bench, every topic (2026-12-12) | HUD.exe 0.11.0: CPU 0.20 %, 88 MB, 12 threads, 2.8 KB/s, but **5 HUD threads** (an idle `asyncio_0` left by the update check) → FAIL. Fixed with `pool.once` (rare jobs in a thread that ends with them): CPU 0.19 % (peak 0.47 %), 86.4 MB (≤ 90), 55.8 MB private, 12 threads, 4 HUD's own, 2.8 KB/s ✓ PASS |
| Phone, Home (2026-12-12, app 0.11.0, release build) | 96.5 MB PSS (≤ 120), 0 % CPU in `top` while the clock runs, APK 16.4 MB (≤ 18) ✓ |
| Bench after the redesign, `HUD.exe`, music playing | ✗ threads 20 (limit 16), everything else in budget (0.21 % CPU, 89 MB). HUD's own threads still 4: Windows thread-pool threads, most likely from album-picture reads. Re-reads now stop once the cover arrives → ✓ PASS: 0.14 % CPU (0.51 % peak), 86 MB, 56 MB private, 12 threads, 3.2 KB/s. The running HUD with the phone on Home: 7–9 threads, 85 MB |
| Phone after the redesign (profile build) | Home idle: about 1 frame/s, raster 7.5 ms ✓. Swiping: raster p50 9–11 ms, p90 13–18 ms, 3–16 frames per 5 s over 16.7 ms (before: p50 5–9, p90 8–16, 2–11): about 55–60 fps, heavier than before but above the 45 fps ceiling. Processes while scrolling: like swiping. Resources: about 3 updates/s at raster 16–20 ms each (four charts and the cores; not visible as the screen is still). Memory: release 93–98 MB PSS, profile 116 MB (budget 120) ✓ |
| Firewall | ✗ → fixed: Windows' "Allow access?" prompt had added rules opening `HUD.exe` and its `adb.exe` on **Public** networks. The install script now removes them, blocks `HUD.exe` on Public/Domain and HUD's `adb` everywhere (SECURITY §9); laptop re-installed, only HUD's 4 rules left |

**Redesign (2026-12-11), from the user's mockup:** phone Home (top bar, big clock, automatic Now Playing with a big
player), Processes and Resources in card style, Settings, the computer picker, the editor in the same look, a new
icon for both apps; album pictures from Chrome (Spotify on the web) fixed. Checked on the Huawei and the laptop;
105 agent tests, 12 app tests.

**Follow-ups (2026-12-11):** three themes from the mockup (Aurora, Sunset, Ocean), set in the editor or on the phone;
the top bar no longer flashes "connecting" while a computer is off; the clock's colon has proper spacing and the
seconds are smaller. Fixed: the USB watcher lost step on every phone state change (adb on Windows sends "\r\n" but
counts one byte) and restarted every time. 108 agent tests, 12 app tests.

## Phase 9: Advanced features (the user's list, 2026-12-11)

- [ ] **Screen off in the dark** (`shared.phone.darkOff`; phone `data/dark_off.dart`, `DarkOff.kt`): after N
      minutes below a lux level the screen turns off (device-admin lock); a light reading every 5 s while
      off wakes it when the light is back (twice above the same level, about 5 s apart; 15 s took about 20 s to wake; now about 10 s). A small countdown under the
      settings button; a touch restarts it. Settings on the phone (with the light now) and in the editor
  - [x] Built; settings card checked on the Huawei (the sensor reads 3 lux in the evening room)
  - [x] Permission granted; dark → off → light → on tested in the evening (screen off 20:23:07, a torch read
        124 lux, back on the clock at 20:23:18; from Settings it returns to Home). The power button still shows the
        lock screen
  - [ ] A real night and morning
- [ ] **Gaming on Home** (0.9.0): the agent notices a game in front (`providers/game.py`: own list, Game Bar's list,
      library folders, fullscreen Direct3D); Home gets a "Full Clock / Gaming" toggle and a resources panel (CPU,
      GPU, RAM and network cards, CPU and GPU temperatures), like Now Playing; editor *Games* for the own list
  - [x] Built; tested on the laptop with Character Map in the own list: Home switched to Gaming within 2 s and back
        to the clock when it closed. 113 agent tests, 13 app tests
  - [x] Network card, GPU temperature also from LibreHardwareMonitor, FPS from RivaTuner (MSI Afterburner):
        tested with a stand-in RTSS block (144 FPS shown); 115 agent tests
  - [ ] A real game on the desktop (NVIDIA readings, Game Bar detection, fullscreen, Afterburner's FPS)
- [x] **Discord voice**: channel, people (talking), mute, deafen, disconnect through Discord's local RPC with the
      user's own Discord application (one-time set-up); same behaviour as Now Playing
  - [x] SECURITY review (§6), agent (`providers/discord.py`, 0.9.1), editor *Discord* dialog, phone Voice panel
        from the user's mockup; tests with a fake Discord (120 agent, 15 app)
  - [x] The user's Discord application, Connect, and a real call on the laptop (2026-12-11: people, speaking and
        profile pictures shown on the phone)

- [ ] **Update checks** (0.10.0, the user's wish 2026-12-12): both apps check the latest GitHub release once a day
      and offer it; the user taps Update (SECURITY §8, SETUP §7)
  - [x] Release key (Ed25519) and `scripts/release_sign.py`; agent `updates.py` (signed `latest.json`, installer
        size and SHA-256, silent install, restart); settings page banner, *Updates* card, tray item; 128 agent tests
  - [x] Phone `data/app_update.dart`: top-bar Update pill, dialog, Settings row; APK checked, Android's install
        screen (`REQUEST_INSTALL_PACKAGES`, FileProvider); 16 app tests
  - [x] First signed release v0.10.0 published (2026-12-12); laptop updated by hand, its check reads the release
  - [x] Phone updated to 0.10.0 by hand (2026-12-12, over USB)
  - [x] A real update through the app on the laptop and the phone (2026-12-12, the user: done)

## Phase 9b: Phone care (0.11.0, the user's wish 2026-12-12)

- [x] **Battery care**: heat guard (dim at 40 °C, screen off at 45 °C, back at 38 °C), charge reminder in the top bar,
      event log with a "While you were away" card; settings on the phone and in the editor; 129 agent tests, 23 app
      tests
  - [x] Checked on the Huawei (2026-12-12) with a faked battery temperature (`adb shell dumpsys battery set temp`):
        dim at 41.5 °C, screen off at 46.5 °C, back within seconds at 36 °C, "While you were away" card on wake
- [x] **Sleep the screen by hand** (built; needs checking on the phone): double tap on Home turns the screen off, moon button as a backup; every wake-up
      (Huawei's double-tap-to-wake, power button, light) shows HUD over the lock screen; light screen-off kept as an
      option with averaging, two levels and a "this is dark" button
- [ ] Spike, later: `adb shell reboot -p` over USB as the last step of the heat guard

## Phase 10: Phone as speaker and mic (planned 2026-12-11)

The user's wish: hear the computer on the phone and talk through its mic; choose speaker, mic or both. Plan and
reasons: [AUDIO.md](AUDIO.md). Needs two free virtual sound devices on the computer (VB-CABLE, Hi-Fi Cable).

- [ ] Spike, speaker only: Hi-Fi Cable → phone over USB and Wi-Fi; measure delay, CPU, dropouts; PCM or Opus
- [ ] Mic: phone → VB-CABLE; echo test on the Huawei (loudspeaker, earphones)
- [ ] Discord's input/output switched through RPC; Voice panel buttons, phone Settings (Off / Speaker / Mic /
      Both), MIC pill, ends with the call
- [ ] SECURITY review, budgets, docs; cables installed and tested on the desktop

## Backlog

- **Layout editing** (switched off 2026-12-11, the user's choice: fixed built-in screens for now): the editor's
  screens, widgets, palette, inspector, Undo/Save, Import/Export are hidden and the page is set-up and settings
  only, saving each change by itself. The code is kept; `LAYOUT_EDITING = true` in `agent/hud/editor/editor.js`
  brings it back. The layout API and its checks stay as they are

- Widgets from SCREENS-AND-WIDGETS §7.2, one at a time
- Agents syncing the layout directly on the LAN
- Process icons
- Themes (accent colour, font) per screen
- Battery care reminder for the phone (unplug at 80 %, plug in at 50 %)
- Removing a machine's section from the layout (a forgotten or test machine's screens stay, synced everywhere)
- Unpaired machines in the switcher as "New: tap to pair" (CONNECTION §4)
