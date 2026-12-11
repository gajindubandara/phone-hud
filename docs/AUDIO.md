# Phone as speaker and mic (plan)

[Back to the plan](../PLAN.md)

The user's wish (2026-12-11): hear the computer on the old phone and talk through the phone's mic, with a choice of
**speaker, mic or both**. This page is the plan; nothing of it is built yet ([ROADMAP](ROADMAP.md) phase 10).

## 1. What it does

| Choice | What happens |
|---|---|
| **Speaker** | Sound meant for the phone plays on the phone instead of the computer |
| **Mic** | The phone's mic is the computer's mic (for Discord) |
| **Both** | The phone is a small speakerphone for calls |

- **Turned on only on the phone**, by a tap: on the Voice panel (two small buttons, "🔈 on phone" and "🎙 on phone")
  and in the phone's Settings (*Phone as speaker and mic*: Off, Speaker, Mic, Both). The editor and the computer can
  turn it **off**, never on.
- **Only during a Discord call** by default: it ends by itself when you leave the channel (setting: "keep on").
- While the mic is on, the phone shows a red **MIC** pill in the top bar and a red edge on the Voice panel; the
  agent's tray icon gets a dot.

## 2. Why a virtual sound device is needed

Windows can't send sound to another device, or take a mic from one, by itself. HUD needs two free virtual sound
devices from VB-Audio (one admin prompt each to install; HUD's installer does **not** install them, SETUP explains):

| Device | Free? | Used for |
|---|---|---|
| **VB-CABLE** ("CABLE Input" → "CABLE Output") | Donationware, free to use | **Mic**: HUD plays the phone's mic into *CABLE Input*; Discord's mic is *CABLE Output* |
| **Hi-Fi Cable** ("Hi-Fi Cable Input" → "Hi-Fi Cable Output") | Donationware, free to use | **Speaker**: Discord plays into *Hi-Fi Cable Input*; HUD records *Hi-Fi Cable Output* and sends it to the phone |

Two cables because one cable can't carry both ways at once (the far end would hear itself). Hi-Fi Cable must be set
to 48 kHz on both sides (its own panel). Other options looked at:

- **Writing our own sound driver**: a signed kernel driver, far too much work.
- **Process loopback** (Windows 10 20348+, records one program's sound without a cable): still plays on the
  computer's speakers too, and doesn't help the mic. Kept as a later option for "music to the phone".
- **VB-CABLE A+B** (two cables in one): paid (5–25 €). Hi-Fi Cable does the same for free.

## 3. Switching Discord's devices

HUD already talks to Discord (AGENT §2.8). Discord's RPC can change its own input and output device
(`SET_VOICE_SETTINGS {input: {device_id}}`, `{output: {device_id}}`; ids from `GET_VOICE_SETTINGS`'s
`available_devices`). So "Mic on phone" sets Discord's input to *CABLE Output*, "Speaker on phone" its output to
*Hi-Fi Cable Input*, and turning it off sets them back. Discord itself **restores its settings when HUD's RPC
connection closes**, so a crash or quit of HUD never leaves Discord on the cables. Windows' own devices are not
touched (no undocumented calls). Other programs can be pointed at the cables by hand.

## 4. How the sound travels

```
 Speaker:  Discord → Hi-Fi Cable → HUD (records, 20 ms blocks) ═TLS═► phone (jitter buffer → loudspeaker)
 Mic:      phone mic (echo cancel) ═TLS═► HUD (plays) → VB-CABLE → Discord
```

- **One WebSocket** `wss://…:47801/api/audio` on the existing HTTPS listener: the same phone key, pinned
  certificate and USB tunnel (adb reverse only carries TCP, so UDP would not work over USB). Binary messages, one
  20 ms block each, both directions.
- **Raw PCM, 16-bit, 48 kHz**: speaker stereo (1.5 Mbit/s), mic mono (0.77 Mbit/s). No encoding, so almost no CPU
  on either side (budget priority: CPU first). Wi-Fi on the phone easily carries it; **Opus** compression is the
  fallback if the Wi-Fi turns out shaky (a small DLL, some CPU).
- **Delay**: about 60–100 ms buffer on the phone plus the network: about 0.1–0.2 s over Wi-Fi, less over USB. If
  the buffer grows past 200 ms (a Wi-Fi hiccup), old blocks are dropped so the delay doesn't creep up. Fine for
  calls, not for playing games by ear.
- **Computer side**: `sounddevice` (PortAudio, WASAPI; finds the cables by name), its callbacks on PortAudio's
  own threads; nothing in the 2-thread pool. Uvicorn needs `websockets` for the WebSocket.
- **Phone side**: Kotlin (`AudioBridge.kt`): `AudioTrack` for playing and `AudioRecord` with
  `VOICE_COMMUNICATION` (Android's echo cancelling and noise suppression, when the phone has them) for the mic; the
  WebSocket stays in Dart (pinned client) and hands 20 ms blocks across.

## 5. Echo

With both on, the phone's loudspeaker is right next to its mic. Android's echo canceller (`AcousticEchoCanceler`,
used through the call audio mode) removes most of it, but how well depends on the phone; the old Huawei has to be
tested. Earphones on the phone remove the problem. If it is bad, "Both" warns and suggests earphones.

## 6. Security (to review before building, SECURITY §6)

- The mic is the most sensitive thing HUD will touch: it starts **only by a tap on the phone**, shows on the phone
  and in the tray while on, and stops when the call ends (by default), the stream closes, or the phone is removed.
- Sound goes only between the agent and a **paired** phone, over the pinned TLS connection; nothing is recorded or
  stored on either side.
- The agent writes the phone's sound only to *CABLE Input* and reads only *Hi-Fi Cable Output*: never the real mic
  or the whole computer's sound. One audio session at a time; blocks over 8 KB or faster than 60 per second close it.
- The phone app gets the `RECORD_AUDIO` permission, asked the first time the mic is turned on.

## 7. Cost (PERFORMANCE)

| Where | Expected | Note |
|---|---|---|
| Agent CPU while streaming | about 1–2 % | Copying blocks only; nothing when off |
| Agent RAM | about +10 MB | PortAudio, loaded only when audio first starts |
| Install size | about +1 MB | `sounddevice` (PortAudio DLL), `websockets` |
| Phone | some CPU and battery while on | Measured in the spike |

## 8. Steps

1. **Spike: speaker only**, over USB and Wi-Fi: Hi-Fi Cable → phone. Measure delay, CPU, dropouts. Decide PCM vs
   Opus.
2. **Mic**: phone → VB-CABLE, echo test on the Huawei (loudspeaker and earphones).
3. **Discord switching** (§3), the phone's buttons and Settings, the MIC pill, ending with the call.
4. SECURITY review, docs, budgets; install the cables and test on the desktop.
