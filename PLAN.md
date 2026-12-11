# HUD: project plan

HUD (heads-up display) turns an old Android phone into a desk panel for two Windows computers. You design its
screens on the computer: add widgets, drag them, resize them. The phone shows them in portrait or landscape, with
live data from the machine you pick on its home screen. It connects over Wi-Fi or USB, by itself.

- **Phone app:** Flutter (Dart)
- **Desktop agent and screen editor:** Python 3.13 (the editor is a web page the agent serves on the computer)

Status: phases 0–6 done; phase 7 (packaging, second machine, USB) built and tested on the laptop, the desktop still
to install. Last updated 2026-12-10. Current progress: [docs/ROADMAP.md](docs/ROADMAP.md).

## Documents

| Document | Contents |
|---|---|
| [CLAUDE.md](CLAUDE.md) | Working notes: status, environment, reference project, how to work |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Parts, technology, packages, project folder layout |
| [docs/SCREENS-AND-WIDGETS.md](docs/SCREENS-AND-WIDGETS.md) | Screens, grid, orientations, shared and per-machine screens, machine switcher, layout file, widgets, registry |
| [docs/AGENT.md](docs/AGENT.md) | Agent API, topics, editor security, data sources |
| [docs/CONNECTION.md](docs/CONNECTION.md) | Discovery, USB, choosing the machine, pairing, layout sync |
| [docs/PERFORMANCE.md](docs/PERFORMANCE.md) | CPU, RAM, size and frame-rate budgets; how they are met and measured |
| [docs/SECURITY.md](docs/SECURITY.md) | Threats, pairing, keys, HTTPS, editor protection, checks |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Build phases and backlog |
| [docs/USER-MANUAL.md](docs/USER-MANUAL.md) | For users: installing, pairing, using the phone, settings, Discord set-up, problems |
| [docs/AUDIO.md](docs/AUDIO.md) | Plan: the phone as the computer's speaker and mic (phase 10) |
| [docs/SETUP.md](docs/SETUP.md) | Requirements, packaging, installing, phone set-up |
| [docs/PHONEBOX-REFERENCE.md](docs/PHONEBOX-REFERENCE.md) | Where the reference project solved the same problems |

**Reference directory:** `d:\Projects\Personal\phonebox` (PhoneBox, MIT licence): read for ideas, never modified.

---

## 1. Goals

| # | Goal |
|---|---|
| G1 | **Several screens**, swiped on the phone, each built from **widgets** |
| G2 | A **screen editor on the computer**: add, remove, move and **resize** widgets; add, rename, reorder and delete screens; change each widget's settings |
| G3 | **Responsive widgets**: each one adapts its content to the size it is given |
| G4 | The phone works in **portrait and landscape**; each screen has a layout for both |
| G5 | **Shared screens** (the same on both machines, e.g. Home, Processes) and **per-machine screens** (e.g. a Resources screen for the desktop and a different one for the laptop) |
| G6 | A **machine switcher on the Home screen**, next to the clock, **shown only when both computers are on**, to pick which one the phone shows; with one on, the phone uses it by itself |
| G7 | Pre-built **Processes** and **Resources** screens, ready on first start, editable and resettable |
| G8 | Connects by itself to the selected computer, or to whichever is on; over **Wi-Fi** or **USB** |
| G9 | **Secure**: only a paired phone sees data or ends processes; traffic encrypted; the editor unreachable from the network |
| G11 | **Light**: tiny CPU and RAM use on the computers, small downloads, smooth on the old phone ([budgets](docs/PERFORMANCE.md)) |
| G10 | **Easy to extend**: a new widget is a registry entry, one Flutter file, one editor preview and, if needed, one Python provider |

### Out of scope for version 1

- macOS or Linux agents; iPhone
- Access from outside the home network
- Plugins written by other people; a themes marketplace
- Editing screens on the phone itself (the phone shows them; editing is on the computer)

## 2. The hardware

| Device | Details | What it means |
|---|---|---|
| Phone | Huawei Y6 Prime 2018, Android 8.0 (EMUI 8), Snapdragon 425, 2 GB RAM (1.8 GB usable), 64-bit Android, 5.7" IPS LCD 720 × 1440 (18:9) | `minSdk 26`. Low-end: keep animations and charts light, test early. LCD: no burn-in protection needed. EMUI closes background apps: allow HUD in battery settings. |
| Desktop PC | Windows, NVIDIA GPU | GPU temperature, power, fan and VRAM through NVML |
| Laptop | Windows, Intel GPU | GPU load and memory from Windows' counters; temperatures only through LibreHardwareMonitor |

## 3. The idea in one picture

```
                 Phone (Flutter)
   ┌─────────────────────────────────────────────┐
   │ Home:  12:45:07   Wed 10 December            │
   │        [● Desktop]  [● Laptop]   ← switcher, only when both are on
   │        ☀ 28°  ▶ Song – Artist               │
   │ swipe → Processes (shared)                   │
   │ swipe → Resources (this machine's own layout)│
   └───────────────┬───────────────┬──────────────┘
          Wi-Fi/USB│               │Wi-Fi/USB
   ┌───────────────▼───┐   ┌───────▼───────────┐
   │ HUD agent: Desktop │   │ HUD agent: Laptop │
   │ data + editor      │   │ data + editor     │
   └────────────────────┘   └───────────────────┘
```

Details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## 4. Decisions made

| Decision | Choice | Detail |
|---|---|---|
| Name | HUD | — |
| Computers | Desktop PC (Windows, NVIDIA) and laptop (Windows, Intel) | — |
| Desktop agent | Python 3.13, Starlette + uvicorn + psutil, tray icon (FastAPI dropped 2026-12-10: +12 MB RAM for unused API docs) | ARCHITECTURE |
| Agent delivery | `HUD.exe` (PyInstaller `--onedir`, Nuitka as fallback) in a zip with an install script; no Python needed on the target; `adb` bundled | SETUP |
| Phone app | Flutter, Android 8+ (`minSdk 26`), portrait and landscape | ARCHITECTURE |
| Screen editor | Web page served by the agent, only reachable from the computer itself; GridStack.js. Opens in its own window (Edge app mode: no address bar, own taskbar entry; costs HUD nothing; 2026-12-11), else a browser tab | AGENT |
| Grid | 4 × 8 cells portrait, 8 × 4 landscape; separate placement per orientation | SCREENS-AND-WIDGETS |
| Screens | **Shared** screens + **per-machine** screens in one layout document; the phone shows the shared ones plus the selected machine's own | SCREENS-AND-WIDGETS |
| Machine choice | One machine on → used automatically. Both on → the top bar's computer pill shows "2 on"; tapping it lists the paired computers to pick from (the Machine switcher widget still exists for screens without a top bar); plugging in USB selects that machine | CONNECTION |
| Layout storage and sync | One `layout.json` held by both agents and the phone; each section has a revision; the phone carries newer sections between the machines | CONNECTION |
| Pre-built screens | Home (shared), Processes (shared), Resources (per machine); the last two can be hidden and reset, not deleted | SCREENS-AND-WIDGETS |
| Widgets | Shared registry `widgets.json`; size classes XS–XL; 12 widgets in version 1 | SCREENS-AND-WIDGETS |
| Weather | Location set in the editor; the phone fetches Open-Meteo directly | AGENT |
| Temperatures | GPU via NVML on the desktop; everything else through LibreHardwareMonitor, optional | AGENT |
| Connection | Wi-Fi (UDP beacon, plus a direct probe to every address of the phone's /24 network for networks that drop broadcasts, 2026-12-10) and USB (`adb reverse`), both HTTPS with a pinned certificate since phase 6 | CONNECTION, SECURITY §4 |
| Phone app packages | Only `http`, `crypto` (SHA-256 for the pin) and Material; settings, app folder, keep-screen-on, night dim and **key storage (Android Keystore, instead of `flutter_secure_storage`, 2026-12-10)** in a few lines of own code; charts with `CustomPainter` | ARCHITECTURE |
| Security | 6-digit pairing code, then a per-phone key; HTTPS with a pinned self-signed certificate; pairing only when opened; editor on a separate `127.0.0.1` port | SECURITY |
| Performance | Hard budgets: agent ≤ 0.1 % CPU / 60 MB idle, ≤ 0.5 % / 80 MB in use; zip ≤ 45 MB; APK ≤ 16 MB (CPU and RAM matter most); 60 fps on the Huawei; checked every phase | PERFORMANCE |
| Look (2026-12-11) | The user's mockup: near-black with two soft glows, glass cards, pills, Inter + JetBrains Mono (bundled in the app, about 530 KB), one colour per kind of data; no blur and no always-running animations (CPU first); the editor uses the same look with Windows' own fonts. Three themes from the mockup (Aurora, Sunset, Ocean: glows and accent), set in the editor or on the phone | SCREENS-AND-WIDGETS §5, PERFORMANCE |
| Update checks (2026-12-12) | Both apps check the latest GitHub release once a day and offer it (settings page banner, tray item, phone top-bar pill); nothing installs until the user taps Update. Computer: `latest.json` signed with the user's Ed25519 release key, installer checked and run silently. Phone: APK checked, Android's install screen. Version 0.10.0 | SECURITY §8, SETUP §7 |
| Public repo (2026-12-12) | MIT licence; the published installer downloads adb from Google at install time (pinned SHA-256) instead of carrying it; personal details taken out of the docs | SECURITY §9, SETUP §3 |
| Fixed screens for now (2026-12-11) | The phone shows the built-in screens; the editor page is set-up and settings only (pairing, phone options, weather, games, Discord, diagnostics; each change saved at once). Layout editing is switched off with one flag, code kept, back later (ROADMAP backlog) | ARCHITECTURE §1 |
| Phone as speaker and mic (planned 2026-12-11) | Two free virtual cables (VB-CABLE for the mic, Hi-Fi Cable for the speaker) instead of an own driver; Discord's devices switched through its RPC (it restores them when HUD disconnects), Windows' devices untouched; raw PCM over a WebSocket on the HTTPS listener (works over USB), Opus only if Wi-Fi needs it; turned on only by a tap on the phone | AUDIO.md |
| Discord voice on Home (2026-12-11) | Discord's local RPC pipe with the user's **own** Discord application (Discord allows voice RPC only for an app's owner and testers), secret and tokens sealed with DPAPI; profile pictures fetched by the agent (64 px, only for people in the call), initials until then; order game › voice › music; versions 0.9.1 | AGENT §2.8, SECURITY §6, SETUP §4.1 |
| Gaming on Home (2026-12-11) | The agent notices a game in front (own list, Game Bar's list, library folders, fullscreen Direct3D; launchers and browsers never), Home shows a gaming panel with the Resources cards (CPU, GPU, RAM, network, temperatures) and FPS read from RivaTuner (MSI Afterburner; free, no admin) rather than measured (PresentMon needs admin and CPU); a game wins over music; versions 0.9.0 (the phone asks for `game` only from 0.9.0 agents) | AGENT §2.6, SCREENS-AND-WIDGETS §5 |
| Screen off in the dark (2026-12-11) | Real screen-off through Android's device-admin "lock the screen" (a dimmed LCD still glows); a light reading every 5 s while off from a system alarm, the one exception to "no work with the screen off"; HUD over the lock screen after a light wake-up | SCREENS-AND-WIDGETS §5, PERFORMANCE §1.2, SECURITY §10 |
| Home and music (2026-12-11) | Home is one big 12-hour clock under a top bar (weather, computer picker, phone battery, settings). When the computer starts playing, Home switches by itself to **Now Playing** (smaller clock, big player) and back 2 minutes after the music stops; the Full Clock / Now Playing toggle shows only while music plays | SCREENS-AND-WIDGETS §5 |
| Icon (2026-12-11) | A gauge (sky → emerald) on a dark tile, drawn by `scripts/make_icons.py` for the Android launcher (legacy + adaptive) and `HUD.exe`, the tray and the editor | — |
| Project folder | `d:\Projects\Personal\hud`; reference: `d:\Projects\Personal\phonebox` | CLAUDE.md |

## 5. Risks and how to handle them

| Risk | Handling |
|---|---|
| Flutter too slow on the Huawei | Tested in phase 0; at most one chart per widget, 60 points; widgets off screen are not built |
| Many widgets on one screen overload the old phone | Data only for the screen on display; the editor warns above ~12 widgets on a screen |
| Editor preview differs from the phone | The phone frame uses the phone's real size; previews are approximate; the phone updates live on save |
| Layout sync loses an edit | Per-section revisions; edits to the same section on both machines before the phone carries them: the later one wins and the editor shows "replaced by a newer version from Laptop"; `layout.json.bak` kept |
| A web page attacks the editor through the browser | Loopback + `Host` check + editor token (AGENT §4) |
| Router or EMUI blocks UDP broadcasts | Last known address; manual IP entry in the phone's settings as a last resort |
| Windows Firewall blocks the agent | `install-agent.ps1` adds the rules once (one admin prompt) |
| Smart App Control blocks `HUD.exe` (not code-signed) | Off on the laptop; check the desktop before installing (must be off or Evaluation) |
| Antivirus flags `HUD.exe` | `--onedir`; rebuild; switch to Nuitka |
| PyInstaller misses a module | Listed in `hud.spec`; start-up errors go to `hud.log` |
| No CPU temperature without LibreHardwareMonitor | Explained in the editor; GPU temperature still works on the desktop |
| Ending the wrong process | Protected names, pid + name check, confirmation naming the process and the machine |
| `winrt` media packages change | Versions pinned; the Music widget shows "unavailable" instead of crashing |
| Huawei kills the app | App launch settings (SETUP) |
| Agent uses too much CPU or memory | Only subscribed topics are collected; target under 1 % CPU and under 100 MB RAM |
