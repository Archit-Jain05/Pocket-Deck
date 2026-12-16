# PocketDesk: setup and usage

> The full set-up and usage notes. For an overview of the project, see the [README](../README.md). These notes can lag a little behind the app.

A stream deck of your own: an Android app (phone or tablet) that controls a Windows 11 laptop over a USB cable or Bluetooth. You get pages of pinned apps, the laptop's open windows (a terminal's tabs each get a tile of their own), game stats that come up by themselves when a game starts, and pages of media, volume and shortcut buttons.

- `app/`: the Flutter Android app.
- `desk/`: **Desk**, the C# tray program on the laptop.
- `desk-mac/`: **Mac Desk**, the same for a Mac (Swift, in the menu bar). Early: see [iPhone and Mac](#iphone-and-mac-early).
- `protocol/`: the messages between them (`PROTOCOL.md`) and one example of each.
- `docs/superpowers/`: the design spec and the implementation plan.

## Build and test

You need the .NET 10 SDK, Flutter 3.44 or later, and adb (Android platform-tools) on the laptop.

```sh
dotnet test desk                      # laptop logic
cd app && flutter analyze && flutter test
```

## Install Desk on the laptop

From an **elevated** PowerShell (Run as administrator):

```powershell
powershell -ExecutionPolicy Bypass -File desk\install.ps1
```

This publishes Desk to `%LocalAppData%\PocketDesk\Desk.exe`. It also registers a log-on task that starts Desk with highest privileges, so there's no prompt, and it runs on battery too. It adds a **PocketDesk** shortcut to the Start menu and the desktop (it starts Desk elevated without a prompt; pressing it while Desk is running does nothing). Desk appears in the tray, and sign-outs and restarts bring it back.

Desk runs elevated for the CPU temperature driver and PresentMon, and so it can switch to and type into apps that themselves run as admin. Apps you launch from the phone still start **unelevated**, through `explorer.exe`.

Optional extras, explained in [`desk/tools/README.md`](desk/tools/README.md):

- **PresentMon** for FPS. Set `PresentMonPath` in `%AppData%\PocketDesk\settings.json`.
- **PawnIO** for CPU temperature.

Without either, the stats page shows a dash for those figures.

**Uninstall:** run `schtasks /Delete /TN PocketDesk /F`, quit Desk from the tray, then delete `%LocalAppData%\PocketDesk`, `%AppData%\PocketDesk` and the two `PocketDesk.lnk` shortcuts.

## Install the app

```sh
cd app && flutter build apk --release   # the GitHub build (flavor "sideload", the default): checks GitHub for updates and can install them
#   flutter build appbundle --release --flavor play   # the Play Store build: no self-update, see docs/play-store/README.md
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

## Use

1. **Connect.** Over Bluetooth (pair the phone with the laptop in Windows, then pick it on the app's connect screen) no USB debugging is needed. A dropped link is retried every 5 s, and **Refresh connection** (on the connect screen, in the deck's top bar and in the laptop's window) retries at once. Over USB: Plug the phone into the laptop. USB debugging must be on, and wireless debugging works too. Desk reconnects wireless debugging by itself for a phone it has been connected to before, and sets up `adb reverse` by itself and keeps it set up.
2. **Pair, once per device.** Desk is the four-key PocketDesk icon in the tray, maybe behind the `^` arrow. Click it for its window and choose **Pair a device** (the icon's right-click menu has it too). Closing the window leaves Desk running; opening Desk again brings the window back. Type the 6-digit code on the phone. The code works for 2 minutes and for one device, and five wrong tries close pairing. Nothing that isn't paired can open pairing or control the laptop.
3. **Keyboard.** Add the **Keyboard** page from **Edit pages**: the laptop's keyboard on the phone. Ctrl, Alt, Shift and Win stay down for the next key (tap again to let go; Win twice opens Start). Swipe up for the numpad. The button in the top right corner swaps to the phone's own keyboard, which you can use with the phone upright too (what a US keyboard can type; no emoji).
3. **Pages.** Swipe between them (they go round without end, and the phone's volume keys turn them too), or tap the page title: a dial drops from the top, you spin it and tap a name to go there, and its small icon in the bottom right corner opens **Edit pages**, which adds, renames, reorders or removes pages. Each page has an eye there to hide it (the stats and Now playing pages can be hidden but not removed), and Now playing appears wherever you place it, while something is playing. At the bottom is **Privacy and about**: what the app keeps and sends, the privacy policy and the open source licences.
   - **Pinned:** tap an empty spot and pick from the laptop's Start menu. A long press on an app opens the edit mode (× to remove, tap to swap, drag to move); the tick at the top finishes it.
   - **Windows:** tap a window to bring it to the front, or to minimise it if it's already in front.
   - **Cat Hop:** add it from **Edit pages**: a little runner for the wait. Tap to jump the mugs and cable coils, hold **Duck** to pass under the hanging lamps. It gets faster as you go, and every 3000 points the day turns from dark to light and things come closer together (up to level 3); Restart appears when you crash, and breaking your best score is celebrated.
   - **Account and leaderboard (optional):** at the bottom of **Edit pages**. Make an account on the PocketDesk server with an email, a password and a name (the address is built into the app; the server's setup is in `server/README.md`), and your layout and settings follow you to other phones, and the trophy button on Cat Hop opens a leaderboard (gold, silver and bronze badges for the top three). A new best score goes to the server straight away. With the server unreachable the leaderboard is blank and the app works as normal. **Delete account and synced data** removes everything from the server.
   - **Game stats:** everything the laptop reports, on one screen: while a game is on, its FPS large with the frame time, average, low and slowest frame of the last minute; then CPU (each core as a bar, and its clock), GPU, memory and disks, fans and temperatures, network adapters in use, and battery. A row the laptop can't read isn't shown; fan speeds are read on Lenovo gaming laptops only (on Windows), and an NVIDIA GPU that's powered down says "Asleep" and is left that way. With no game on, the rows have the whole page. When a game starts, the deck switches here by itself, and when it ends it goes back to where you were, unless you moved meanwhile.
   - **Now playing:** the desktop's turntable card (the cover spinning, the progress ring, the track; tap the record to play or pause), or a cassette instead (the button beside the lyrics buttons switches, and the choice is kept): a cassette hanging from its own unspooled tape, the cover printed across its label and the title in marker on masking tape; while music plays it sways, the tape ripples and twists, the hubs turn and the tape winds from one spool to the other as the song goes on; a new song drops the old tape and the next one falls in on its tape; a segmented progress bar to seek with, DJ-deck style previous, play/pause (blinks while paused) and next buttons, with a CDJ-style volume fader down the right. Beside the next button, the expand button opens the lyrics full screen (only the words, the song named small in the corner; tap to go back; the screen stays on while the song plays), and the microphone button swaps the title for the song's lyrics, rolling large and centred in time with the song over a dim blur of the cover (from [lrclib.net](https://lrclib.net), a free lyrics database: only the title, artist and length are sent, and only while lyrics are shown); scroll them by hand to any line and tap it to play the song from there, or leave them for a moment and they go back to the line being sung;  for whatever Windows says is playing (Spotify, browsers, VLC...). The page is always there, last: with nothing playing it shows a play button (on a Mac it starts Spotify or Music, opening it in the background if need be; on Windows it presses the play key). When something starts playing the deck switches to it; after 30 s of pause, or once playback ends, it goes back, unless you moved meanwhile. A running game comes first.
   - **Game stats:** FPS, CPU, GPU, temperatures, network and RAM. When a game starts, the deck switches here by itself, and when it ends it goes back to where you were, unless you moved meanwhile.
   - **AI limits, Batteries, To Do:** mirrors of the desktop's Rainmeter *Pulse* widgets. AI limits needs `cswap`, and a tap on another account there switches to it (after a confirmation); device batteries and To Do need Pulse running. On To Do the circle ticks a task off or reopens it (repeating tasks are left to To Do on the laptop); nothing is added or deleted. The laptop reads this data only while its page is showing.
   - **Buttons:** media keys, volume (buttons or a slider) and keyboard shortcuts. A long press on a button moves or removes it.
   - **Workflows:** one tap runs up to 16 steps in order: open apps (each optionally snapped), shortcuts, media keys and laptop commands. Tap an empty spot to build one; long-press to edit or remove it. Commands are written on the laptop only, in `%AppData%\PocketDesk\settings.json` (double the backslashes). They run as you, not as admin, and Desk reads the list again whenever the phone asks, so there's no restart:
     ```json
     "Commands": [
       { "Name": "Dev server", "Path": "C:\Windows\System32\cmd.exe", "Args": "/k cd /d D:\Projects\site && npm run dev" }
     ]
     ```
   - **Clock:** a dock clock, for a phone on its side next to the laptop, full screen with no title bar. It has nine faces: a flip clock, digital, glow, night, analog, a dial with the weather, the weather with battery rings, the weather with four laptop control tiles, and a dashboard of the laptop. **Long-press** the clock (it buzzes and zooms out): swipe sideways to change face, up or down for that face's settings (colour, 12 or 24-hour, tiles), and tap to keep it. Add it from the page dial's **Edit pages**. Like the rest of the deck, it needs the laptop connected, and it dims after two idle minutes.
     **Weather (optional):** tap **Set city**, type a city and pick the match; tap the place name to change it or turn weather off. This is the one feature that goes online: it asks [Open-Meteo](https://open-meteo.com/) (no key, no location permission), sending only the city search and that city's coordinates, about every 30 minutes while the clock is showing. Offline, the clock just shows without it.
   - **Claude Code:** every saved session by name, newest first, scrolling. A tap reopens that session on the laptop in PowerShell 7, in Windows Terminal; the **+** in its corner starts a new one in the same folder. On a Mac, a session that's open already is outlined: a tap brings its Warp or Terminal tab to the front instead of opening another (out of the Dock or from another desktop if need be), and its **×** closes it: Claude Code quits and its tab closes, and the conversation stays on the list to reopen. Add the page from **Edit pages**.
   **The screen:** while PocketDesk is open the phone doesn't sleep or lock itself. Left alone for two minutes it shows a dimmed clock (on any page); a tap brings the deck back. The **lock** button (top right) keeps the screen bright on the current page instead. It also stays bright while a game is on.
   **Trackpad:** the mouse button (top right) turns the phone into the laptop's touchpad: tap to click, two fingers to right-click, scroll and pinch, three to switch windows, four to switch desktops. The pointer speeds up with your finger, a flicked scroll glides on (touch to stop it), and the slider at the top left sets the overall speed.
   - **GitHub:** your year of contributions and every repository, most recently pushed first; a tap opens the repository in the laptop's browser. The laptop reads it with the [GitHub CLI](https://cli.github.com), signed in once with `gh auth login`; the phone never sees a token. Add the page from **Edit pages**.
4. **Bluetooth.** First pair the laptop in Android's Bluetooth settings. Then, on the connect screen, tap **No cable? Use Bluetooth** and pick it. The cable is always tried first, and Bluetooth is the fallback.
   **Without USB debugging:** the cable link needs debugging on, because it runs over adb. To keep debugging off, pair with PocketDesk once (over the cable or wireless debugging), then turn debugging off and use Bluetooth.
5. **Games.** A game is anything in a Steam or Epic library, anything on your own list, or anything that fills the screen while the GPU is at least 60% busy. Browsers and video players never count. If Desk gets one wrong, switch to the app, then use the tray: **"x.exe is a game"** or **"x.exe is not a game"**.

## iPhone and Mac (early)

The same app runs on an iPhone, connected to a Mac by its USB cable or, once it has been on the cable, over the same Wi-Fi or Bluetooth. Windows and Android work as before.

**Wi-Fi:** connect over the cable once. The Mac then tells the phone its name on the network and its certificate, and from then on the phone tries the cable and Wi-Fi together and uses whichever answers first. The Wi-Fi link is encrypted, and the phone accepts only that Mac's certificate, so nothing else on the network can read it or stand in for the Mac. iOS asks once to allow Local Network access: allow it. If the Mac's firewall asks whether PocketDesk may accept incoming connections, allow that too. Pairing a new phone still takes the cable. Mac Desk's menu says when a phone is connected over Wi-Fi.

**Bluetooth:** for when there's no cable and no shared Wi-Fi (both are tried first). It also needs the cable once, so the Mac can tell the phone which Bluetooth service is its own. Allow Bluetooth when the Mac and the iPhone each ask, keep Bluetooth on on both, and the first time the iPhone asks to pair with the Mac in Bluetooth, tap **Pair**. That encrypts the link. Bluetooth is slower than the cable or Wi-Fi, so album art and app icons take longer to appear. Mac Desk's menu says when a phone is connected over Bluetooth.

```sh
cd desk-mac && ./build-app.sh && open build/PocketDesk.app   # Mac Desk, in the menu bar
app/install-iphone.sh                                        # the app, onto the iPhone on the cable
```

With a free Apple account an install opens for 7 days: run `app/install-iphone.sh` again when Mac Desk's menu says it's due. The iPhone needs Developer Mode on, and your certificate trusted once in Settings → General → VPN & Device Management. On the Mac, allow PocketDesk under Accessibility. To pair, open PocketDesk again (or use its menu-bar icon → **Pair a device**) and type the code on the iPhone.

What works on the Mac so far: apps (tapping an app that's already in front minimises it, and tapping again brings it back, as a window's tile does), windows, trackpad, keys, media keys and volume, game stats (everything above: GPU load, memory and power, CPU and GPU temperatures, fans, each core, disks, battery, and games found as on Windows; for FPS, use **Turn on Game FPS…** in the menu once, which needs Screen Recording, as it counts the game window's frames; **… is a game** / **… isn't a game** in the menu correct it), AI limits (from `cswap`), batteries (the Mac and Bluetooth devices), Claude Code (sessions open in Warp, else Terminal), GitHub (through `gh`), and Now playing for Spotify, Music and YouTube in Chrome, Safari, Brave, Edge or Arc, with a heart to like or unlike the track. For Spotify likes, use **Connect Spotify for likes…** in the menu once: it needs a free Spotify developer app (its Client ID, with Redirect URI `http://127.0.0.1/callback`) and Spotify Premium, since Spotify only shares Liked Songs that way. For YouTube, turn on the browser's **Allow JavaScript from Apple Events** (Chrome: View → Developer; Safari: Develop menu). The menu bar says which one to turn on if it's off. Not yet: buttons and system controls, To Do, the Wi-Fi switch.

## Full check

Not yet run on the devices. Do it on the phone, then the tablet, and record the results here.

| # | Check | Phone | Tablet |
|---|---|---|---|
| 1 | Pair the device with the tray code | | |
| 2 | Pin and launch 3 apps; Task Manager → Details shows Elevated = No | | |
| 3 | Switch and minimise windows, including over a full-screen game | | |
| 4 | A buttons page: play/pause, volume slider, Win+D | | |
| 5 | Start a game: the deck switches to stats; quit: it returns | | |
| 6 | Pull the cable: "Reconnecting…", back within 5 s of plugging in | | |
| 7 | Bluetooth only (cable out) | | |
| 8 | Phone and tablet connected at the same time | | |
