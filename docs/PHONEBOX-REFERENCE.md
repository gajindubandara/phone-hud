# PhoneBox as a reference

[Back to the plan](../PLAN.md)

**Location:** `d:\Projects\Personal\phonebox` (a clone of github.com/ersinkoc/phonebox, MIT licence).

PhoneBox does what HUD does and much more: a C# (.NET 10) agent and an Android app with a WebView UI. It is large
(157 widgets, many integrations), so use it to **see how a specific problem was solved**, not as a starting point.

Rules: read only; don't modify, build or run it from the HUD project. HUD is Python and Dart, so ideas are
re-implemented. If a sizeable piece is ever translated closely, keep PhoneBox's MIT notice with it.

## Where to look

Paths are relative to `d:\Projects\Personal\phonebox`.

### Agent (C#): `agent/PhoneBox.Agent/`

| HUD topic | PhoneBox file | What it shows |
|---|---|---|
| Process list, CPU % per process, grouping by name | `ProcessMonitor.cs` | Groups processes by name, measures CPU and memory, samples only while a phone looks |
| Now playing | `MediaMonitor.cs`, `MediaAppName.cs` | Windows media sessions, friendly app names |
| Album pictures | `MediaArtworkCache.cs` | Caching artwork and giving it an id for the phone |
| Volume | `AudioControl.cs`, `ControlDeck.MediaVolume.cs` | Master volume and per-app volume on Windows |
| GPU on any vendor | `WindowsGpu.cs` | Windows graphics kernel (D3DKMT) for adapters and load, without vendor tools |
| GPU sources combined | `Gpus.cs` | nvidia-smi + LibreHardwareMonitor + Windows, merged into one list |
| NVIDIA cost | `NvidiaDemand.cs` | Run NVIDIA queries only while something reads the GPU (they wake a laptop's GPU) |
| Temperatures via LibreHardwareMonitor | `SystemMonitor.cs`, `Gpus.cs` | Reading its web server (`127.0.0.1:8085/data.json`) |
| CPU, RAM, disks, network | `SystemMonitor.cs` | The sampling loop and units |
| USB tunnel | `AdbReverse.cs`, `UsbLink.cs` | Keeping `adb reverse` in place while a phone is plugged in |
| Pairing with a one-time code | `Pairing.cs` | One-time codes, expiry, the QR link |
| Wi-Fi access with a token | `Lan.cs` | Pairing data, token checks, the network listener |
| Keeping web pages out of the local API | `BrowserGuard.cs` | Origin / `Host` / `Sec-Fetch-Site` checks (HUD §4 of AGENT.md is a simpler version) |
| Tray icon | `Tray.cs` | Menu, open the settings page |
| Live events to the phone | `BridgeStream.cs` | One server-sent-events stream |
| Layout editor | `settings.html` | The browser-based layout editor (large: ~7 000 lines; read selectively) |
| Default layouts | `templates.json` | How pre-built pages are described |
| Battery care for an always-plugged phone | `ChargeGuard.cs` | Smart-plug switching between 50 and 80 % (HUD backlog) |

### Phone app (Kotlin + JavaScript): `android/app/src/main/`

| HUD topic | PhoneBox file | What it shows |
|---|---|---|
| Choosing USB vs Wi-Fi, several computers | `java/net/oxog/phonebox/deskpanel/AgentLink.kt` | "The cable always wins", the active computer, pinned TLS |
| Event stream on the phone | `java/.../AgentStream.kt` | Reconnecting a server-sent-events stream |
| Detecting the USB link | `java/.../UsbProbe.kt`, `UsbKey.kt` | Checking the tunnel, a key only the app has |
| Full screen, keep awake | `java/.../MainActivity.kt` | Window flags, immersive mode |
| Grid sizing per screen shape | `assets/www/grid.js` | Rows from the aspect ratio so cells stay square-ish |
| Responsive widget text | `assets/www/cq-units.js` | Sizing text to the widget's box |
| Clock widgets | `assets/www/widgets/time.js` | Clock variants, date formats |
| PC widgets | `assets/www/widgets/pc.js` | CPU, RAM, GPU, disk, network tiles |

### Docs

| HUD topic | PhoneBox doc |
|---|---|
| How the connection works | `docs/DEVELOPMENT.md` (diagram at the top) |
| Wi-Fi pairing, Smart App Control, firewall | `docs/SETUP.md` |
| Burn-in, night screen, power standby, Wake-on-LAN | `docs/GUIDE.md` |
| What leaves the computer | `PRIVACY.md` |
| Threat model for a local agent | `SECURITY.md` |

## Differences on purpose

| PhoneBox | HUD |
|---|---|
| Wi-Fi pairing by QR code, pinned TLS | 6-digit code + certificate check code, pinned TLS + key |
| Phone UI is a WebView with HTML widgets | Flutter widgets |
| Layout per computer | Shared screens + per-machine screens, synced through the phone |
| 157 widgets, many integrations | 12 widgets in v1, a small registry to add more |
