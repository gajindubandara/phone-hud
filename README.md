# HUD

HUD turns an old Android phone into a desk panel for your Windows computers. You design screens of resizable widgets
(clock, weather, music, processes, CPU, memory, GPU, disks, network) in an editor on the computer. The phone shows
them in portrait or landscape with live data from whichever computer is selected, over Wi-Fi or a USB cable.

- **Phone app:** Flutter (Android 8 or newer)
- **Computer agent and screen editor:** Python, packaged as `HUD.exe` (no Python needed on the computer)
- **Security:** nothing works until the phone is paired with a code; all traffic is HTTPS with a pinned certificate;
  the editor is reachable only from the computer itself. Details: [docs/SECURITY.md](docs/SECURITY.md).

## Set up a computer

Needs Windows 10/11 (64-bit). `HUD.exe` is not code-signed, so **Smart App Control** must be off or in Evaluation
mode (Windows Security › App & browser control).

1. Copy `HUD-<version>.zip` to the computer and unzip it.
2. Right-click `install-agent.ps1` › **Run with PowerShell**. It installs HUD in `%LOCALAPPDATA%\HUD\app`, adds two
   firewall rules (Windows asks for permission once), adds HUD to the Start menu and to start-up, and starts it.
3. For Wi-Fi, set your home network to **Private** (Settings › Network & internet › Wi-Fi › your network). The
   firewall rules only open HUD on Private networks. USB works either way.

HUD runs in the tray (the **^** at the right of the taskbar). Double-click its icon, or start HUD from the Start menu,
to open the screen editor.

## Set up the phone

1. Install the HUD app (`app-arm64-v8a-release.apk`; see [Build](#build) for making it).
2. Huawei: **Settings › Battery › App launch › HUD**: turn off *Manage automatically* and turn on all three switches,
   so Android doesn't close HUD.
3. For USB: turn on **Developer options › USB debugging** on the phone, plug it in and allow the computer. HUD sets up
   the cable connection by itself.

## Pair the phone

1. On the computer: tray icon › **Pair a phone…** (opens the editor's *Phones & pairing* with a 6-digit code).
2. On the phone: tap "not paired" (or long-press › Settings › *Pair with a computer*) and pick the computer.
3. Check that both show the same **certificate check code**, then type the 6-digit code on the phone.

Pair each computer once. When two paired computers are on, a switcher on the Home screen lets you pick one; plugging
the phone into a computer selects that one.

## Use

- **Editor** (on the computer): add, move and resize widgets; add and order screens; shared screens appear for every
  computer, a computer's own screens only when it is selected. Save, and the phone updates within a second.
- **Phone:** swipe between screens; long-press for settings (rotation, computers, connection).
- **Update:** run the new zip's `install-agent.ps1`; settings, screens and paired phones are kept.
- **Remove:** `uninstall-agent.ps1` from the zip (it asks whether to delete your settings too).

If the phone says *update HUD*, the computer runs an older HUD than the app: install the newer zip there.

## Build

Development set-up (Python 3.13, Flutter, Android SDK): [docs/SETUP.md](docs/SETUP.md).

```powershell
.\scripts\setup-dev.ps1              # agent\.venv with pinned, hash-checked packages
.\scripts\build-agent.ps1            # dist\HUD-<version>.zip
.\scripts\build-app.ps1 -Install     # phone APK, installed over USB
cd agent; .venv\Scripts\python -m pytest -q     # agent tests
cd app; flutter test                            # app tests
.\scripts\bench-agent.ps1            # 5-minute load test against the budgets
```

## Documentation

[PLAN.md](PLAN.md) is the overview. Details: [architecture](docs/ARCHITECTURE.md),
[screens and widgets](docs/SCREENS-AND-WIDGETS.md), [agent](docs/AGENT.md), [connection](docs/CONNECTION.md),
[performance](docs/PERFORMANCE.md), [security](docs/SECURITY.md), [roadmap](docs/ROADMAP.md),
[set-up](docs/SETUP.md).

## Credits

Some solutions were worked out by reading [PhoneBox](https://github.com/ersinkoc/phonebox) (MIT); HUD's code is its
own. The zip bundles `adb` from Google's Android SDK platform-tools (licence in `tools\adb\NOTICE.txt`) and
GridStack.js (MIT). The phone app bundles the Inter and JetBrains Mono fonts (SIL Open Font License 1.1, texts in
`app/assets/fonts/`).
