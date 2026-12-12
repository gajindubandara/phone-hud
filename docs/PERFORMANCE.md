# Performance budgets

[Back to the plan](../PLAN.md)

HUD runs all day on two computers and an old phone, so it has hard limits. Each phase checks them (§4); a change that
breaks a budget is fixed before moving on.

## 1. Budgets

### 1.1 Agent (each computer)

| Measure | Idle (no phone connected) | Phone connected, normal screen | Phone on the Processes screen | Hard ceiling |
|---|---|---|---|---|
| CPU (average, % of the whole CPU) | ≤ 0.1 % | ≤ 0.5 % | ≤ 1.5 % | 3 % |
| RAM (working set) | ≤ 60 MB | ≤ 80 MB | ≤ 90 MB | 120 MB |
| Threads (HUD's own / total) | ≤ 4 / ≤ 16 | ≤ 4 / ≤ 16 | ≤ 4 / ≤ 16 | — |
| Network to the phone | 0 | ≤ 2 KB/s | ≤ 6 KB/s | — |
| Disk writes | only on save / log lines | same | same | — |
| Start-up to tray icon | ≤ 3 s | | | 5 s |

Threads: HUD's own (Python) threads are the strict limit: the main/tray thread, the server thread and the
2-thread pool. The total also counts threads Windows creates by itself: 4 in any Python process (measured on a bare
`python.exe`), plus thread-pool threads that deliver media (WinRT) and volume (COM) notifications; with every topic
running the total was 14. Changed on 2026-12-10 after measuring: "≤ 6 total" → "≤ 4 / ≤ 10" (phase 1) → "≤ 4 / ≤ 16"
(phase 2).

USB adds two processes outside these numbers: `adb track-devices` (a child of HUD: 1 thread, ~2 MB private, no CPU
while nothing is plugged in or out; a job object ends it with HUD, even when HUD is ended forcibly) and the adb
server it starts if none runs (16 MB working set, 4 MB private, 12 threads, measured 2026-12-10). The server is
shared with Android Studio and other tools and stays up after HUD quits, as adb servers do. `"usb": false` in
settings.json turns both off.

Packaged `HUD.exe` (phase 7, laptop): both listeners up 0.4 s after start; 65 MB working set / 45 MB private /
9 threads with the phone on Home, 80 MB / 52 MB / 12 threads on the Resources screen (the source agent: 69 MB). That
is at the 80 MB target; phase 8's budget check looks at it again.

| Size | Target | Ceiling |
|---|---|---|
| Zip download | ≤ 45 MB | 70 MB |
| Installed folder | ≤ 90 MB | 130 MB |

### 1.2 Phone app (Huawei Y6 Prime 2018)

| Measure | Target | Ceiling |
|---|---|---|
| APK size (one ABI) | ≤ 16 MB (raised from 12 MB on 2026-12-10: an almost empty app is already 13.8 MB, 10.8 MB of it the Flutter engine. Size is the least important budget; CPU and RAM come first). 16.2 MB since the redesign (2026-12-11: fonts about 0.5 MB), accepted as size matters least | 18 MB |
| RAM (app total) | ≤ 120 MB | 180 MB |
| Swiping between screens | 60 fps, no dropped frames visible | 45 fps |
| Widget updates | ≤ 1 per second per widget | — |
| Cold start to a drawn screen (cached layout) | ≤ 2 s | 3 s |
| Background work with the screen off | none, except a light reading every 5 s while "screen off in the dark" has turned the screen off (2026-12-11, the user's feature; 15 s woke too slowly): a system alarm wakes the phone for half a second of sensor readings and it sleeps again; no network, no Flutter. Off the charger Android stretches the alarm (Doze) | that reading |

### 1.3 Editor

Costs nothing while closed: its listener runs in the agent's existing event loop (no extra threads), and its few
files are read once and served from memory. While open: a normal web page; the agent's budgets above still hold
(phase 5: agent 45 MB RAM, 7 threads with the editor open and the Diagnostics dialog polling).

## 2. How the agent stays light

| Technique | Detail |
|---|---|
| **HTTPS without extra cost** | The certificate is read with the standard `ssl` module; `cryptography` is imported only on the one start that makes it. Idle connections are kept 65 s (the phone keeps them 30 s), so polling requests skip new TLS handshakes. Phase 6: 55 MB right after start, 69 MB / 45 MB private / 7 threads / 0.15 % CPU while the phone streams the process list over TLS |
| **Discovery in the event loop** | The UDP beacon (every 3 s, one ~90-byte packet per network) and probe answers run on an asyncio datagram endpoint: no thread. The phone listens only while on screen |
| **Nothing runs without a subscriber** | Each topic's sampler starts when the first phone subscribes and stops 10 s after the last one leaves. With no phone connected, only the discovery beacon (one small UDP packet every 3 s) and the tray run. |
| **One sampler per topic** | Several subscribers share one reading; never one loop per phone. |
| **Discord voice** | The `discord` topic runs with Home on screen: one thread with the pipe, a `PeekNamedPipe` every 150 ms (no data: one cheap call), events only on change; without Discord or a set-up, one look every 10 s. Profile pictures: 64 px, fetched once per person and kept (40 at most in memory, about 3–8 KB each). |
| **Update check** | One small HTTPS request a day (first a minute after start), in a thread that ends with it (`pool.once`; `asyncio.to_thread` kept an idle fifth thread, found by the bench on 2026-12-12); `cryptography` loaded only for that check. The installer is downloaded only after the user taps Update. Phone: the same, a day apart, nothing while the screen is off |
| **Cheap game check** | The `game` topic (Home only, every 2 s) reads the foreground window's process and one Windows state call: about 0.1–0.6 ms, no new threads. Game Bar's list is read once every 10 min. The CPU, GPU, RAM, network and temperature topics run only while Gaming is on screen. FPS reads a few bytes of RivaTuner's shared memory per reading (no copy of the block). |
| **Event-driven where possible** | Media and volume use Windows events (`winrt` session events, Core Audio callbacks), not polling. USB uses `adb track-devices` (a blocking stream), not repeated `adb devices`. |
| **Reuse handles** | One `win32pdh` query opened once and refreshed; NVML initialised once, only on NVIDIA machines; `psutil.Process` objects cached between process-list refreshes. |
| **Cheap process list** | One `NtQuerySystemInformation` call returns every process (pid, name, CPU time, private working set) in ~4 ms. psutil was measured at ~800 ms per list (it falls back to a full scan for each process it may not open), so it is used only to end processes. Sent as compact arrays; names only when they change. |
| **Small messages** | Only changed values per event; numbers rounded (1 decimal); keys short in stream events; album pictures sent once per song, by id, resized to ≤ 300 px. |
| **One event loop** | All providers are asyncio tasks in uvicorn's loop; blocking Windows calls go to a small thread pool (max 2). |
| **No heavy imports at start** | `nvidia-ml-py`, `winrt` and `pycaw` imported only when their topic first starts. |
| **Quiet logging** | INFO level, rotated at 1 MB, no per-sample lines. |
| **Trim when idle** | When the last topic stops: free the process-list buffers, `gc.collect()`, and one `SetProcessWorkingSetSize(-1, -1)` so Windows takes back unused pages. Once per idle transition, no cost while idle. |
| **No layout validation on hot paths** | `pydantic` runs only when a layout is saved or synced. |

**Packaging size** (`hud.spec`):

- Exclude what isn't used: `tkinter`, `unittest`, `pydoc`, `test`, `lib2to3`, `email` extras, Pillow image plugins
  except PNG/JPEG/ICO.
- No UPX compression (it makes antivirus false alarms much more likely).
- Report the folder size after every build; fail the build script above the ceiling.

## 3. How the phone stays smooth

| Technique | Detail |
|---|---|
| **Build only what's visible** | `PageView` builds the current screen and its neighbours only; screens further away are disposed. |
| **Subscribe only for the screen on display** | Swiping changes the topic list (with a 1 s delay, so fast swiping doesn't churn). |
| **Repaint only what changed** | Each widget in its own `RepaintBoundary`; data in small `ValueNotifier`s so a CPU update repaints only the CPU widget. |
| **Cheap drawing** | No blur, no shadows, no opacity animations; solid colours; `const` widgets; charts limited to 60 points and drawn with `CustomPainter`, which repaints straight from its history without rebuilding widgets (no `fl_chart`). |
| **Neighbours built ahead** | `PageView(allowImplicitScrolling: true)` builds the next and previous screen before a swipe reaches them, so a swipe never builds a screen mid-animation. Their topics stay unsubscribed until they are on display. |
| **The redesigned look (2026-12-11)** | Glass cards without blur (a blur filter is redrawn every frame on the phone's GPU); the glows are two radial gradients painted once in their own layer; no always-running animations (equalizer, pings, shimmer); no shadow on the clock (it changes every second). The editor uses Windows' fonts, not bundled ones: the agent keeps editor files in memory. |
| **Few packages** | Only `http` and Material. Settings, the app folder and keep-screen-on are a few lines in `prefs.dart` / `MainActivity.kt` instead of three plugins (less code loaded at start, 0.7 MB smaller APK). |
| **Images at display size** | Album pictures decoded with `cacheWidth` matching the widget size. |
| **Clock** | Repaints once a second, only the text. |
| **Pause when hidden** | When the app is paused or the screen is off: close the stream, stop the 5 s checks of other machines, release the MulticastLock. |
| **Small APK** | `flutter build apk --release --split-per-abi --obfuscate --split-debug-info=…`; install only the APK for the phone's ABI; no unused packages; Material icons tree-shaken (default in release). |

**The phone's ABI:** many budget Huawei phones run 32-bit Android even on a 64-bit chip. Check once with
`adb shell getprop ro.product.cpu.abilist` and install the matching APK (`armeabi-v7a` or `arm64-v8a`).

## 4. Measuring

| What | How | When |
|---|---|---|
| Agent CPU and RAM | Built-in self-report: the editor's *Diagnostics* panel shows HUD's own CPU %, RAM, threads, active topics and the time each sampler takes (`psutil.Process()` on itself) | Every phase from 1 |
| Agent under load | `scripts/bench-agent.ps1`: subscribes to all topics for 5 minutes, records average and peak CPU/RAM, fails above the budgets | Phases 2, 4, 7, 8 |
| Agent idle | Leave it running 10 minutes with no phone; check Task Manager / Diagnostics | Phases 1, 7 |
| Package size | Printed by `build-agent.ps1` and `build-app.ps1` | Every build |
| Phone frame rate and memory | `flutter run --profile` + DevTools (performance overlay, memory tab) on the Huawei | Phases 4, 5, 7, 8 |
| Phone APK size | `flutter build apk --analyze-size` | Phase 4, 8 |

Results are written into [ROADMAP.md](ROADMAP.md) next to the phase, so later changes can be compared.
