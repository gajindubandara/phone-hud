# HUD user manual

HUD turns an old Android phone into a desk panel for your Windows computers: a big clock with the weather, your
music, the computer's resources while you play, your Discord call, the running programs, and CPU, GPU, memory,
disk and network use. This manual covers HUD 0.9.1.

**Contents:**
1. [What you need](#1-what-you-need)
2. [Install HUD on the computer](#2-install-hud-on-the-computer)
3. [Install HUD on the phone](#3-install-hud-on-the-phone)
4. [Pair the phone with the computer](#4-pair-the-phone-with-the-computer)
5. [Using the phone](#5-using-the-phone)
6. [Settings on the computer](#6-settings-on-the-computer)
7. [Discord voice](#7-discord-voice)
8. [Games: FPS and temperatures](#8-games-fps-and-temperatures)
9. [Two computers](#9-two-computers)
10. [Updating and removing HUD](#10-updating-and-removing-hud)
11. [Problems and fixes](#11-problems-and-fixes)
12. [Privacy and security](#12-privacy-and-security)

## 1. What you need

- A Windows 10 or 11 computer (64-bit). Two computers work too (§9).
- An Android phone with Android 8 or newer.
- The same home Wi-Fi for both, or a USB cable.
- From the [HUD release page](https://github.com/gajindubandara/phone-hud/releases):
  - **HUD-Setup-<version>.exe**: the computer app
  - **HUD-<version>.apk**: the phone app

## 2. Install HUD on the computer

1. Run **HUD-Setup-<version>.exe**.
   - If Windows says **"Windows protected your PC"**, click **More info › Run anyway**. HUD isn't code-signed, so
     Windows doesn't know it yet.
   - If Windows refuses to run it at all, **Smart App Control** is on. Turn it off or to Evaluation in **Windows
     Security › App & browser control**.
2. Click through the installer.
   - Leave **USB cable support** ticked if you'll ever connect the phone by cable: the installer then downloads
     Google's `adb` tool (8 MB). Untick it to use Wi-Fi only.
   - Windows asks once for permission: that's for the firewall rules that let the phone reach HUD.
3. HUD starts and sits in the **tray**: the **^** at the right of the taskbar. It also starts with Windows from now on.
4. **For Wi-Fi:** set your home network to **Private** in **Settings › Network & internet › Wi-Fi › your
   network**. HUD only accepts phones on Private networks. Over a USB cable it works either way.

**The tray icon:** right-click it for:
- **Settings…**: the settings page (§6). Double-clicking the icon opens it too.
- **Pair a phone…**: pairing (§4).
- **Quit**: stops HUD until the next start of Windows, or until you start it from the Start menu.

## 3. Install HUD on the phone

1. Copy **HUD-<version>.apk** to the phone and open it. Android asks to allow installing apps from that source:
   allow it, then **Install**.
2. **Keep HUD running.** Many phones close apps in the background to save battery. On a Huawei: **Settings ›
   Battery › App launch › HUD**: turn off *Manage automatically* and turn on all three switches. On other phones,
   look for "battery optimisation" and set HUD to *not optimised*.
3. **For the USB cable** (optional): turn on **Developer options › USB debugging** on the phone, plug it into the
   computer and allow the computer when the phone asks. To find Developer options, tap **Build number** in
   *Settings › About phone* seven times.

Keep the phone on its charger: HUD keeps the screen on.

## 4. Pair the phone with the computer

The phone and the computer only talk to each other after pairing. Pair each computer once.

1. On the computer: **tray icon › Pair a phone…**. A 6-digit code appears, valid for 2 minutes.
2. On the phone: tap **not paired** on the screen, or open **⚙ Settings › Computers › Pair a computer**.
3. Pick the computer:
   - under **Found on Wi-Fi**; or
   - **Over the USB cable**, when it's plugged in; or
   - type its address.
4. Check that the phone and the computer show the **same check code**, such as `C68C 0322`. If they differ, stop:
   something else is answering.
5. Type the 6-digit code on the phone and tap **Pair**.

The phone shows live data within a second.

## 5. Using the phone

**Screens:** swipe left and right.

| Screen | What it shows |
|---|---|
| **Home** | A big clock with the date and the weather; it changes to music, gaming or voice by itself (below) |
| **Processes** | The computer's running programs, sorted by CPU or memory; tap one to end it (HUD asks first) |
| **Resources** | CPU, GPU, memory, disks, network and battery of the computer you're looking at |

**The top bar** (on Home):
- the weather;
- the computer you're looking at, with a switcher when two are on;
- the phone's battery: green, red at 20 % or less, with a bolt while charging;
- **⚙ Settings**.

**Home changes by itself:**

| When | Home shows |
|---|---|
| A game is in front on the computer | **Gaming**: the game's name, how long you've played, FPS (§8), and CPU, GPU, RAM and network cards |
| You're in a Discord voice channel | **Voice**: who's there, who's talking, and Mute / Deafen / Disconnect (§7) |
| Music is playing | **Now Playing**: song, artist, album picture, play/pause, next, volume |
| None of these | The **full clock** |

- When several happen at once, Gaming comes first, then Voice, then Music.
- The top bar shows a small **toggle** (🕒 🎮 🎧 ♪) to switch by hand. Your choice holds until something starts or
  stops.
- Home goes back to the clock:
  - right after a game ends;
  - a minute after you leave a call (time to tap **Reconnect**);
  - 2 minutes after the music stops.
- To switch only by hand: **⚙ Settings › Display › Now Playing, Gaming and Voice › Only when I tap**.

**Phone settings (⚙):**

| Section | What's there |
|---|---|
| **Computers** | Paired computers; **Forget** one; **Pair a computer** |
| **Display** | Theme, rotation, and how Home switches views |
| **Screen off in the dark** | Turns the screen off after a while in a dark room and back on when the light returns (below) |
| **Battery care** | Heat guard and charge reminder (below), and a list of what they did lately |
| **Connection** | Whether HUD is connected, to which computer, the app version |
| **Advanced** | Type a computer's address by hand |

**Screen off in the dark:**
1. Turn it **On** in phone Settings, or in the computer's Phone options (§6). The first time, Android asks you to
   allow HUD to turn the screen off: allow it.
2. Choose how long it must be dark (**After darkness of**, default 5 minutes) and how dark is dark (**Dark is
   below**, default 3 lux). The phone shows the light level now, to help you pick.
3. A small countdown under ⚙ shows when the screen will go off; touching the screen restarts it.
4. When the light comes back, the screen turns on again within about 10 seconds. The power button still shows your
   lock screen as usual.

**Turning the screen off by hand:** double-tap the clock on Home. The first time, Android asks you to allow HUD to
lock the screen. To turn it on again, double-tap the dark screen (a Huawei setting: Settings › Smart assistance ›
Motion control › Double-tap screen to wake; other phones may call it differently), press the power button, or let the
morning light do it: it comes back when the room gets bright, after it has been dark. If your phone has no PIN or
pattern, HUD is on screen straight away; with one, you unlock as usual (except after a light wake-up).
In *Screen off in the dark*, **This is dark** sets the dark level from the light the phone sees now: press it in your
dark room.

**Battery care** (a phone that is always on the charger gets warm and ages fast):
- **Heat guard** (on by default): when the phone's battery reaches 40 °C the screen dims and the top bar shows the
  temperature in red; at 45 °C the screen turns off, and it comes back by itself when the battery is down to 38 °C.
  Turning the screen off uses the same permission as *Screen off in the dark*; without it the screen only dims.
  You can change both temperatures.
- **Charge reminder** (off by default): the top bar says **Unplug** when the phone is charging at 80 % or more, and
  **Plug in** when it is not charging at 50 % or less. HUD cannot stop the charger itself (Android does not allow
  it); a smart plug is the only real limit.
- When HUD has dimmed or turned the screen off for heat, a **While you were away** card tells you what happened the
  next time you look. Settings › Battery care keeps the last events.

## 6. Settings on the computer

Open it with **tray icon › Settings…**. Each card opens a small window. Changes are saved by themselves and reach
the phone within a second.

| Card | What you can do |
|---|---|
| **Phones & pairing** | Pair a phone (the 6-digit code); see paired phones and **remove** one (its access stops at once) |
| **Phone options** | Theme (Aurora, Sunset, Ocean); rotation; going back to the first screen after some time without touches; dimming at night (from, to, brightness); screen off in the dark |
| **Weather location** | Search your town and pick it; °C or °F |
| **Games** | Add a game HUD doesn't notice by itself (§8) |
| **Discord voice** | Connect your Discord (§7) |
| **Updates** | Which version you have, **Check now**, **Update now**, and the daily check on or off (§10) |
| **Diagnostics** | How HUD is doing: memory, CPU, open connections. Useful when something seems wrong |

The phone shows HUD's built-in screens. Changing them (moving and adding widgets) will come in a later version.

## 7. Discord voice

While you're in a Discord voice channel on the computer, Home shows:
- the server and channel, and the connection's ping;
- a card per person, with their profile picture (or initials), a **green ring while they talk** and a **red ✕
  when muted**;
- **Mute**, **Deafen** and **Disconnect** buttons.

**Disconnect** needs a second tap within 3 seconds, so a stray touch doesn't drop you. After leaving, **Reconnect**
takes you back to the same channel.

**One-time set-up, about 5 minutes.** Discord only lets an app's owner control voice like this, so you make your own
small Discord "application". It's free, needs no coding, and only your account can use it.

1. **Make the application.**
   1. In a browser, open **https://discord.com/developers/applications** and sign in with your Discord account.
   2. Click **New Application** (top right), name it **HUD**, tick the box to agree, click **Create**.
2. **Add the redirect.**
   1. In the menu on the left, click **OAuth2**.
   2. Under **Redirects**, click **Add Redirect** and type exactly: `http://127.0.0.1`
   3. Click **Save Changes** at the bottom.
3. **Copy the two values.** On the same OAuth2 page:
   - **Client ID**: click **Copy**.
   - **Client Secret**: click **Reset Secret**, confirm, then **Copy**. Discord shows it only once; if you lose
     it, reset it again.
4. **Connect HUD.**
   1. Make sure the **Discord app is running** on the computer.
   2. Open **tray icon › Settings… › Discord voice**.
   3. Paste the **Client ID** and the **Client Secret** into their boxes.
   4. Click **Connect**.
   5. Discord opens a window asking to authorize **HUD**: click **Authorize**. You have 2 minutes.
   6. The card says **Connected as <your name>**.
5. Join a voice channel: Home switches to Voice.

**Good to know:**
- **Two computers:** use the same application on both; click **Connect** on each.
- **Keep the Client Secret private,** like a password. HUD keeps it sealed for your Windows account on this computer
  and never sends it to the phone.
- **To disconnect HUD from Discord:** **Discord voice › Remove**. You can also remove HUD in Discord under **User
  Settings › Authorized Apps**.
- **Profile pictures** are downloaded small by the computer, only for people in your call, and kept in memory.

**If it doesn't work:**

| You see | Fix |
|---|---|
| "Discord is not running" | Start the Discord app on the computer (not the browser version) |
| Connect fails right away, or mentions the redirect | Check the redirect is exactly `http://127.0.0.1` and saved, and that the secret is current (reset it and paste again) |
| Nothing after Connect | Look for Discord's Authorize window; it may be behind other windows |
| Home doesn't switch to Voice | Check **⚙ Settings › Display** is "By itself", or tap 🎧 in the toggle |

## 8. Games: FPS and temperatures

HUD notices a game by itself when:
- Windows' Game Bar knows it; or
- it's installed in Steam, Epic, Xbox, GOG, EA, Ubisoft, Riot, Battle.net or Minecraft folders; or
- it runs full screen.

Launchers, browsers and video players never count. If a game isn't noticed: **Settings… › Games**, type its program
name (such as `game.exe`) and click **Add**. The window shows the game playing now, to check.

**FPS (frames per second):**
1. Install **MSI Afterburner**, free from msi.com; it comes with **RivaTuner Statistics Server**.
2. Keep RivaTuner running (it starts with Afterburner).

The FPS badge appears next to the game's name, green at 60 or more, amber at 30 or more, red below. HUD only reads
what RivaTuner measures; nothing is injected into the game.

**Temperatures:**
- **NVIDIA graphics:** the GPU temperature shows by itself.
- **CPU (and other GPUs):** install and run **LibreHardwareMonitor** (free) and turn on its **Remote web server**
  (*Options › Remote Web Server › Run*, port 8085).

## 9. Two computers

1. Install HUD on each computer (§2) and pair the phone with each (§4).
2. When both are on, the top bar shows a **switcher**: tap a computer to see its data. Home, Processes and the
   settings are shared; each computer has its own Resources screen.
3. Plugging the phone into a computer by USB selects that computer.

## 10. Updating and removing HUD

**HUD tells you about updates** (from 0.10.0). Once a day both apps look for a newer release on GitHub. Nothing
changes until you say so.

- **Computer:** the settings page shows **Update available** and the tray menu gets **Update to HUD x.y.z**. Click
  **Update now**: HUD downloads the installer, checks that it is genuine, installs it and starts again (about a
  minute; the phone reconnects by itself). **Later** hides that version. The **Updates** card can turn the daily
  check off and has **Check now**.
- **Phone:** a green **Update** button appears in the top bar (also under **Settings › Connection**). Tap it, then
  **Update**: the app downloads and checks the new version and Android asks **Install?**. The first time, Android
  first asks you to allow HUD to install apps: allow it, go back, and tap **Update** again. You stay paired.

**By hand:** run the newer **HUD-Setup-<version>.exe**, or install the newer APK over the old one. Settings, paired
phones and Discord are kept. HUD 0.9.x has no update check: update those once by hand.

If the phone says **"update HUD"**, the computer runs an older HUD than the phone: update the computer.

**Remove from the computer:** **Windows Settings › Apps › Installed apps › HUD › Uninstall**. It asks whether to
delete your settings, screens and paired phones too.

**Remove from the phone:** uninstall the app as usual. On the computer, also remove the phone in
**Phones & pairing**.

## 11. Problems and fixes

| Problem | Fix |
|---|---|
| The phone doesn't find the computer on Wi-Fi | Is HUD running (tray icon)? Same Wi-Fi? Network set to **Private** (§2)? Or type the computer's address in **⚙ Settings › Advanced**, or use the USB cable |
| "Not paired" or "pairing is closed" | Open **tray icon › Pair a phone…** first; the code lasts 2 minutes and can be used once |
| The check codes differ | Don't pair. Another device answered; make sure you picked the right computer |
| No data over USB | USB debugging on, the cable allowed on the phone. On Huawei, a "Use USB for" screen can cover HUD: press Back |
| The phone app closes after a while | Battery settings (§3 step 2) |
| No CPU temperature | LibreHardwareMonitor with its web server on (§8) |
| No FPS | MSI Afterburner / RivaTuner running (§8) |
| A game isn't noticed | Add it in **Settings… › Games** (§8) |
| Something else | **Settings… › Diagnostics** shows HUD's state. HUD's log is `%LOCALAPPDATA%\HUD\hud.log` |

## 12. Privacy and security

- Nothing works until a phone is **paired**. Everything between the phone and the computer is **encrypted**, and
  the phone checks it's talking to the computer it paired with.
- The settings page only opens on the computer itself.
- A lost phone: remove it in **Phones & pairing**; its access stops at once.
- HUD talks to the internet only for:
  - the weather (Open-Meteo, only your town's coordinates);
  - Discord's login and the profile pictures of people in your call, if you set up Discord.
- No account, no tracking, no ads.
