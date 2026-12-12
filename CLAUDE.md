# HUD: notes for Claude

Read this first in every session. It says what HUD is, where the plan lives, and how to work on it.

## What HUD is

HUD turns an old Android phone into a desk panel for two Windows computers (a desktop PC and a laptop). You design
screens of resizable widgets in an editor on the computer; the phone shows them in portrait or landscape with live
data (clock, weather, music, processes, resources) from whichever computer is selected.

- Phone app: **Flutter**
- Desktop agent + screen editor: **Python 3.13** (the editor is a web page served by the agent)

## Status

**Version 1.0.0 released (2026-12-12), installed on the laptop, the desktop and the phone through the in-app update:** desktop installed and paired; final budget check passed on both computers and the phone (ROADMAP phase 8; fix: rare jobs in `pool.once` threads that end). Open: FPS on the desktop through RivaTuner alone, a real night for screen-off in the dark, real heat. Next: phase 10 or the backlog, only when the user asks.

**Phone care (0.11.0, 2026-12-12):** battery heat guard (dim 40 °C, screen off 45 °C, back 38 °C) with charge reminder and a "While you were away" log, double tap on Home turns the screen off, HUD over the lock screen after any wake-up when the phone has no secure lock, "This is dark" button (ROADMAP phase 9b). Heat guard tested on the Huawei with a faked temperature; real heat untested.

**Update checks built (2026-12-12), version 0.10.2 released** (0.10.1: battery colours, portrait top bar fits; 0.10.2: charger shown at once; first release meant to arrive through the in-app update): both apps check the latest GitHub release daily and offer it (agent `updates.py`, Ed25519-signed `latest.json`, release key in `%USERPROFILE%\.hud-signing`; phone `data/app_update.dart`). Release steps: SETUP §7.

**Phase 9 started (2026-12-11), version 0.9.1** (ROADMAP phase 9): screen off in the dark (done, needs a real
night), Gaming on Home with FPS (done on the laptop with a stand-in game; needs a real game on the desktop),
Discord voice (done, 0.9.1: agent `providers/discord.py`, editor *Discord*, phone Voice panel with profile
pictures; tested in a real call on the laptop with the user's own Discord application). HUD 0.9.1 is installed on the laptop and the phone. The editor is now a **set-up and settings page only**
(fixed built-in screens; layout editing switched off with `LAYOUT_EDITING` in `editor.js`, ROADMAP backlog). Phone as
speaker and mic is planned for later (phase 10, docs/AUDIO.md). Installer `HUD-Setup-<version>.exe` (Inno Setup; adb
downloaded at install from Google, pinned SHA-256); releases carry only the installer and the APK. MIT licence; repo
being made public (2026-12-12), personal details taken out of the docs.

**Phase 8 (2026-12-11), laptop part committed and pushed (private repo github.com/gajindubandara/phone-hud).** Done on the laptop: single instance, versions +
"update HUD" warning, README, pip-audit, security checklist, night dim/home timeout tested, bench on `HUD.exe` passes
(`scripts\bench-agent.ps1 -Exe ...`, runs its own agent on 47831/47833). Firewall fix: install script blocks HUD on
Public/Domain and its adb everywhere, and removes rules Windows' "Allow access?" prompt made. HUD 0.8.0 is installed
on the laptop. APK now signed with the user's own key (`%USERPROFILE%\.hud-signing`, 2026-12-11; app reinstalled, re-pair with the laptop). Themes (Aurora/Sunset/Ocean) in `shared.phone.theme`. Open: the desktop (phase 7 install + budget
check), then 1.0.0.

**UI redesign done (2026-12-11)** from the user's mockup (phone, editor, icon; ROADMAP after phase 8). Home switches
to Now Playing by itself while music plays; editor previews follow the phone's look.

**Phase 7** (laptop part committed, 85a0745): switcher, selection rules, layout sync, USB watcher (`usb.py`), packaging
(`build-agent.ps1`, `install-agent.ps1`), editor in an Edge app window. The desktop is still to install and pair. The
phone still has "Desktop (sim)" paired (forget it there).

**Phase 6 done (2026-12-10)**, committed. The agent serves HTTPS (self-signed, `%APPDATA%\HUD\tls`, check code
`C68C 0322`) on all networks (Wi-Fi access setting `wifi` in settings.json), needs a paired phone's key for everything
but `/api/info` and `/api/pair`, and sends a UDP beacon. Pairing: editor *Phones & pairing* (tray *Pair a phone…*).
The phone finds computers by beacon or by probing its /24 directly (this Wi-Fi repeater drops broadcasts), pins the
certificate, keeps keys sealed with a Keystore key. The phone is paired with the laptop (`ATU-L31`). 103 agent
tests + 9 Dart tests. Test helpers: `tests/conftest.py: pair()`; the editor API needs the page token.

Earlier: editor (phase 5) at `http://127.0.0.1:47803/editor/`; GridStack 14.1.1 vendored; the agent caches the
editor files (restart after editing them); browser tests use Playwright (Edge) with in-page synthetic mouse events.
Phone app in `app/`; build with `scripts/build-app.ps1` (`-Install`); app id `dev.hud.hud`; phone tests read
`HUDSTAT` lines (profile builds) from logcat. Laptop Wi-Fi is a Public network with an old python.exe firewall rule
(SECURITY §9). Live temperatures and NVIDIA readings still untested. Next: phase 7 (packaging, second machine, USB,
sync), only when the user asks.

Tick the boxes in the roadmap as work gets done, and update this Status section at the end of each phase.

## Why the main choices were made

Decided with the user while planning (2026-12-09/10), so don't re-open them without a reason:

- **Own small app instead of PhoneBox:** PhoneBox works but is far bigger than needed; the user wants a few widgets,
  their own editor and two machines.
- **Python for the agent, not .NET:** `psutil` and the Windows packages make the agent much shorter; Python 3.13 was
  already installed. The `.exe` (PyInstaller) means the desktop PC needs no Python.
- **Flutter for the phone only, not for the agent:** Flutter gives a smooth native UI on the old phone; on the
  desktop it would need lots of low-level Windows code for stats, media and processes.
- **Editor as a web page served by the agent:** no extra desktop UI framework; drag-and-resize via GridStack.js.
- **Shared + per-machine screens; switcher only when both are on:** the user's explicit wishes.
- **HTTPS from version 1, strict budgets:** the user asked for it to be secure and light.

## Where things are

| File | What's in it |
|---|---|
| [PLAN.md](PLAN.md) | Overview, goals, decisions, risks; start here |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Parts, technology, packages, project folder layout |
| [docs/SCREENS-AND-WIDGETS.md](docs/SCREENS-AND-WIDGETS.md) | Screens, grid, portrait/landscape, shared and per-machine screens, layout file, widgets, widget registry |
| [docs/AGENT.md](docs/AGENT.md) | Python agent: API, topics, editor security, how each kind of data is read |
| [docs/CONNECTION.md](docs/CONNECTION.md) | Wi-Fi discovery, USB, choosing the machine, pairing, layout sync |
| [docs/PERFORMANCE.md](docs/PERFORMANCE.md) | Budgets (CPU, RAM, size, fps) and how to meet and measure them |
| [docs/SECURITY.md](docs/SECURITY.md) | Threat model and every security rule; source of truth for security |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Build phases with checkboxes, backlog |
| [docs/USER-MANUAL.md](docs/USER-MANUAL.md) | For users: install, pair, use, settings, Discord set-up, fixes (keep it in step with the app) |
| [docs/AUDIO.md](docs/AUDIO.md) | Plan: the phone as the computer's speaker and mic (phase 10, not built) |
| [docs/SETUP.md](docs/SETUP.md) | Requirements, packaging `HUD.exe`, installing, phone set-up |
| [docs/PHONEBOX-REFERENCE.md](docs/PHONEBOX-REFERENCE.md) | Which files in the reference project show how something was solved |

## Reference project

`d:\Projects\Personal\phonebox` is a clone of **PhoneBox** (github.com/ersinkoc/phonebox, MIT licence), a much larger
project that does the same kind of thing in C# and Kotlin/JavaScript. Use it to **read how problems were solved**
(pairing, USB tunnel, media, GPU, process list, grid layout). Rules:

- Read it, don't change it. Don't build or run it from here.
- HUD is written in other languages, so ideas are re-implemented, not copied. If a sizeable piece is ever copied or
  translated closely, keep PhoneBox's MIT copyright notice with it.
- [docs/PHONEBOX-REFERENCE.md](docs/PHONEBOX-REFERENCE.md) maps HUD topics to PhoneBox files.

## The user's setup (as of 2026-12-10)

| Item | State |
|---|---|
| Laptop (development machine) | Windows 11 (build 26300), Intel GPU |
| Desktop PC | Windows, NVIDIA GPU; HUD installed and paired (2026-12-12) |
| Phone | Huawei Y6 Prime 2018, Android 8.0 / EMUI 8, 720 × 1440 IPS LCD |
| Python | 3.13 installed (`python`, `py -3.13`) |
| Git | installed |
| adb | only the Android SDK's copy (37.0.3), `%LOCALAPPDATA%\Android\Sdk\platform-tools`, on the user `PATH` (the winget copy was removed on 2026-12-10). Update it through Android Studio's SDK Manager |
| Smart App Control | turned **off** on the laptop; unknown on the desktop |
| Android Studio | installed; Android SDK 36 at `%LOCALAPPDATA%\Android\Sdk` |
| Android NDK | 28.2.13676358 (installed 2026-12-10; Flutter's build needs it) |
| Phone USB | Huawei shows a "Use USB for" screen on unlock that covers apps; press Back (`adb shell input keyevent KEYCODE_BACK`). Phone has a secure lock screen adb can't dismiss |
| Flutter SDK | 3.50.2 stable at `C:\src\flutter` (on the user `PATH`); Android toolchain ✓. Visual Studio is missing, which only matters for Windows desktop apps (not needed) |
| .NET SDK | not installed (not needed for HUD) |
| PhoneBox | installed and running on the laptop (ports 8765/8766); HUD uses 47801–47803, so they don't clash |

## How to work with the user

- Keep answers short and in plain English. Give details when asked.
- Windows commands: PowerShell.
- Follow the phases in the roadmap; each ends with something testable. Don't jump ahead without asking.
- When a decision changes, update the docs in the same step (the decision table in [PLAN.md](PLAN.md) and the doc
  that holds the detail), so the docs never disagree with the code.
- Budget priority (user, 2026-12-10): CPU and RAM first; download and install size matter least and may grow
  if that saves CPU or RAM.
- Every change must stay within [docs/PERFORMANCE.md](docs/PERFORMANCE.md) and follow [docs/SECURITY.md](docs/SECURITY.md).
  If a change would break a budget or a security rule, say so before doing it.
- Commit only when asked.
