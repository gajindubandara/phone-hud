# Connection

[Back to the plan](../PLAN.md)

## 1. Ports

| Port | Protocol | Use |
|---|---|---|
| 47801 | TCP (HTTPS, pinned certificate) | Phone API (Wi-Fi and USB) |
| 47802 | UDP | Discovery on the home network |
| 47803 | TCP (HTTP), `127.0.0.1` only | The screen editor; never reachable from the network |

Security details for everything below: [SECURITY.md](SECURITY.md).

## 2. Finding computers on Wi-Fi

1. Each agent sends a small UDP broadcast every 3 seconds on port 47802:
   `{"app":"hud","id":"<agent id>","name":"Desktop","port":47801,"v":1}`
2. The phone also sends a probe broadcast when the app opens; every agent answers at once.
3. Some networks drop broadcasts in both directions (the user's Wi-Fi repeater does: found 2026-12-10), while direct
   packets pass. So the phone's probe also goes **directly to every address of its /24 Wi-Fi network** (254 packets
   of 23 bytes), at most every 30 s and only while looking (pairing page open, or the selected computer not
   answering); a computer found that way is asked again every few seconds while the page is open.
4. The phone remembers each machine's last address and tries it directly. A typed address (phone settings →
   *Advanced*) is the last resort. Order of tries when connecting: USB (`127.0.0.1:47801`), the address from the
   beacon, the last address, the typed one; the `id` in `/api/info` must match.
5. Android delivers broadcasts reliably only to an app holding a `WifiManager.MulticastLock`: `MainActivity.kt` holds
   it only while the app is on screen.

The `id` is a random value the agent creates once and saves, so the phone recognises a machine when its IP changes.

## 3. USB

1. The agent (`usb.py`) watches for phones with `adb track-devices`. It uses the `adb` bundled next to `HUD.exe`
   (`tools\adb`), else the one on `PATH`, else the Android SDK's; no `adb` → no USB, nothing else changes.
   `settings.json` `"usb": false` turns the watcher off.
2. When an authorised phone appears, the agent runs `adb -s <serial> reverse tcp:47801 tcp:47801`. If `adb` stops,
   the agent starts it again after 5 s. The log names a phone only by the last 4 characters of its serial.
3. On the phone, `https://127.0.0.1:47801` now reaches that machine through the cable.
4. Every 5 s the phone asks `127.0.0.1:47801/api/info` who is on the cable (skipped while its open connection is that
   cable). The answer is trusted only if the certificate is one the phone paired with; the `id` says which machine.
5. A cable already in when the app starts does not count as "plugged in"; a new machine at the other end does.
6. When the cable reaches the selected machine but the phone is connected to it over Wi-Fi, the phone moves the
   connection to the cable.

## 4. Choosing the machine

The phone keeps **one selected machine**. All computer widgets show that machine's data, and its own screens are the
ones shown ([SCREENS-AND-WIDGETS.md §4](SCREENS-AND-WIDGETS.md#4-shared-screens-and-per-machine-screens)).

**The machine switcher** (a widget, on Home under the clock by default) appears **only when two or more paired
machines are on**:

```
Both on:          [● Desktop · USB]   [● Laptop · Wi-Fi]      ← tap to switch; selected one highlighted
Only one on:      ● Desktop · Wi-Fi                           ← just a small status line, nothing to tap
None on:          ○ No computer                               ← small status line
```

- When only one machine is on, the phone selects it by itself, so there is nothing to choose; the widget shrinks to a
  one-line status (or shows nothing, if its *When only one is on* setting is *Hide*).
- Machines that are off are not shown as buttons.
- The phone checks the machines it isn't using with a light `GET /api/info` every 5 seconds, only to keep the dots
  right; data comes only from the selected one.

**Rules:**

```
App start            → select the last selected machine if it answers,
                       else the only one that answers,
                       else none ("No computer": cached layout, computer widgets show "—")
Tap in the switcher  → select that machine (saved as "last selected")
USB cable plugged in → select the machine at the other end of the cable (once; you can still switch away)
Selected machine stops answering for 8 s
                     → select the other machine if it answers, else "No computer";
                       when the last selected machine comes back, switch back to it
```

- Selecting another machine closes the old stream and opens one to the new machine; the screens after the
  `machineSlot` change to the new machine's.
- A machine is "on" if it answered within the last 12 s (the selected one: while its stream is open).
- Not built: an unpaired machine is not shown in the switcher; pair it from the pairing page.
- Measured in phase 7 with a 10 s wait: moved to the other machine after about 15 s (the 5 s checks add up to 5 s),
  back within 6 s. The wait is now 8 s.

## 5. Pairing and security

The agent can end processes, so nothing works until a phone is paired. Full rules: [SECURITY.md](SECURITY.md).

1. On the computer, choose *Pair a phone…* (tray: opens the editor's *Phones & pairing* dialog with pairing open).
   Pairing stays open for 2 minutes.
2. On the phone: tap the "not paired" status line (or long press → settings → *Pair with a computer*); pick the
   computer found on Wi-Fi, *Over the USB cable*, or type its address.
3. Both screens show the computer's **certificate check code** (`A1B2 C3D4`); you check they match.
4. The computer shows a **6-digit code**; you type it on the phone.
5. The phone receives a personal **key** and remembers the computer's **certificate**. From then on every request is
   encrypted (HTTPS) and carries the key; a phone without a valid key gets `401`.

- The editor lists paired phones and can remove one; its key stops working at once and the phone shows "not paired"
  within seconds (its stream is closed). A changed certificate shows "pair again" on the phone.
- The agent keeps idle connections 65 s, the phone 30 s, so the phone never reuses a connection the agent closed.
- Firewall rules: **Private** networks only, TCP 47801 and UDP 47802.

## 6. Layout sync

Both agents and the phone each hold a copy of the layout document. It is split into **sections**: `shared` and one
per machine (`machines.<id>`). Each section has `revision`, `updatedAt` and `updatedBy`.

**Editing:** saving in the editor bumps only the changed section's revision (to one more than the highest it has
seen) and stamps the time and the machine id. Several changed sections (for example a screen moved from shared to a
machine) are checked and saved together, all or nothing. If a section changed on another machine since the editor
loaded it, the editor asks before overwriting it.

**Editing on the phone:** only the theme (SCREENS-AND-WIDGETS §5). The phone writes a new revision of `shared`
(`updatedBy: "phone"`, its UTC time), keeps it, and syncs it to the connected computer at once; a computer that is
off gets it at the next connection, like any newer section.

**Phone size:** after connecting, the phone sends `POST /api/phone/hello` with its screen size, so the editor's phone
frame has the real shape.

**Merging** (the same code on the agent, `layout/sync.py`, and the phone, `layout_sync.dart`):

```
for each section:
    keep the one with the higher revision
    same revision but different content → keep the later updatedAt
    still equal                          → keep the one whose updatedBy sorts first
```

**When copies meet:**

1. The phone connects to a machine → `POST /api/layout/sync` with all its sections → the agent keeps the newer ones,
   answers with those it has newer → the phone keeps those. Both now match.
2. Someone saves in the editor while the phone is connected → `layout` event → the phone fetches and merges at once
   (live preview).
3. The phone later selects the other machine → step 1 again, so it carries the change across.

**Consequences:**

- Editing the laptop's screens on the desktop while the laptop is off is fine: the phone takes the change to the
  laptop next time it connects there.
- The phone always has the newest sections it has seen, so it can draw screens with no computer on.
- If the same section is edited on both machines before the phone carries either change, the later edit wins; the
  editor that lost shows "Replaced by a newer version from Laptop" on its next sync. Rare for one person; acceptable
  for version 1. Each agent keeps `layout.json.bak`.
- `capabilities` inside a machine's section are written only by that machine. When another computer saves that
  section, the machine's own copy of `capabilities` is kept during the merge, with a new revision so the phone
  takes the corrected section back. A change of capabilities (drive added, LibreHardwareMonitor started) also bumps
  the machine's revision; they are read at every start.

Backlog: agents syncing directly with each other on the LAN (they already hear each other's discovery beacons), so
the phone isn't the only carrier.
