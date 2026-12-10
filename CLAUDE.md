# HUD: notes for Claude

Read this first in every session. It says what HUD is, where the plan lives, and how to work on it.

## What HUD is

HUD turns an old Android phone into a desk panel for two Windows computers (a desktop PC and a laptop). You design
screens of resizable widgets in an editor on the computer; the phone shows them in portrait or landscape with live
data (clock, weather, music, processes, resources) from whichever computer is selected.

- Phone app: **Flutter**
- Desktop agent + screen editor: **Python 3.13** (the editor is a web page served by the agent)

## Status

**Phase 7 in progress (2026-12-10)**, laptop part committed (85a0745). Built and tested on the laptop with a simulated desktop (a
second agent: `HUD_HOME` in a test folder, ports 47811/47813): switcher, selection rules, layout sync, USB watcher
(`usb.py`, `"usb": false` turns it off), cable moves. `scripts\build-agent.ps1` → `dist\HUD-0.1.0.zip` (31 MB);
Installed on the laptop with the zip's `install-agent.ps1` (`%LOCALAPPDATA%\HUD\app`, Startup shortcut, firewall group
`HUD`); it now runs as `HUD.exe`, so don't start the source agent on 47801 alongside it. Left: the real desktop (Smart
App Control, install, pair). The phone still has "Desktop (sim)" paired (forget it there).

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
| Desktop PC | Windows, NVIDIA GPU; HUD not installed there yet |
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
