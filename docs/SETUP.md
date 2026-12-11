# Set-up, packaging and requirements

[Back to the plan](../PLAN.md)

## 1. Requirements

### 1.1 Laptop (development and build machine)

| Requirement | Status (2026-12-10) | How to get it |
|---|---|---|
| Windows 10/11, 64-bit | ✅ | — |
| Python 3.13 (64-bit) | ✅ installed | — |
| Git | ✅ installed | — |
| Android platform-tools (`adb`) | ✅ the Android SDK's copy, on the user `PATH` | Keep only this one (two different versions restart each other's adb server); update it in SDK Manager |
| Smart App Control off | ✅ done | — |
| Android Studio (Android SDK 35 or newer, build-tools, command-line tools) | ✅ installed (SDK 36) | `winget install Google.AndroidStudio`, then its SDK Manager |
| Android NDK 28.2.13676358 (needed by Flutter's Gradle build) | ✅ installed | `android sdk install "ndk/28.2.13676358"` (`cmdline-tools\latest\bin\android.exe`; `sdkmanager` now forwards to it and uses `ndk/<version>` names) |
| Flutter SDK (stable) | ✅ 3.50.2 at `C:\src\flutter` | Not on winget: `git clone https://github.com/flutter/flutter.git -b stable C:\src\flutter`, add `C:\src\flutter\bin` to the user `PATH`, then `flutter doctor` |
| LibreHardwareMonitor | optional | For CPU temperatures (AGENT §2.2) |
| MSI Afterburner (with RivaTuner Statistics Server) | optional | For the frame rate (FPS) on Home's Gaming panel (AGENT §2.6). RTSS must be running; no HUD setting |
| Your own Discord application | optional | For Discord voice on Home (§4.1) |
| VS Code extensions: Python, Flutter, Dart | optional | — |

### 1.2 Python packages (`agent/requirements.txt`)

The list lives in `agent/requirements.in`; `requirements.txt` holds exact versions with hashes, made by
`pip-compile --generate-hashes --allow-unsafe requirements.in` (SECURITY §8). Installed with
`pip install --require-hashes -r requirements.txt`; `scripts/setup-dev.ps1` does it all on the laptop.

| Phase | Packages |
|---|---|
| 1 (pinned 2026-12-10) | `starlette` 1.10, `pydantic` 2.14, `uvicorn` 0.56, `psutil` 7.2, `pywin32` 312, `nvidia-ml-py` 13.615, `pystray` 0.19, `Pillow` 13.0 |
| 2 (pinned 2026-12-10) | `winrt-runtime` 4.2, `winrt-Windows.Foundation`, `winrt-Windows.Media.Control`, `winrt-Windows.Storage.Streams` (10.0.28000), `pycaw` 20260927, `comtypes` 1.5 |
| 6 (pinned 2026-12-10) | `cryptography` 51.0 (with `cffi`, `pycparser`) |

`agent/requirements-dev.in` (never shipped): `pytest`, `pip-audit`, `pip-tools`, `httpx` (for Starlette's test
client); `pyinstaller` from phase 7 (`nuitka` only if needed).

### 1.3 Editor library

GridStack.js (MIT), downloaded once into `agent/hud/editor/vendor/gridstack/`. No npm, no build step.

### 1.4 Flutter packages (`app/pubspec.yaml`)

```yaml
dependencies:
  http:                     # phase 4
  material_ui:              # phase 4 (Flutter 3.50's Material library, from the template)
  crypto:                   # phase 6: SHA-256 of the computer's certificate (the pin)
```

Settings, the app's folder, keeping the screen on, night dim and the sealed key store need no package ([ARCHITECTURE.md](ARCHITECTURE.md)); charts
are drawn with `CustomPainter`.

Build: `.\scripts\build-app.ps1` (copies `shared/widgets.json` into `app/assets/`, builds the arm64 release APK,
fails above the 18 MB ceiling; `-Install` puts it on the phone). `app/android/gradle.properties` sets
`kotlin.incremental=false`: with the project on D: and the pub cache on C:, Kotlin's incremental caches fail
("Could not close incremental caches").

### 1.5 Desktop PC (runs `HUD.exe` only)

| Requirement | Why |
|---|---|
| Windows 10/11, 64-bit | `HUD.exe` is built for it |
| NVIDIA driver | GPU temperature, power and fan (`nvml.dll` comes with it) |
| Smart App Control off or in Evaluation | `HUD.exe` is not code-signed |
| Home network set to **Private** in Windows | The firewall rules only open HUD on Private networks |
| One admin prompt during install | To add the firewall rules |
| LibreHardwareMonitor (optional) | CPU and other temperatures |
| MSI Afterburner / RTSS (optional) | FPS while gaming |
| Discord app + your own Discord application (optional) | Discord voice on Home (§4.1) |
| Python, libraries, adb | **Not needed**: all inside the `HUD` folder |

### 1.6 Phone (Huawei Y6 Prime 2018)

| Requirement | Why |
|---|---|
| Android 8.0 or later | `minSdk 26` |
| Same Wi-Fi as the computers | Discovery and Wi-Fi connection |
| USB debugging + *Allow ADB debugging in charge only mode* | Only for USB |
| A data cable (not charge-only) | Only for USB |
| *App launch* set to manual for HUD | So EMUI does not close it |

## 2. Developing

```powershell
cd d:\Projects\Personal\hud
.\scripts\setup-dev.ps1              # creates agent\.venv and installs requirements
agent\.venv\Scripts\pythonw -m hud   # run the agent from source (tray icon appears)
cd app; flutter run                  # run the phone app on the plugged-in phone
```

## 3. Packaging the agent as `HUD.exe`

The finished agent is a folder with `HUD.exe`. It runs on a Windows PC with **no Python and no libraries
installed**: Python, every package, the editor's files, `widgets.json`, the HUD code and `adb` are inside.

```powershell
.\scripts\build-agent.ps1        # runs: pyinstaller agent/hud.spec
```

- `hud.spec`: `--noconsole` (no console window), `--onedir` (a folder; starts faster and is flagged by antivirus far
  less than `--onefile`), the icon, data files (editor, `widgets.json`), and hidden imports PyInstaller misses
  (`winrt.*`, `comtypes`, `pycaw`, `uvicorn`'s protocol modules).
- **adb:** Google's SDK licence doesn't clearly allow passing adb on, so the published **installer carries none**: it
  downloads Google's platform-tools at install time when the user ticks *USB cable support* (pinned version and
  SHA-256 in `hud-setup.iss`; update both together). Only the **zip**, for your own computers, gets `adb.exe`,
  `AdbWinApi.dll` and `AdbWinUsbApi.dll` copied from the SDK's platform-tools into `HUD/tools/adb/`.
- It zips the result: `dist/HUD-<version>.zip`. Phase 7: **31 MB** zip, 64 MB folder (`dist/agent/HUD`).
- It makes the **installer** `dist/HUD-Setup-<version>.exe` (0.9.1: **22 MB**, no adb) with Inno Setup 6
  (`scripts/hud-setup.iss`; `winget install JRSoftware.InnoSetup` on the build machine only; without it only the
  zip is made). Decided 2026-12-11: an installer, not a one-file `HUD.exe` (that would unpack 64 MB to a temp folder
  at every start: slower, more RAM and disk, flagged by antivirus more often).
- It first stops an adb server running from `dist/agent/HUD` (left by a test run), which would keep `adb.exe` locked.

```
HUD-<version>.zip
├── HUD/
│   ├── HUD.exe
│   ├── _internal/          Python + libraries + editor files
│   └── tools/adb/          adb.exe, AdbWinApi.dll, AdbWinUsbApi.dll
├── install-agent.ps1
├── uninstall-agent.ps1
└── hud-tools.ps1           stop HUD, firewall rules (shared with the installer)
```

**If antivirus flags `HUD.exe`:** rebuild (each build differs slightly), then try Nuitka
(`python -m nuitka --standalone --windows-console-mode=disable`); last resort, report a false positive to Microsoft.

## 4. Installing the agent on a computer

**With the installer (usual):** run `HUD-Setup-<version>.exe` (from the GitHub release). Windows may say "Windows
protected your PC" (the file isn't code-signed): *More info* › *Run anyway*. It installs for your Windows user only
(no admin for the files) and does the same as the steps below, with one admin prompt for the firewall rules (none on
an update when they are already right). It adds **HUD** to Windows' Apps list: uninstall it there (it removes the
rules and asks before deleting settings, screens and paired phones). Updating: run the newer installer.

**From the zip:**

1. Copy the zip to the computer and unzip it.
2. Right-click `install-agent.ps1` › *Run with PowerShell*. It:
   1. stops a running `HUD.exe` (and an adb server running from its folder) and copies `HUD/` to
      `%LOCALAPPDATA%\HUD\app`
   2. adds the firewall rules for Private networks, TCP 47801 and UDP 47802, for `HUD.exe` only (one admin prompt;
      declined → phones can still use USB)
   3. puts a `HUD` shortcut in the Startup folder and the Start menu (so Windows search finds it)
   4. starts `HUD.exe`; the tray icon appears
3. Pair the phone (CONNECTION §5).

**Update:** run the new zip's `install-agent.ps1` (no admin prompt when the firewall rules are already there). Settings, layout and paired phones live in `%APPDATA%\HUD` and are
kept. **Remove:** `uninstall-agent.ps1` (asks whether to delete `%APPDATA%\HUD` too).

### 4.1 Discord voice (optional, once per computer)

1. Open `discord.com/developers/applications` (signed in to your Discord account), **New Application**, name it
   `HUD`.
2. Its **OAuth2** page: under Redirects add `http://127.0.0.1`, save. Copy the **Client ID**; **Reset Secret** and
   copy the **Client Secret**.
3. Editor › **Discord**: paste both, **Connect**, then **Authorize** in the window the Discord app shows.

The same application can be used on both computers (Connect on each). Only you (the application's owner) can use
it; Discord allows up to 50 testers added on the application's page.

## 5. The phone app

`.\scripts\build-app.ps1` copies `shared/widgets.json` into the app and builds
`app\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk`, signed with your own key, kept **outside** the
project folder in `%USERPROFILE%\.hud-signing\` (`hud-release.jks` and `key.properties` with `storeFile`,
`storePassword`, `keyAlias`, `keyPassword`; `HUD_SIGNING_DIR` names another folder). Back that folder up: losing it
means uninstalling the app (and pairing again) before the next update. Without it the build falls back to Android's
debug key and says so. Make a key with
`keytool -genkeypair -v -keystore hud-release.jks -keyalg RSA -keysize 3072 -validity 10000 -alias hud -dname "CN=HUD, O=HUD"`
(`keytool` is in Android Studio's `jbr\bin`).

The build makes one APK per ABI (`--split-per-abi`). Find the phone's with
`adb shell getprop ro.product.cpu.abilist` (budget Huawei phones often run 32-bit Android: `armeabi-v7a`) and
install that one: `adb install dist\hud-<version>-armeabi-v7a.apk`.

## 6. Phone set-up (Huawei Y6 Prime 2018)

1. Install the APK.
2. **Settings › Battery › App launch › HUD**: turn off *Manage automatically*, turn on all three switches.
3. For USB: **Settings › System › Developer options**: *USB debugging* and *Allow ADB debugging in charge only mode*.
4. Turn on auto-rotate in quick settings if HUD should follow the phone's orientation.
5. Check the battery is not swollen before leaving it on the charger day and night.

## 7. Making a release (with update checks)

The apps find updates through `latest.json` in the **latest** GitHub release (SECURITY §8). Each release carries
four files: the installer, the APK, `latest.json` and `latest.json.sig`.

1. Raise the version in `agent/hud/__init__.py`, `app/pubspec.yaml` (`x.y.z+build`) and `Link.appVersion`.
2. Build: `.\scripts\build-agent.ps1` and `.\scripts\build-app.ps1`; copy the APK to `dist\HUD-<version>.apk`.
3. Write the notes (a few lines, plain text) to a file, then sign:
   `agent\.venv\Scripts\python scripts\release_sign.py manifest <version> dist\HUD-Setup-<version>.exe dist\HUD-<version>.apk notes.txt dist`
   It writes `dist\latest.json` (version, notes, each file's name, size and SHA-256) and `dist\latest.json.sig`
   (Ed25519, key `%USERPROFILE%\.hud-signing\release-ed25519.pem`).
4. `gh release create v<version> dist\HUD-Setup-<version>.exe dist\HUD-<version>.apk dist\latest.json dist\latest.json.sig --notes-file notes.txt`

The release key was made once with `python scripts\release_sign.py key`; its public half is `PUBLIC_KEY` in
`agent/hud/updates.py`. **Back up `%USERPROFILE%\.hud-signing`** (release key and APK key): without it, installed
copies can't be updated through the app.
