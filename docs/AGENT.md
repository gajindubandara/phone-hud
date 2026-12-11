# The agent

[Back to the plan](../PLAN.md)

The Python program on each computer. Technology and packages: [ARCHITECTURE.md §2](ARCHITECTURE.md#2-agent-python-313).

## 1. API overview

All responses are JSON unless marked. The agent has **two listeners**:

| Listener | Address | Serves |
|---|---|---|
| Phone | `https://0.0.0.0:47801` (pinned self-signed certificate) | §1.1 – §1.3; every route except `info` and `pair` needs the phone's key |
| Editor | `http://127.0.0.1:47803` | §1.4 only; never reachable from the network |

Security rules: [SECURITY.md](SECURITY.md).

### 1.1 Connection and pairing

| Method and path | Who | Returns / does |
|---|---|---|
| `GET /api/info` | anyone | `{id, name, version, sharedRevision, machineRevision, pairing}` (`pairing`: open now) |
| `POST /api/pair` | anyone | body `{code: 6 digits, device: 1–40 chars}` → `{key, phoneId, machine: {id, name}}`; `403` closed, `401` wrong code, `429` locked, `409` 4 phones already |
| `POST /api/phone/hello` | phone | body `{width, height, pixelRatio, orientation, appVersion}`; the editor uses the size |

### 1.2 Layout

| Method and path | Who | Returns / does |
|---|---|---|
| `GET /api/layout` | phone | The whole layout document |
| `POST /api/layout/sync` | phone | body: the phone's sections with their revisions → the agent stores the newer ones and answers with the sections it has newer ([CONNECTION.md §6](CONNECTION.md#6-layout-sync)) |

### 1.3 Data and control

| Method and path | Who | Returns / does |
|---|---|---|
| `GET /api/stream?topics=…` | phone | Server-sent events for the listed topics, plus `layout` when a section changes |
| `GET /api/processes?sort=cpu\|mem\|name&group=0\|1` | phone | List of processes |
| `POST /api/processes/{pid}/end` | phone | body `{name, tree}` → ends it; `409` if the name no longer matches; `403` if access is denied |
| `GET /api/media/art?id=…` | phone | Album picture (bytes) |
| `POST /api/media/{play\|pause\|toggle\|next\|previous}` | phone | Media control |
| `POST /api/media/seek` | phone | body `{position}` (if the app supports it) |
| `POST /api/volume` | phone | body `{level 0–100}` or `{muted}` |
| `POST /api/discord/{mute\|deaf}` | phone | body `{on}`: mute or deafen yourself in Discord (0.9.1, §2.8) |
| `GET /api/discord/avatar?user=…&hash=…` | phone | A 64 px profile picture of someone in the call (PNG); `404` for anyone else |
| `POST /api/discord/{leave\|rejoin}` | phone | Leave the voice channel / go back to the one left last; `409` when Discord isn't connected |

### 1.4 Editor

| Method and path | Returns / does |
|---|---|
| `GET /editor/` | The editor page (the per-run token is written into it); `/` redirects here |
| `GET /editor/{file}` | Editor and GridStack files (`.js .css .svg .png .ico`), read once and served from memory |
| `GET /api/editor/info` | `{id, name, version}` of this machine |
| `GET /api/editor/layout` | The layout document |
| `PUT /api/editor/layout` | body `{shared?, machines?: {id: section}}`: the changed sections, checked and saved together (all or nothing); `422 {detail, problems}` if invalid. Only sections whose content changed get a new revision |
| `GET /api/editor/widgets` | The widget registry |
| `GET /api/editor/phone` | The last phone's size (from `/api/phone/hello`), for the phone frame |
| `GET /api/editor/builtin/{processes\|resources\|home}` | A fresh copy of a pre-built screen (`resources?machine=` for that machine's defaults); the editor puts it in place of the old one, nothing is saved until Save |
| `GET /api/editor/weather/search?q=…` | City search (Open-Meteo geocoding, 2–80 characters, `502` if it fails) |
| `GET /api/editor/export`, `POST /api/editor/import` | Layout file download / upload (upload checked like a save, 1 MB limit) |
| `GET /api/editor/diag` | The same report as `/api/diag` (agent RAM/CPU/threads, streams, topics), for the Diagnostics dialog |
| `GET /api/editor/pairing` | `{open, code, secondsLeft, lockedSeconds, lastPaired, phones, maxPhones, checkCode}` |
| `POST /api/editor/pairing/open`, `…/close` | Open pairing for 2 minutes (new code) / close it |
| `GET /api/editor/games`, `PUT /api/editor/games` | The user's game list, Game Bar's names and the game playing now (§2.6) |
| `GET /api/editor/discord`, `PUT …`, `DELETE …` | Discord set-up (§2.8): `{clientId, hasSecret, user, redirect, status}` (never the secret or tokens); PUT `{clientId, clientSecret?}`; DELETE forgets it all |
| `POST /api/editor/discord/connect` | Asks Discord (a window in the Discord app); waits up to 2 min for Authorize, then swaps the code for tokens |
| `GET /api/editor/update` | `{current, available, latest{version,date,notes}, status, error, checked, auto, later}` (`updates.py`, SECURITY §8) |
| `POST /api/editor/update/check`, `…/install`, `…/later`, `…/auto` | Check now; download, verify and run the installer (`409` if nothing newer); hide this version; `{on}` turns the daily check on or off |
| `GET /api/editor/phones`, `DELETE /api/editor/phones/{id}` | Paired phones `{id, name, paired, seen}` (never the hash), remove one: its key stops at once and its stream ends |

Every phone route (§1.1–1.3) except `/api/info` and `/api/pair` needs the phone's key ([SECURITY.md §3](SECURITY.md#3-keys-and-requests)).
The `/dev` test page of phases 1–2 is gone: it could not send a key, and the editor's Diagnostics replaced it.

## 2. Data sources

### 2.1 Resources

| Data | Source |
|---|---|
| CPU % and clock | `psutil.cpu_percent(percpu=True)`, `cpu_freq()` |
| RAM | `psutil.virtual_memory()` |
| GPU load (any GPU) | Windows counter `GPU Engine(*)\Utilization Percentage` via `win32pdh`, summed per adapter |
| GPU memory | Counters `GPU Adapter Memory(*)\Dedicated Usage` / `Shared Usage` |
| NVIDIA extras | `nvidia-ml-py`: temperature, power, fan, VRAM |
| Disks | `psutil.disk_usage()`, `disk_io_counters(perdisk=True)` |
| Network | `psutil.net_io_counters()`, difference per second; local IP from `psutil.net_if_addrs()` |
| Battery | `psutil.sensors_battery()` |
| Uptime | `psutil.boot_time()` |

### 2.2 Temperatures

Windows has no safe built-in way to read CPU temperature; it needs a hardware driver. HUD does not install one.

| Temperature | Desktop (NVIDIA) | Laptop (Intel) |
|---|---|---|
| GPU | ✅ always, through NVML | Only with LibreHardwareMonitor |
| CPU, cores, motherboard, drives | Only with LibreHardwareMonitor | Only with LibreHardwareMonitor |

**LibreHardwareMonitor** (free, open source) has its own driver and a small web server:

1. Install it and set it to start with Windows (run as administrator, for the sensors).
2. *Options › Remote Web Server*: on, port 8085.
3. HUD reads `http://127.0.0.1:8085/data.json` every 2 s and lists its sensors in the machine's `capabilities`.

Without it, the Temperatures widget shows what it has and the editor explains how to get the rest. The CPU card
shows the CPU package temperature and the GPU card the GPU's (NVML first, else LibreHardwareMonitor's "GPU Core") as
a tag when there is one.

### 2.3 Music

Windows' media session API (`GlobalSystemMediaTransportControlsSessionManager`, through the `winrt` packages), the
one behind the volume pop-up's media controls: works with Spotify, browsers, VLC and other apps that appear there.
Volume through `pycaw` (default output device). The phone moves the progress bar itself between updates.

### 2.4 Processes

- The list comes from one `NtQuerySystemInformation(SystemProcessInformation)` call (`providers/winproc.py`), the
  way Task Manager reads it: ~4 ms for 350 processes, no access rights needed. Memory is the private working set
  (Task Manager's *Memory* column).
- CPU % per process: the change in CPU time between two snapshots (keyed by pid + creation time), divided by the
  number of cores (100 % = the whole CPU, like Task Manager).
- Protected names are never ended: `System`, `Idle`, `Registry`, `csrss`, `wininit`, `winlogon`, `services`, `lsass`,
  `smss`, `svchost`, `dwm`, `fontdrvhost`, and `HUD` itself. `explorer` gets an extra warning instead.
- The phone sends both pid and name; the agent refuses if they no longer match (pids get reused).
- Ending: `terminate()`, wait up to 3 s, then `kill()`. A tree ends the children first.
- The agent runs as a normal user: programs running as administrator can't be ended, and the phone says so.
- The confirmation on the phone names the process **and the machine**.

### 2.5 Weather

- The location is set in the editor (city search via Open-Meteo geocoding, or latitude/longitude) and stored in the
  shared section, so both machines and the phone have it.
- The **phone** fetches the forecast from Open-Meteo directly every 15 minutes (no key), so weather works with no
  computer on; the last result is cached. Only the coordinates are sent to Open-Meteo.

### 2.6 Games

`providers/game.py` (topic `game`, every 2 s, about 0.1–0.6 ms): the foreground window's process is a game when it
is in the user's own list (settings.json `games`, exe names, set in the editor's *Games*), Windows' Game Bar knows it
(`HKCU\System\GameConfigStore\Children`, `MatchedExeFullPath`, read every 10 min), it lives in a game library
folder (Steam `steamapps\common`, Epic, Xbox, GOG, Riot, EA, Ubisoft, Battle.net), or it runs fullscreen with
Direct3D (`SHQueryUserNotificationState`). Launchers, browsers, players, chat apps and Windows' own programs never
count (`NOT_GAMES`), unless the user lists them. A found game stays "playing" while its process runs (held by a
handle, so a reused pid can't fool it), even behind other windows. Only the window title (the game's name) and the
exe name leave the computer.

**FPS** (`providers/rtss.py`): while a game runs, its frame rate comes from RivaTuner Statistics Server (installed
with MSI Afterburner), which measures every 3D app for its overlay and publishes the numbers in the shared memory
block `RTSSSharedMemoryV2`. HUD maps it read-only and reads only the header, each entry's process id and the game's
entry (the block's entries are large), every 2 s: fps = 1000 · frames / (time1 − time0), the overlay's number. No
driver, no admin, no injection; without RTSS the block does not exist and `fps` is null. Measuring it ourselves
(PresentMon, ETW) was the other option: it needs admin rights or the "Performance Log Users" group and costs CPU
while gaming (decided with the user, 2026-12-11).

### 2.7 Capabilities

`providers/capabilities.py` writes this machine's `capabilities` into its own section at start and when they change
(drive added, LibreHardwareMonitor started): GPU kind, battery present, drive letters, sensor ids and names. The
editor uses them for pickers, also when editing this machine from the other computer.

### 2.8 Discord voice

`providers/discord.py` (topic `discord`, 0.9.1): the voice channel you are in on this computer's Discord app, who is
there, who talks, your mute and deafen, and the connection's ping, through **Discord's local RPC** (the named pipe
`\\.\pipe\discord-ipc-N` the Discord app opens). Voice over RPC needs the scopes `rpc`, `rpc.voice.read` and
`rpc.voice.write`, which Discord gives only to approved apps, their owner and up to 50 testers; so every user makes
their **own** Discord application once (SETUP §4.1) and enters its Client ID and Secret in the editor's *Discord*.

- **Connect** (editor): handshake, `AUTHORIZE` (Discord shows its own window; the user clicks Authorize), the code is
  swapped for tokens at `https://discord.com/api/oauth2/token` with redirect `http://127.0.0.1` (must be listed in
  the app's OAuth2 page). Id, secret and tokens are kept in `%APPDATA%\HUD\discord.bin`, sealed with DPAPI for the
  Windows user. The token is refreshed a day before it ends, or when Discord refuses it.
- **While the topic runs** (Home on screen): one thread `hud-discord` holds the pipe: `AUTHENTICATE`, subscribe
  `VOICE_CHANNEL_SELECT`, `VOICE_SETTINGS_UPDATE`, `VOICE_CONNECTION_STATUS`, and per channel `VOICE_STATE_*` and
  `SPEAKING_START/STOP`. It looks for frames every 150 ms (`PeekNamedPipe`; nothing waits on the pipe) and wakes the
  hub on each change, so speaking shows within about 0.2 s. Without Discord or a set-up it looks again every 10 s.
  The thread and pipe close with the topic.
- **Content:** `state` (`voice`, `idle`, `setup`, `closed`), `guild`, `channel`, `link` (Discord's voice
  connection state), `ping` (ms), `mute`, `deaf` (yours), `rejoin` (a channel to go back to), `people` (up to 25:
  `id`, `name` (nick, display name or user name, 32 characters), `avatar`, `me`, `speaking`, `mute`, `deaf`; you first).
- **Controls:** `SET_VOICE_SETTINGS {mute|deaf}`, `SELECT_VOICE_CHANNEL {channel_id: null}` to leave, and the last
  channel's id to rejoin.
- **Profile pictures** (the user's wish, 2026-12-11): each person carries `avatar` (Discord's picture hash, checked
  `(a_)?` + 32 hex, or null). `GET /api/discord/avatar?user=&hash=` answers only for someone in the call now: the
  agent fetches `https://cdn.discordapp.com/avatars/{user}/{hash}.png?size=64` once (6 s timeout, PNG only, at most
  256 KB, 2 at a time, in their own threads), keeps the last 40 in memory and serves them with a day's cache (a new
  picture has a new hash). People without a picture, or until it loads, show their initials.

## 3. Topics

The phone subscribes only to the topics the **screen on display** needs (each widget lists its topics in the
registry). Nothing else is collected.

| Topic | Rate | Content |
|---|---|---|
| `cpu` | 1 s | total %, per core %, clock |
| `memory` | 2 s | used, total |
| `gpu` | 1 s | load %, memory; NVIDIA: temperature, power, fan |
| `temps` | 2 s | sensors from LibreHardwareMonitor |
| `disks` | 2 s | per drive: used, total, read and write speed |
| `network` | 1 s | down and up speed, local IP |
| `battery` | 30 s | %, charging, time left |
| `processes` | 2 s | the list (only with a Process list on screen) |
| `media` | on change; position every 1 s while playing | title, artist, album, app, playing, position, duration, artId |
| `volume` | on change | level, muted |
| `game` | 2 s | active, name, exe, since, fps (0.9.0; an older agent refuses the topic, so the phone asks only 0.9.0+) |
| `discord` | on change | state, guild, channel, link, ping, mute, deaf, rejoin, people (0.9.1, §2.8; the phone asks only 0.9.1+) |
| `system` | 60 s | computer name, Windows version, uptime |

### 3.1 Stream format

`GET /api/stream?topics=cpu,memory` answers with server-sent events, one `event:` per topic, `data:` a JSON
object. **Each event is a patch:** only the top-level keys that changed since the last reading. A value that is a
dict is patched one level down (only new or changed entries; nothing is removed by a patch); lists and plain values
are replaced whole. On subscribing, the first event of each topic is the full reading. A `: keep-alive` comment
comes every 15 s when nothing else is sent. Unknown topics → `400`; more than 8 open streams → `503`.

| Topic | Fields (units) |
|---|---|
| `cpu` | `total` (%), `cores` ([%], whole numbers), `mhz` (current clock, from `% Processor Performance` × base clock) |
| `memory` | `used`, `total` (MB), `pct` |
| `gpu` | `name`, `load` (% of the busiest adapter), `ded`, `shr` (MB, adapter using the most memory), `adapters` ([{`id`, `load`, `ded`, `shr`}]); NVIDIA only: `nv` ([{`name`, `temp` °C, `power` W, `fan` %, `load` %, `used`, `total` MB}]; a reading the card doesn't support is `null`) |
| `disks` | `drives` ([{`mount`, `used`, `total` GB}]), `io` ([{`disk`, `read`, `write` KB/s}] per physical disk) |
| `network` | `down`, `up` (KB/s, all interfaces), `ip` (address of the default-route interface) |
| `battery` | `present`; if present: `pct`, `plugged`, `secsLeft` (`null` when charging or unknown) |
| `processes` | `rows` ([[pid, cpu %, private working set MB]], by CPU), `names` ({"pid": name}, a dict, so only new ones are sent; the phone drops names whose pid left `rows`) |
| `system` | `name`, `os`, `uptime` (s) |
| `temps` | `available` (LibreHardwareMonitor reachable), `sensors` ([{`id`, `name`, `hw`, `c` °C}]). When unavailable it is probed again every 30 s |
| `media` | `active`; if active: `app`, `title`, `artist`, `album`, `artId` (or `null`), `playing`, `position`, `duration` (s, `null` if the app gives none), `can` ({`play`, `pause`, `next`, `previous`, `seek`}). Sent on change and every second while playing (position moves) |
| `volume` | `level` (0–100), `muted`, `device` (default output's name). Sent on change |
| `game` | `active`; if active: `name` (window title, at most 60 characters), `exe`, `since` (Unix seconds), `why` (`list`, `gamebar`, `library`, `fullscreen`), `fps` (whole frames per second from RTSS, or `null`) |

Media and volume are event-driven: Windows callbacks wake the topic, so changes arrive at once. `GET /api/media/art?id=`
→ JPEG ≤ 300 px (the id is a hash of the picture itself; the last 4 pictures are kept). The picture is read again on every change and 2, 5, 10 and 20 s after a new song: Chrome (Spotify on the web) first gives its own logo and the cover later, without an event. Media controls answer
`{ok}` with `200`, or `409` when there is no session or the app refused. `POST /api/volume` answers with the new
state. `GET /api/capabilities` → `{gpu, gpus, cores, battery, drives, sensors: {available, list}, media, volume}`
(phase 3 moves it into the machine's layout section).

`GET /api/processes?sort=cpu|mem|name&group=0|1` → `{cols, rows}`: `cols` `["pid","name","cpu","mem"]`, or grouped
by name `["pids","name","cpu","mem","count"]`.

`POST /api/processes/{pid}/end` → `{detail, ended: [pids]}` with `200` ended, `404` gone, `409` name mismatch,
`403` protected or access denied.

`GET /api/layout` → the whole layout document. `POST /api/layout/sync` with `{shared, machines}` (the phone's
sections; body up to 1 MB) → the agent checks every section, keeps the newer ones and answers `{shared?, machines}`
with the sections it has newer or the phone lacks; `422 {problems}` if any section breaks a rule (nothing is stored).
Every open stream gets a `layout` event `{shared: rev, machines: {id: rev}}` when a section changes. `GET /api/info`
also gives `sharedRevision` and `machineRevision`.

`GET /api/diag` → HUD's own CPU %, RAM, threads, open streams, and per topic: running, subscribers, samples,
errors, last and max sample time (ms, measured in the pool thread). Moves to the editor listener in phase 5.

## 4. Editor security

The editor has its own listener on `127.0.0.1:47803`, so the network listener has no editor routes at all. It checks
the `Host` and `Origin` headers and needs a per-run token on every change. Details: [SECURITY.md §5](SECURITY.md#5-the-editor).

## 5. Performance

Budgets and techniques (samplers start only when subscribed, one sampler per topic, event-driven media, lazy imports):
[PERFORMANCE.md](PERFORMANCE.md).
