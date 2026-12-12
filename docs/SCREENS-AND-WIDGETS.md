# Screens and widgets

[Back to the plan](../PLAN.md)

## 1. The grid

Each screen is a grid of square-ish cells. Widgets sit on whole cells and span as many as you give them.

| Orientation | Columns | Rows on the Huawei (18:9) |
|---|---|---|
| Portrait | 4 | 8 |
| Landscape | 8 | 4 |

- The phone sends its screen size when it connects (`POST /api/phone/hello`). The editor draws its phone frame with
  the same shape and number of rows.
- On a phone with another shape, rows are computed from its aspect ratio; widgets keep their columns and grow or
  shrink in height.

## 2. Portrait and landscape

- Every widget has **two placements**: one for portrait, one for landscape.
- The editor has a **Portrait / Landscape** switch above the phone frame; each is arranged separately.
- The first time a screen is opened in landscape, the editor fills it from the portrait placement (left to right,
  top to bottom). From then on the two are independent.
- A widget can be hidden in one orientation (placement `null`).
- On the phone, a setting chooses **Auto-rotate**, **Portrait only** or **Landscape only**.

## 3. Responsive widgets

Each widget is drawn by size class, chosen from the size it was given:

| Size class | Example cells | Example: Music widget shows |
|---|---|---|
| **XS** | 1 × 1 | Play/pause button only |
| **S** | 2 × 1, 1 × 2 | Title + play/pause |
| **M** | 2 × 2, 4 × 1 | Title, artist, previous / play / next |
| **L** | 4 × 2, 2 × 3 | + album picture and progress bar |
| **XL** | 4 × 3 and bigger | + volume slider, app name |

- Flutter: `LayoutBuilder` reads the size and picks the class; text sits in `FittedBox` so it grows with the widget
  (the clock's digits fill the space they get).
- Each widget declares a minimum and maximum size; the editor won't resize past them.

## 4. Shared screens and per-machine screens

The layout document has two kinds of screens:

| Kind | Same on both machines? | Typical use | Defaults |
|---|---|---|---|
| **Shared** | Yes | Things that don't depend on the machine's hardware | **Home**, **Processes** |
| **Per machine** | No: each machine has its own list | Hardware-specific screens | **Resources** (Desktop: NVIDIA tiles; Laptop: Intel GPU + Battery) |

**What the phone shows:** the shared screens in their order; at the place marked **machine screens** in that list,
it inserts the **selected machine's** own screens. Switching machine swaps only that part:

```
Selected: Desktop   →  Home · Processes · [Desktop: Resources, Desktop: Gaming]
Selected: Laptop    →  Home · Processes · [Laptop: Resources]
```

**In the editor:** the *Editing* selector at the top switches between **Shared screens**, **Desktop's screens** and
**Laptop's screens**. Either computer's editor can edit every part, including the other machine's screens, even
while that machine is off; the change reaches it through the phone ([CONNECTION.md §6](CONNECTION.md#6-layout-sync)).

- When editing the other machine's screens, pickers for drives and sensors use **that machine's capabilities**
  (its drives, sensors, GPU kind, battery), which each agent stores in its own section.
- A machine appears in the editor once the phone has connected to it at least once (that is how its section
  arrives). Until then: "Laptop not seen yet: connect the phone to it once."
- Any screen can be moved between shared and per-machine with *Move to shared* / *Move to Desktop only*.

## 5. Screens

- Any number of screens in each part. The editor can add, rename, duplicate, reorder and delete them and set a
  background colour.
- The phone swipes between them; dots at the bottom show which one is on screen.
- An optional **top bar** of pills (2026-12-11), switched on per screen:
  - on a screen with a clock: weather (place, condition, temperature), the Full Clock / Now Playing toggle (only while
    music plays), the selected computer (tap: a list of the paired computers to pick from; "2 on" when more than one
    is on), the phone's battery (green, red at ≤ 20 %, a bolt while charging), settings; in portrait the pills sit side by side at their smallest (weather as icon and temperature) so all fit at 360 dp (`test/top_bar_test.dart`);
  - on other screens: "● Laptop • Processes" (tap: the same computer list), the battery and settings.
  - Retrying a computer that is off is quiet (2026-12-11, the user's wish): "connecting" is never shown; the pill
    looks offline (grey dot) until the computer answers.
- **Now Playing** (Home's clock, size L and up): when the computer starts playing, the clock shrinks and a big player
  (album picture, title, artist, progress, controls, volume) fills the lower half; 2 minutes after the music stops
  the clock fills the screen again. A tap on the toggle wins until the music next starts or stops. Phone settings:
  "When music plays" (default) or "Only when I tap" (`data/home_mode.dart`).
- Look: the app's near-black with two soft glows (screens with the default `#000000` background), glass cards.
- **Themes** (2026-12-11, the mockup's three colour sets): **Aurora** (indigo and emerald glows, the default),
  **Sunset** (amber and rose), **Ocean** (cyan and sky). A theme sets the two glows and the accent (Now Playing's
  progress bar); data keeps its own colours. It is `shared.phone.theme`, set in the editor (*Phone options*) or in
  the phone's settings (*Display*), so it reaches both computers; the newer choice wins (CONNECTION §6). The editor's
  page and phone preview follow it. Tables: `common.dart` `hudThemes` and `editor.js` `THEMES`.
- **Gaming** (2026-12-11, 0.9.0): while a game is in front on the computer (AGENT §2.6), Home's big clock shrinks
  and a gaming panel fills the lower part: the game's name and how long it has run, the frame rate on the right
  (green ≥ 60, amber ≥ 30, red below; only when MSI Afterburner's RivaTuner runs on the computer), and the computer's CPU, GPU, RAM
  and network cards (the Resources cards, with CPU and GPU temperatures as tags when the computer has them: NVIDIA's
  driver or LibreHardwareMonitor, AGENT §2.2; tall side by side in landscape, one-row stacked in portrait). The top bar's toggle offers Full Clock, Gaming and (with music) Now Playing; a game wins
  over music; Home goes back to the clock as soon as the game ends. The same "By itself / Only when I tap" setting
  as Now Playing. The resource topics run only while Gaming is on screen.
- **Voice** (2026-12-11, 0.9.1, the user's mockup): while you are in a Discord voice channel on the computer
  (AGENT §2.8), Home's lower part shows a bar with the server, `#channel` and "Voice Connected • 18 ms", a card per
  person (their Discord picture, or initials in a coloured circle until it loads or when they have none, a green ring and border while they talk, a red ✕ when muted, Speaking /
  Muted / Deafened badges; you first, as "(You)"), and Mute / Deafen / Disconnect (Unmute / Undeafen when on;
  Disconnect needs a second tap within 3 s). After leaving, "Disconnected from #channel" and **Reconnect** stay for
  a minute. Order when several are on: a game, then voice, then music; the toggle offers each.
- **Screen off in the dark** (2026-12-11; `shared.phone.darkOff`: `enabled`, `minutes` 1–60, default 5, `darkLux`
  1–200, default 3): while HUD is on screen, a reading below `darkLux` starts a countdown, shown small under
  the settings button; a touch starts it again; 3 s of light ends it. At zero the screen turns off (Android's
  "lock the screen", a one-time permission). While off, the light is read every 5 s (half a second of readings, the brightest counts: the sensor first repeats
  its last value); light above `darkLux` (the
  user's choice: one level for both; a lamp-lit room reads only 1–5 lux on the Huawei, so 1 suits them) twice in a row (about 5 s apart: Android's shortest alarm gap), turns the screen on with HUD over the
  lock screen, back on Home (the clock) from wherever HUD was left. Set in the phone's settings (which show the
  light now) or in the editor's *Phone options*.
- **Sleep by hand** (2026-12-12, 0.11.0): a **double tap on Home** (the first screen, nothing open on top) turns
  the screen off with the same lock (`DarkOff.sleepNow`, `HudPage._sleepNow`); the first time Android asks for the
  permission. No countdown. The light brings it back, but only after the room has been dark once (switching off in
  a lit room does not wake it again at once); the power button and Huawei's *double tap to wake* (Settings › Smart
  assistance › Motion control, on in the user's phone) work as always. Over the lock screen after every wake-up
  when the phone has no secure lock (SECURITY §10). The dark card has *This is dark: use the light now*, which sets
  `darkLux` to 1.5 × the reading + 1. No moon button: the portrait top bar is full.
- **Battery care** (2026-12-12, 0.11.0; `shared.phone.battery`: `heat` on, `warnC` 30–50 default 40, `offC` 35–60 default
  45 and above `warnC`, `reminder` off, `unplugAt` 50–100 default 80, `plugAt` 5–80 default 50 and below `unplugAt`;
  `data/battery_care.dart`): the battery's temperature is read with the level once a minute while HUD is on screen.
  At `warnC` the window brightness is capped at 15 % and the top bar's battery pill shows the temperature in red; at
  `offC` the screen is turned off (the same device-admin lock as screen-off in the dark, `DarkOff.sleepHot`), and while
  off an alarm reads the battery every 30 s and wakes the screen at `warnC` − 2 °C. If someone wakes it earlier while
  still hot, it locks again after 2 minutes. The reminder shows "Unplug" (charging at `unplugAt` % or more) or
  "Plug in" (not charging at `plugAt` % or less) in the pill; HUD can only remind, Android lets no app stop the
  charger. Each warning and shut-off is saved (last 20, `battery_events.json` in the app folder); the next time HUD
  comes on screen a "While you were away" card lists the new ones, and Settings › Battery care keeps the list. Set in
  the phone's settings or the editor's *Phone options*.
- Clock: the colon has room on both sides and uses Inter's raised colon; the seconds are 0.14 of the digits' size.
- One screen is **home**: the phone returns to it after a set time without touches (optional).

### Pre-built screens

Created on first start:

| Screen | Kind | Contents | Can be… |
|---|---|---|---|
| **Home** | Shared | Top bar + one screen-filling 12-hour **Clock** (date "EEEE, MMM d"); the player appears under it while music plays | edited freely, deleted |
| **Processes** | Shared | Top bar, **CPU** and **Memory** one-row cards with charts, **Process list** under them (search, CPU / RAM / A–Z) | edited, **hidden but not deleted**, **reset to default** |
| **Resources** | Per machine | Top bar and four cards: **CPU** (cores and chart), **Memory** (chart, used/free), **Storage** (read/write, a bar per drive), **Network** (down/up chart). GPU, Temperatures and Battery are in the widget list | edited, hidden, reset |

## 6. The layout document

Stored at `%APPDATA%\HUD\layout.json` on each computer and in the phone app's folder. All three copies converge
([CONNECTION.md §6](CONNECTION.md#6-layout-sync)).

```json
{
  "version": 1,
  "shared": {
    "revision": 12,
    "updatedAt": "2026-12-10T14:03:11Z",
    "updatedBy": "a1b2c3",
    "screens": [
      {
        "id": "home",
        "name": "Home",
        "builtIn": null,
        "background": "#000000",
        "showTopBar": false,
        "widgets": [
          {
            "id": "w1",
            "type": "clock",
            "portrait":  { "x": 0, "y": 0, "w": 4, "h": 3 },
            "landscape": { "x": 0, "y": 0, "w": 5, "h": 3 },
            "settings": { "hour24": true, "seconds": true, "showDate": true, "dateFormat": "EEE d MMMM" }
          },
          {
            "id": "w2",
            "type": "machine-switcher",
            "portrait":  { "x": 0, "y": 3, "w": 4, "h": 1 },
            "landscape": { "x": 0, "y": 3, "w": 5, "h": 1 },
            "settings": { "showConnection": true }
          }
        ]
      },
      { "id": "processes", "name": "Processes", "builtIn": "processes", "hidden": false, "widgets": [] },
      { "id": "machine-screens", "kind": "machineSlot" }
    ],
    "weather": { "name": "London", "lat": 51.51, "lon": -0.13, "units": "metric" },
    "phone": {
      "theme": "aurora",
      "darkOff": { "enabled": false, "minutes": 5, "darkLux": 3 },
      "battery": { "heat": true, "warnC": 40, "offC": 45, "reminder": false, "unplugAt": 80, "plugAt": 50 },
      "rotation": "auto",
      "homeAfterSeconds": 120,
      "nightDim": { "from": "23:00", "to": "07:00", "brightness": 10 }
    }
  },
  "machines": {
    "a1b2c3": {
      "name": "Desktop",
      "revision": 5,
      "updatedAt": "2026-12-10T13:50:00Z",
      "updatedBy": "a1b2c3",
      "capabilities": {
        "gpu": "nvidia",
        "battery": false,
        "drives": ["C:", "D:"],
        "sensors": [{ "id": "/amdcpu/0/temperature/2", "name": "CPU Package" }]
      },
      "screens": [
        { "id": "res-a1b2c3", "name": "Resources", "builtIn": "resources", "widgets": [] }
      ]
    },
    "d4e5f6": { "name": "Laptop", "revision": 3, "capabilities": { "gpu": "intel", "battery": true }, "screens": [] }
  }
}
```

- `shared` and each entry of `machines` is a **section** with its own `revision`; a save bumps only the section that
  changed.
- The `machineSlot` entry marks where the selected machine's screens go. Exactly one per layout.
- `capabilities` is written only by the machine itself (when it starts and when drives or sensors change).
- A `"portrait": null` or `"landscape": null` hides a widget in that orientation.
- Saving keeps the previous file as `layout.json.bak`.
- The agent validates every save: known widget types, inside the grid, no overlaps, sizes within min/max, settings
  that fit the registry, one `machineSlot`, Processes in the shared screens and one Resources per machine, unique
  screen ids. A bad save is refused with a clear message (`layout/model.py`, `check()`).
- The grid is checked as 4 × 8 / 8 × 4 (the Huawei). Other phone shapes (rows from the aspect ratio) are a backlog item.
- A file that fails these checks at start is never used or overwritten: it is kept as `layout.invalid-<time>.json`,
  and the agent uses `layout.json.bak` or the defaults.
- A new machine's Resources screen is built from its capabilities once they are known (e.g. Battery on a laptop).

## 7. Widgets

### 7.1 Version 1

| Widget | What it shows | Settings | Data | Sizes |
|---|---|---|---|---|
| **Clock** | Time in big digits with seconds; date with weekday and month | 12/24-hour, seconds on/off, date on/off, date format, colour, font (digital / plain) | Phone's own clock (works with no computer) | 2×1 – 8×8 |
| **Machine switcher** | **Only when both machines are on:** a button per machine with its connection (Wi-Fi/USB); tap to select. With one machine on: a small status line (`● Desktop · Wi-Fi`) or nothing | Show connection type; when only one is on: *Show status* / *Hide* | Phone (machine list, status) | 2×1 – 8×2 |
| **Weather** | Now: temperature, icon, description; high/low; next hours or days | °C/°F, days, hours or days | Phone asks Open-Meteo directly, every 15 min, cached | 1×1 – 8×4 |
| **Music** | Album picture, title, artist, app, progress bar, previous / play-pause / next, volume slider, mute | Show album picture, show volume, show app name | `media`, `volume` | 1×1 – 8×8 |
| **Process list** | Name, CPU %, memory, count; search; sort; group by name; tap → end process / end tree | Default sort, grouped, rows, show search | `processes` | 2×3 – 8×8 |
| **CPU** | Total %, per-core bars, clock, 60 s chart, temperature if known | Show cores, show chart | `cpu`, `temps` | 1×1 – 8×4 |
| **Memory** | Used / total, %, 60 s chart | Show chart | `memory` | 1×1 – 4×4 |
| **GPU** | Load %, memory, 60 s chart; on NVIDIA temperature, power, fan | Show chart, show extras | `gpu` | 1×1 – 8×4 |
| **Temperatures** | CPU package, hottest core, GPU, motherboard, drives; colour-coded | Which sensors, warn above °C | `temps`, `gpu` | 1×1 – 4×4 |
| **Disks** | Per drive: used / total bar, read / write speed | Which drives | `disks` | 2×1 – 8×4 |
| **Network** | Down / up speed, 60 s chart, local IP | Show chart, show IP | `network` | 1×1 – 8×4 |
| **Battery** | %, charging, time left (laptop) | — | `battery` | 1×1 – 2×2 |

Widgets that need computer data show "—" dimmed when no machine is connected; Clock, Weather and Machine switcher
keep working.

### 7.2 Backlog (rough order)

| Widget | Idea | Needs a computer? |
|---|---|---|
| Analog clock | Hands instead of digits | No |
| World clock | 2–4 cities | No |
| Timer / Pomodoro | Start, pause, ring | No |
| Stopwatch | Laps | No |
| Phone battery | The phone's own charge | No |
| Text / Label | A title or note, any size | No |
| Image | A picture uploaded in the editor | No |
| Calendar | Month view, today marked | No |
| Top processes | The 3–5 heaviest processes in a small tile | Yes |
| Volume | A standalone slider + mute | Yes |
| Media mini | Just previous / play-pause / next | Yes |
| System info | Computer name, Windows version, uptime, IP | Yes |
| Ping | Latency to a host, chart | Yes |
| Fan speeds | From LibreHardwareMonitor | Yes |
| Shortcut buttons | Open an app or website, send a key combination | Yes (runs things on the computer: confirmation option, care) |
| Both machines at a glance | CPU/RAM of both machines side by side | Yes (needs a second, light connection) |
| Clipboard | Last copied text | Yes (privacy: off by default) |

## 8. The widget registry

One file, `shared/widgets.json`, used by the agent (validation), the editor (palette, settings forms, size limits)
and the phone (copied into the app's assets by the build).

```json
{
  "type": "music",
  "name": "Music",
  "icon": "music_note",
  "category": "Media",
  "topics": ["media", "volume"],
  "needsMachine": true,
  "minSize": { "w": 1, "h": 1 },
  "maxSize": { "w": 8, "h": 8 },
  "defaultSize": { "w": 4, "h": 3 },
  "settings": [
    { "key": "showArt",    "label": "Show album picture", "type": "bool", "default": true },
    { "key": "showVolume", "label": "Show volume",        "type": "bool", "default": true }
  ]
}
```

Setting types: `bool`, `number` (min, max, step), `choice` (options), `text` (maxLength), `color` (`#RRGGBB`),
`sensors` (a list of sensor ids from the machine's capabilities; empty = automatic), `drives` (a list of drive
letters; empty = all).

**Adding a widget:**

1. Add an entry to `shared/widgets.json`.
2. Write `app/lib/widgets/<type>_widget.dart`: one Flutter widget taking its size class, settings and data.
3. Write `agent/hud/editor/previews/<type>.js`: an HTML preview with sample data.
4. If it needs new computer data: a provider in `agent/hud/providers/` and a topic ([AGENT.md §3](AGENT.md#3-topics)).

The settings form, size limits, topic subscription and validation all come from the registry.
