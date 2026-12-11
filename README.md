# HUD

HUD turns an old Android phone into a desk panel for your Windows computers: a big clock with the weather, your
music, the computer's resources while you play (with FPS), your Discord call, the running programs, and CPU, GPU,
memory, disk and network use, live from whichever computer is selected, over Wi-Fi or a USB cable.

- **Phone app:** Flutter (Android 8 or newer)
- **Computer app:** Python, packaged as `HUD.exe` with an installer (no Python needed on the computer); its settings
  page opens from the tray
- **Security:** nothing works until the phone is paired with a code; all traffic is HTTPS with a pinned certificate;
  the settings page is reachable only from the computer itself. Details: [docs/SECURITY.md](docs/SECURITY.md).

**How to install and use it: [the user manual](docs/USER-MANUAL.md)** (installing, pairing, the phone's screens,
settings, Discord voice set-up, FPS and temperatures, two computers, updating, problems and fixes).

In short:

1. From the [releases](https://github.com/gajindubandara/phone-hud/releases), run **HUD-Setup-<version>.exe** on
   each computer and install **HUD-<version>.apk** on the phone.
2. Set your home Wi-Fi to **Private** in Windows (or use a USB cable with USB debugging on).
3. Pair: tray icon › **Pair a phone…**, then on the phone pick the computer, check the check code, type the
   6-digit code.

## Build

Development set-up (Python 3.13, Flutter, Android SDK): [docs/SETUP.md](docs/SETUP.md).

```powershell
.\scripts\setup-dev.ps1              # agent\.venv with pinned, hash-checked packages
.\scripts\build-agent.ps1            # dist\HUD-Setup-<version>.exe (needs Inno Setup 6) and dist\HUD-<version>.zip
.\scripts\build-app.ps1 -Install     # phone APK, installed over USB
cd agent; .venv\Scripts\python -m pytest -q     # agent tests
cd app; flutter test                            # app tests
.\scripts\bench-agent.ps1            # 5-minute load test against the budgets
```

## Documentation

[docs/USER-MANUAL.md](docs/USER-MANUAL.md) is for using HUD. [PLAN.md](PLAN.md) is the overview. Details: [architecture](docs/ARCHITECTURE.md),
[screens and widgets](docs/SCREENS-AND-WIDGETS.md), [agent](docs/AGENT.md), [connection](docs/CONNECTION.md),
[performance](docs/PERFORMANCE.md), [security](docs/SECURITY.md), [roadmap](docs/ROADMAP.md),
[set-up](docs/SETUP.md).

## Credits

Some solutions were worked out by reading [PhoneBox](https://github.com/ersinkoc/phonebox) (MIT); HUD's code is its
own. The computer app bundles `adb` from Google's Android SDK platform-tools (licence in `tools\adb\NOTICE.txt`) and
GridStack.js (MIT). The phone app bundles the Inter and JetBrains Mono fonts (SIL Open Font License 1.1, texts in
`app/assets/fonts/`).
