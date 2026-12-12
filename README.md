# HUD

**Turn an old Android phone into a live desk panel for your Windows PC.**

HUD shows a big clock with the weather, and switches by itself to what you're doing on the computer:
- **Gaming**: CPU, GPU, RAM and network, temperatures and FPS;
- **Discord voice**: who's in the call and who's talking, with mute, deafen and disconnect;
- **Now Playing**: your music, with controls.

More screens show the running programs (end one from the phone) and the computer's resources. One phone can serve
two computers, over Wi-Fi or a USB cable.

[![Latest release](https://img.shields.io/github/v/release/gajindubandara/phone-hud)](https://github.com/gajindubandara/phone-hud/releases/latest)
[![MIT licence](https://img.shields.io/badge/licence-MIT-blue)](LICENSE)

## Features

- **Home that follows you:** clock and weather; Gaming, Discord Voice or Now Playing when they start; a small
  toggle to switch by hand.
- **Gaming panel:**
  - CPU, GPU, RAM and network;
  - CPU and GPU temperatures (NVIDIA, or LibreHardwareMonitor);
  - FPS from MSI Afterburner / RivaTuner;
  - how long you've played.
- **Discord voice:**
  - the server, channel and ping;
  - each person with their picture, a green ring while they talk, muted and deafened marks;
  - Mute, Deafen, Disconnect and Reconnect.
- **Processes:** the running programs sorted by CPU or memory; end one, with a confirmation and protected system
  programs.
- **Resources:** CPU, GPU, memory, disks, network and battery for each computer.
- **Two computers:** pair both, switch with a tap; plugging the phone in by USB selects that computer.
- **Night friendly:** dims at night and turns the screen off in a dark room, back on when the light returns.
- **Themes:** Aurora, Sunset, Ocean.
- **Light:** the computer app uses about 1 % CPU and little memory, and reads data only for what's on screen.
- **Secure:**
  - pairing with a code;
  - everything encrypted (HTTPS with a pinned certificate);
  - the settings page reachable only from the computer itself;
  - no account, no cloud, no tracking.

## Download and install

From the **[latest release](https://github.com/gajindubandara/phone-hud/releases/latest)**:

| File | Where | What |
|---|---|---|
| `HUD-Setup-<version>.exe` | Windows 10/11 (64-bit) | The computer app. Run it; Windows may warn that it's from an unknown publisher (*More info › Run anyway*) |
| `HUD-<version>.apk` | Android 8 or newer | The phone app |

Then:
1. Set your home Wi-Fi to **Private** in Windows, or use a USB cable.
2. Pair: on the computer, **tray icon › Pair a phone…**. On the phone, pick the computer, check the check code, and
   type the 6-digit code.

**The [user manual](docs/USER-MANUAL.md)** explains everything step by step:
- installing and pairing;
- the screens and settings;
- **the Discord voice set-up**;
- FPS and temperatures;
- two computers;
- updating;
- problems and fixes.

## How it works

```
 Phone (Flutter app)  ◄── HTTPS, pinned certificate ──►  Windows PC (HUD.exe, Python)
   screens, Home views                                     CPU/GPU/RAM/disk/network, processes, music,
   pairing, settings                                       games (FPS via RivaTuner), Discord (local RPC)
                       Wi-Fi (discovery beacon)  or  USB (adb reverse)
```

- **Computer app:** a small Python service packaged as `HUD.exe`. It sits in the tray and serves a settings page
  on `127.0.0.1` only.
- **Phone app:** Flutter, built for a smooth panel even on an old phone.
- **Data only on demand:** the phone subscribes to what's on screen; nothing else is read.

Design, budgets and security rules: [PLAN.md](PLAN.md) and [docs/](docs/).

## Build from source

You need Windows, Python 3.13, Flutter (stable), the Android SDK, and Inno Setup 6 for the installer. The full
set-up is in [docs/SETUP.md](docs/SETUP.md).

```powershell
.\scripts\setup-dev.ps1              # agent\.venv with pinned, hash-checked packages
.\scripts\build-agent.ps1            # dist\HUD-Setup-<version>.exe and dist\HUD-<version>.zip
.\scripts\build-app.ps1 -Install     # phone APK (signed with your own key), installed over USB
cd agent; .venv\Scripts\python -m pytest -q     # agent tests
cd app; flutter test                            # app tests
.\scripts\bench-agent.ps1            # 5-minute load test against the budgets
```

## Documentation

| Document | For |
|---|---|
| [User manual](docs/USER-MANUAL.md) | Using HUD |
| [PLAN.md](PLAN.md) | Overview, goals, decisions |
| [Architecture](docs/ARCHITECTURE.md), [agent](docs/AGENT.md), [connection](docs/CONNECTION.md) | How it's built |
| [Screens and widgets](docs/SCREENS-AND-WIDGETS.md) | The phone's screens |
| [Performance](docs/PERFORMANCE.md), [security](docs/SECURITY.md) | Budgets and security rules |
| [Roadmap](docs/ROADMAP.md) | What's done and what's next |
| [Set-up](docs/SETUP.md) | Building and packaging |

## Status

Version 1.0: in daily use with a laptop, a desktop PC (NVIDIA) and an old Huawei phone; updates arrive through the
apps. Planned later:
- the phone as the computer's speaker and mic ([plan](docs/AUDIO.md));
- your own screen layouts again.

## Credits and licence

- **HUD:** [MIT](LICENSE).
- **[PhoneBox](https://github.com/ersinkoc/phonebox)** (MIT): some solutions were worked out by reading it; HUD's
  code is its own.
- **Bundled:**
  - GridStack.js (MIT);
  - the Inter and JetBrains Mono fonts (SIL Open Font License 1.1, texts in `app/assets/fonts/`);
  - the Python and Flutter packages listed in `agent/requirements.txt` and `app/pubspec.lock`.
- **adb:** the installer downloads Google's Android platform-tools during install, if you choose USB support; it is
  not part of HUD.
