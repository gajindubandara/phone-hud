# Security

[Back to the plan](../PLAN.md)

HUD can show what runs on a computer and **end processes**, so it is built as if someone else were on the same
Wi-Fi. This document is the source of truth; [CONNECTION.md](CONNECTION.md) and [AGENT.md](AGENT.md) follow it.

## 1. What we protect against

| Who | What they could try | Protection |
|---|---|---|
| Another device on the home Wi-Fi (a guest, a hacked smart TV) | Read data, end processes, change screens | Pairing + per-phone key on every request; HTTPS with a pinned certificate; firewall rule for Private networks only (§3, §4) |
| Someone listening on the Wi-Fi | Read the key or the data | HTTPS (TLS) from version 1 (§4) |
| A fake "HUD" computer on the network | Trick the phone into sending its key | The phone pins each computer's certificate at pairing and refuses any other (§4) |
| A website open in the computer's browser | Use the editor or the API through the browser | Editor only from the computer itself, `Host` and `Origin` checks, editor token; no CORS headers (§5) |
| Another app on the phone | Use the USB tunnel (`127.0.0.1:47801` is reachable by every app on the phone) | Same key and pinned TLS as on Wi-Fi; the key lives in Android's Keystore (§3) |
| A lost or stolen phone | Keep using HUD | Remove the phone in the editor or tray: its key stops working at once |
| A guessed pairing code | Pair a strange device | Pairing only while you open it, 2 minutes, one use, 5 tries then a lock-out (§2) |
| A bad or huge request | Crash or slow the agent | Size limits, strict validation, rate limits (§6) |
| A mistake on the phone | End an important process | Protected names, pid + name check, confirmation (§7) |
| A poisoned download | A tampered library inside `HUD.exe` | Pinned versions with hashes, `pip-audit` before each release (§8) |
| Someone after your Discord account | Read the Discord app secret or tokens from HUD | Never sent to the phone or shown in the editor; sealed with DPAPI for your Windows user; only voice scopes (§6) |

**Not protected against:** malware already running on the computer as you (it can do what you can do anyway), and
someone with your unlocked computer.

## 2. Pairing

1. Pairing is **closed by default**. It opens only when you choose *Pair a phone* in the tray or the editor, and
   closes after 2 minutes or after one phone pairs.
2. The agent shows a **6-digit code** (from `secrets`, not `random`).
3. The phone connects over HTTPS and shows the computer's **certificate check code** (the first 8 characters of its
   fingerprint, e.g. `A1B2 C3D4`); the tray / editor shows the same. You compare them, then type the 6-digit code.
4. `POST /api/pair {code, device}` → the agent answers with a 256-bit key (`secrets.token_urlsafe(32)`) and saves
   only its SHA-256 hash, the device name and the pairing date.
5. The phone stores the key and the certificate fingerprint sealed with AES-GCM under a key kept in Android's
   Keystore (`MainActivity.kt`; own code instead of `flutter_secure_storage`, same protection, no plugin).

How it's built (phase 6, `auth.py`): the code is compared with `hmac.compare_digest`; a wrong code → `401`, the 5th
→ pairing locked (`429`) and a new code; pairing closed → `403`; 4 phones already → `409`. The code and keys are
never logged. `phones.json` (hashes, names, dates) gets the same user-only ACL as the private key. The tray's *Pair a
phone…* opens the editor's *Phones & pairing* dialog with pairing open; it shows the code, the check code and a
countdown, and lists the paired phones with *Remove*.

Limits: 5 wrong codes → pairing locked for 1 minute and the code is replaced; at most 4 paired phones.

## 3. Keys and requests

- Every request except `GET /api/info` and `POST /api/pair` needs `Authorization: Bearer <key>`; without it → `401`
  with `WWW-Authenticate: Bearer`, before the route is looked at (so unknown paths also say `401`).
- The agent hashes the presented key and compares with `hmac.compare_digest` (no timing leaks).
- 20 failed key checks from one address in a minute → that address gets `429` for 5 minutes, even with a right key.
- Keys never appear in logs, error messages, the editor or the layout file.
- Removing a phone (editor or tray) deletes its hash; its open stream is closed at once.
- `GET /api/info` reveals only the machine id, name, version and layout revisions.
- Every request on the phone listener is also refused if its `Host` is not one of this computer's addresses
  (`421`; the list is read again at most every 30 s when an unknown one turns up) or if it carries **any** `Origin`
  header (`403`: the phone app never sends one, a web page always does on a POST). A web page in a browser on the
  computer therefore can't reach the agent through DNS rebinding or a cross-site form, key or not.

## 4. Encryption (HTTPS with a pinned certificate)

- On first start the agent creates its own private key and a **self-signed certificate** (`cryptography` package;
  ECDSA P-256, valid 10 years) in `%APPDATA%\HUD\tls\`. The private key file gets an ACL for the current user only.
- `uvicorn` serves HTTPS on port 47801 (Wi-Fi and USB alike).
- The phone trusts **only** the certificate whose SHA-256 fingerprint it stored at pairing (Dart `HttpClient` with a
  `badCertificateCallback` that compares the fingerprint, nothing else). A different certificate → "This computer's
  identity changed: pair again".
- The editor is plain HTTP on `127.0.0.1` only (the browser would warn about a self-signed certificate; traffic
  never leaves the computer). Implemented as a second listener: `127.0.0.1:47803` for the editor, so the network
  listener has no editor routes at all.
- The phone's Android network security config **forbids cleartext** traffic everywhere (the phase 4 exception for
  `127.0.0.1` was removed in phase 6); Open-Meteo is HTTPS.
- How it's built (phase 6): `tls.py` reads the certificate on every start with the standard `ssl` module and imports
  `cryptography` only to make one. The phone's `agent_client.dart` uses a Dart `HttpClient` with an **empty** trust
  store, so every certificate goes to `badCertificateCallback`, which accepts only the pinned SHA-256. While
  pairing, the first certificate seen is pinned for that connection, so the code is sent to the same computer
  whose check code was shown. A refused certificate never reaches HTTP: the key is not sent.
- New certificate (e.g. after deleting `tls\`): every phone must pair again. Shown clearly in the tray.

## 5. The editor

- Separate listener on `127.0.0.1:47803`, never on the network.
- Answers only when the `Host` header is `127.0.0.1:47803` or `localhost:47803` (blocks DNS-rebinding).
- Changes (`PUT`, `POST`, `DELETE`) need `Origin: http://127.0.0.1:47803` (or `localhost`) **and** an
  `X-HUD-Editor` token the agent writes into the page when serving it. Another website can't read the token, so it
  can't make changes even from the same browser.
- No CORS headers are ever sent.
- How it's built (phase 5, `editor_server.py`): wrong `Host` → `421`; a foreign `Origin` on any request → `403`;
  changes without a same `Origin` or with a wrong token → `403`. The token is 32 random bytes
  (`secrets.token_urlsafe`), new each run, compared with `hmac.compare_digest`. Body limit 64 KB (1 MB for a layout
  save or import). Every answer carries a strict `Content-Security-Policy` (only the page's own files, no inline
  script; inline styles are allowed because GridStack places widgets with them), `X-Frame-Options: DENY`, `nosniff`, `no-referrer` and `no-store`. The page builds all its HTML with DOM
  calls and `textContent`, never `innerHTML`; GridStack 14 (vendored, hashes in `VERSION`) does the same.
- Phone keys are never accepted on the editor listener, and the editor token is never accepted on the phone
  listener.

## 6. Input handling

- Every JSON body is parsed by `pydantic` models with `extra="forbid"` (unknown fields rejected).
- Size limits: request bodies 64 KB; layout save/sync 1 MB; imported layout files 1 MB; images (backlog) 2 MB.
- The layout is validated before saving (types, grid, sizes, ids); text fields are length-limited and shown as text
  only (never as HTML) in the editor and the phone.
- At most 8 open streams per agent; extra connections are refused.
- The editor's game list (`PUT /api/editor/games`, 0.9.0): at most 100 exe names, each a plain file name ending in
  `.exe` (no path, no `\ / : * ? " < > |`), stored in settings.json; only compared with running programs' names,
  never started or opened.
- FPS (0.9.0): HUD opens RivaTuner's shared memory (`RTSSSharedMemoryV2`) **read-only** and bounds every read by
  the block's size; it never writes to it or to the game.
- **Discord voice** (0.9.1, reviewed 2026-12-11; AGENT §2.8):
  - The app is the user's own Discord application; HUD asks only for `rpc`, `rpc.voice.read` and
    `rpc.voice.write` (no messages, no friends, no guild lists). Discord shows its own Authorize window; nothing is
    granted without the user's click there.
  - The Client Secret and the tokens live only in `%APPDATA%\HUD\discord.bin`, sealed with DPAPI for the current
    Windows user (another user, or the file copied to another computer, can't open it). They never appear in logs,
    in the editor's answers (`hasSecret` only; the secret box is write-only) or on the phone. *Remove* deletes them.
  - The editor's Discord routes need the editor token like every editor change (§5); the id must be 15–22 digits,
    the secret 16–128 of `A–Z a–z 0–9 - _`.
  - Outbound: `https://discord.com/api/oauth2/token` at Connect and when the token is refreshed, and
    `https://cdn.discordapp.com/avatars/…` for the profile pictures of people in the call (the user's wish,
    2026-12-11): only ids and hashes that Discord itself listed for the current call (checked by pattern too), PNG
    only, 256 KB at most, so the phone can't make the agent fetch anything else. Certificates are checked against
    Windows' store; no key or token is sent to the picture server.
  - The phone gets names and states only (shown as text) and can mute, deafen, leave and rejoin the last channel,
    the same trust as the media keys. It cannot pick another channel or send anything to Discord.
  - What comes from the pipe is bounded: frames over 1 MB drop the connection, at most 25 people, names cut to 32
    characters, unknown fields ignored. A program that fakes Discord's pipe is malware already running as the user
    (out of scope, §1); it would still never get the secret or tokens except the access token, which
    `AUTHENTICATE` sends to whatever holds the pipe, as every Discord RPC client does.
- No endpoint runs commands or opens files from a path the phone sends. (Shortcut buttons, in the backlog, will need
  an allow-list set in the editor, never commands typed on the phone.)

## 7. Ending processes

- Protected names are never ended (AGENT §2.4); `explorer` needs a second confirmation.
- The phone sends pid **and** name; mismatch → `409`.
- The confirmation on the phone names the process and the machine.
- The agent runs as a normal user: it cannot end administrator or system processes, by design. It never asks for
  admin rights at run time.
- Every end request is written to `hud.log`: time, phone name, pid, name, result.

## 8. Supply chain and updates

- `requirements.txt` pins exact versions **with hashes**; installs use `pip install --require-hashes`.
- `pip-audit` runs before each release; a known vulnerability blocks the release.
- Flutter packages: versions pinned in `pubspec.lock` (committed); `flutter pub outdated` checked before releases.
- GridStack.js is copied in at a fixed version; its SHA-256 is noted in `vendor/gridstack/VERSION`.
- **Update checks, never forced** (2026-12-12, 0.10.0; replaces "no automatic updates"). Once a day (first a
  minute after start) each app reads `latest.json` from the repo's latest GitHub release. Nothing installs until the
  user taps **Update**; **Later** hides that version.
  - **Computer:** `latest.json` must carry a valid **Ed25519 signature** (`latest.json.sig`) by the release key, whose
    public half is built into HUD (`updates.py`); the private half lives only in `%USERPROFILE%\.hud-signing`
    (back it up; lose it and users must update by hand once). The installer's name must be
    `HUD-Setup-x.y.z.exe`, its size and SHA-256 must match the signed file, size ≤ 200 MB, download only from
    `github.com/gajindubandara/phone-hud`. A version is offered only if newer. Then it runs silently as the user (no
    admin), keeping settings (the uninstall prompt defaults to *No*).
  - **Phone:** `latest.json`'s APK name, size and SHA-256 are checked after the download (into the app's private
    `files/updates`), then **Android's own install screen** opens; Android installs it only if it is signed with the
    same key as the installed app, which is the real guard (the phone does not check the Ed25519 signature).
  - Settings page: an "Updates" card with *Check for updates automatically* (`updates` in settings.json).
- The APK is signed with your own key, kept outside the project folder and backed up.

## 9. Network exposure

- Network listener: TCP 47801 (HTTPS) and UDP 47802 (discovery), with firewall rules for **Private** networks only.
- Editor listener: `127.0.0.1:47803` only.
- Setting **Wi-Fi access: off** makes the agent listen on `127.0.0.1` only (USB-only use) and stop the beacon.
- The discovery beacon contains only `app`, `id`, `name`, `port`, `v`. Probes get at most one answer per address
  per second; packets over 512 bytes are ignored.
- On the laptop (2026-12-10) the Wi-Fi is set to **Public** and an older firewall rule (not made by HUD) lets
  `python.exe` accept connections on Public networks, so the development agent is reachable on any Wi-Fi. HUD
  still needs a key for everything; `HUD.exe` (phase 7) gets its own Private-only rules.
- `install-agent.ps1` adds four inbound rules in the group `HUD`: allow `HUD.exe` (in `%LOCALAPPDATA%\HUD\app`) on
  the **Private** profile, one port each (TCP 47801, UDP 47802); block `HUD.exe` on Public and Domain; block HUD's
  `adb.exe` on every profile (the USB tunnel runs on the computer's loopback, which the firewall doesn't filter).
  `uninstall-agent.ps1` removes them. They are the only changes that need an admin prompt.
- **Windows' "Allow access?" prompt** (found 2026-12-11): when a program listens and no rule covers the current
  network, Windows asks, and *Allow* adds rules that open **Public** networks. That had happened for `HUD.exe` and its
  `adb.exe` on the laptop (Public Wi-Fi). Now every profile has a rule, so Windows doesn't ask, and the install script
  removes rules for programs in HUD's folder that aren't its own.
- USB: the agent runs only `adb track-devices` and `adb -s <serial> reverse tcp:47801 tcp:47801`; the tunnel ends on
  the phone's `127.0.0.1`, so it adds no listener on the computer. The phone trusts what answers there only if its
  certificate is one it paired with. `adb` is Google's platform-tools copy: the published installer doesn't carry it
  but downloads `platform-tools_r37.0.4-win.zip` from `dl.google.com` at install time, only when the user ticks *USB
  cable support*, and refuses it unless its SHA-256 matches the one pinned in `hud-setup.iss` (2026-12-12); only
  `adb.exe`, its two DLLs and `NOTICE.txt` are kept. The local zip still bundles the SDK's copy.

## 10. Phone app

- Permissions: `INTERNET`, `ACCESS_NETWORK_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, `WAKE_LOCK` (2026-12-11: to
  turn the screen on when the light comes back) and `REQUEST_INSTALL_PACKAGES` (2026-12-12: to open Android's install
  screen for a checked update, §8; the user also allows *Install unknown apps* for HUD once). The update file is
  shared with the installer through a non-exported `FileProvider` limited to `files/updates`. Nothing else (the top bar's battery level comes from Android's
  battery broadcast, which needs no permission; 2026-12-11).
- **Screen off in the dark** (2026-12-11): HUD asks to be a device admin with **one** power, "lock the screen"
  (`res/xml/device_admin.xml`, `force-lock`), granted by the user in Android's own dialog and removable in the
  phone's security settings. After a light wake-up HUD shows **over the lock screen** (like an alarm clock) until it
  leaves the screen; a screen turned on by hand shows the lock screen as always. **Changed 2026-12-12 (0.11.0):**
  when the phone has **no secure lock** (swipe only, `KeyguardManager.isDeviceSecure` false), HUD is over the lock
  screen after *every* wake-up (power button, Huawei's double-tap-to-wake, light), because a swipe hides nothing. With
  a PIN, pattern or password it stays as described here. The same lock-the-screen power serves the double tap on
  Home and the heat guard (SCREENS-AND-WIDGETS §5); no new permission. So while HUD is shown after a
  light wake-up, someone at the desk can use HUD's controls (music, ending processes) without unlocking: the same as
  the phone's normal state (HUD keeps the screen on and unlocked). The light-check receiver is not exported.
- Keys and fingerprints sealed with an Android Keystore key (`MainActivity.kt`); layout and weather caches in the
  app's private folder.
- `android:allowBackup="false"`, so keys don't go to cloud backups.
- Release builds are obfuscated (`--obfuscate`).

## 11. Security checks

Automated (`pytest`, run in every phase from 6; `agent/tests/test_security.py`, 19 tests, plus the editor's in
`test_editor.py`):

- requests without a key, with a wrong key, with a removed phone's key → `401`
- pairing closed → `403`; wrong code ×5 → lock-out; code reuse → refused
- editor listener: foreign `Host`, foreign `Origin`, missing token → refused
- oversized bodies, unknown fields, invalid layouts → refused
- protected process names and pid/name mismatch → refused

Manual, before version 1:

- [x] From another device on the Wi-Fi: `https://<pc>:47801/api/processes` without a key → `401` (phase 8, the
      phone's `curl`; a wrong key → `401` too)
- [x] From another device: `http://<pc>:47803/` → no answer (phase 8)
- [x] On a Public network: the phone cannot reach the agent (phase 8, after the firewall fix in §9; before it,
      Windows' prompt had opened Public networks)
- [x] Replace the agent's certificate → the phone refuses and asks to pair again (phase 6: "pair again"; back on the
      old certificate it reconnected by itself)
- [x] Remove the phone in the editor → the phone shows "not paired" within seconds (phase 6: under 3 s)
- [x] `hud.log` contains no keys or codes (phase 6)
