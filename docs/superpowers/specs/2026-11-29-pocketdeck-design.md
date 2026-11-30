# PocketDeck: design

*Working name; rename freely.* Written 29 November 2026 from a conversation with the user, Archit.

## What it is, and why

A stream deck of his own. An Android app on his phone (Samsung S25 Ultra) or tablet (Galaxy Tab S9 FE+) controls his Windows 11 laptop (a Lenovo LOQ with an NVIDIA graphics card). He will use it "whenever I want": while working, and while gaming.

It connects over a **USB cable or Bluetooth**. The user ruled out ready-made apps (Macro Deck, Touch Portal and the like): he wants his own.

## What it does

The deck is a set of **pages you swipe between**. He sets them up himself.

1. **Pinned apps.** Apps he picks from the laptop's list. A tap opens one.
2. **Open windows.** The laptop's taskbar as tiles, one per window, with its icon. A tap brings that window to the front, or minimises it if it is already in front. **This must work while a full-screen game is in front.**
3. **Game stats.** **When a game opens, the phone switches to this page on its own.** It shows CPU, GPU, network, FPS and temperatures. When the game closes, it goes back to the page he was on (our proposal; he didn't object).
4. **His own pages,** with tiles for **media controls, volume and keyboard shortcuts.**

## Goals

- Opening an app or switching a window takes one tap, and the laptop reacts within 200 ms over the cable.
- Game stats appear without touching the phone.
- Works with nothing but the cable and the laptop: no internet and no account. (One optional exception, the clock page's weather: see *Later: dock mode*.)

## Not doing (now)

- iPhone, macOS and Linux.
- Wi-Fi as a third link. The messages are the same over any link, so it is cheap to add later.
- Store (UWP) apps in the pinned list. Start-menu shortcuts, Steam and Epic cover the need.
- OBS control, macros with several steps, and plugins.
- Publishing to Google Play.

## Later: dock mode

Moved here from Montrack's plan on 29 November 2026. It belongs in this app, not the finance one.

- **The idea:** like the iPhone's StandBy. A big clock on the phone while it sits sideways on the charger, perhaps with laptop stats or what's playing beside it.
- **The Android catch:** Android can't take over the screen on its own the way iOS does. There are two ways in:
  - **Android's screen saver** (`DreamService`). It starts by itself while the phone charges and sits idle. Check that One UI still offers it.
  - **A clock page in this app**, shown when the phone is turned sideways on the charger while the app is open.
- **Watch for:** screen burn-in (shift the clock now and then, dim it at night) and battery.
- **Not in the first version:** plan it once the deck works.
- **Built since:** the clock page (a page of the deck, so only while connected). `DreamService` and starting by itself while charging are still later options.
- **The one thing that goes online:** the clock's weather, if he sets a city. It asks Open-Meteo (free, no key) and sends only the city search and coordinates; no location permission. Offline, the clock shows without it.

## Must not

- **Let anything else on the phone, or anyone nearby, control the laptop.** Pair once with a code; reject everything else.
- **Let the phone run arbitrary commands.** It may only name an app from the laptop's own list, a window the laptop listed, or a key from a fixed set.
- **Start his apps as administrator** just because the laptop program runs as one.
- **Get in the way while gaming:** no stutter, no stolen focus, and no visible windows.

## Decided

**Separate app and repo from Montrack.** Montrack is a finance app headed for Google Play. These permissions (Bluetooth, keeping the screen on, controlling a computer) don't belong in its listing, and the releases shouldn't hold each other up. The look is reused instead:

- Copy Montrack's pieces: the black ground with its dot grid, grey smoked glass, the Doto dot font for big numbers, GeistMono, Rubik, the vivid tone colours, and Lucide icons.
- Split them out into a shared package only once both apps change the look.

## Approaches considered

1. **Flutter phone app + C# (.NET) tray program on the laptop.** *Chosen (our call; the user asked for the full plan instead of picking).* C# has first-class support for each laptop job: windows and focus, SendInput, the volume API, Bluetooth RFCOMM, NVIDIA's NVML, and Windows performance counters. LibreHardwareMonitor, the usual library for CPU temperature, is itself a C# library. The cost is a second language besides Dart.
2. **Flutter on both ends.** One language, but every Windows call goes through FFI. CPU temperature would still need a C# helper, and a Flutter desktop app is heavy for something that sits in the tray all day.
3. **Rust on the laptop.** The smallest and fastest, but there is no ready CPU-temperature library, and it would mean a third language for the hardest part.

## How it works

```
Phone (Flutter)                      Laptop (C# tray program "Desk", runs as admin)
 pages, tiles, editor                 window list, launcher, keys, volume,
 Session ── Link ─────────────────┐   metrics, FPS, game detection
   TcpLink  127.0.0.1:47321 ──USB─┼── adb reverse ── 127.0.0.1:47321 TCP listener
   BtLink   RFCOMM ───Bluetooth───┘── RFCOMM service (fixed UUID)
 newline-delimited JSON, protocol v1, both directions
```

**Over the cable.** The laptop program runs `adb reverse tcp:47321 tcp:47321` for every attached device, so the phone reaches the laptop by connecting to its own `127.0.0.1:47321`. Unplugging the cable or restarting adb drops it, so the program checks every 3 s that it is still in place.

- This needs USB debugging on, which it already is.
- Devices on wireless debugging show up in adb too, so that works as a bonus.
- The laptop listens on loopback only.

**Over Bluetooth.** The laptop advertises an RFCOMM service. The phone connects to a device already paired in Android settings.

**Pairing.**

1. He picks "Pair a device" from the laptop's tray icon. The laptop shows a 6-digit code in a tray notification, good for 2 minutes and one device.
2. He types it on the phone.
3. The laptop answers with a token, which the phone keeps.
4. Every later connection presents that token.

Pairing is only open while he has asked for it, and 5 wrong tries close it until he asks again. A device that isn't paired can't open pairing or make the laptop show anything, so nothing on the phone or nearby can guess its way in.

Several paired devices may connect at once, his phone and tablet both.

**The laptop program runs elevated.**

- It starts at log-on from a Task Scheduler task set to "highest privileges", so there is no prompt.
- Elevation is needed for the CPU temperature driver and for PresentMon (FPS). It also lets the program switch to and type into windows that themselves run as admin, which Windows otherwise blocks.
- Apps are launched through `explorer.exe`, so they start normally, not as admin.

**Switching windows over a game.** Windows only lets the foreground program take focus. The program sends a synthetic Alt key press before `SetForegroundWindow`, the documented way around this. A tap on the window that is already in front minimises it.

**Game stats.**

| Figure | Source |
|---|---|
| CPU % | performance counter `Processor Information / % Processor Utility / _Total` |
| RAM | `GlobalMemoryStatusEx` |
| Network | byte counters on the active network adapters |
| GPU %, GPU °C, GPU memory | NVML, NVIDIA's library that ships with the driver |
| CPU °C | LibreHardwareMonitorLib |
| FPS | Intel PresentMon (the console build, MIT licence), started for the game's process |

Anything that isn't available comes through as null, and the phone shows a dash.

**Spotting a game.**

- **Counts as a game:** a program in a Steam or Epic library folder, or on his own list of games. So does anything that fills the monitor while the graphics card is over 60% busy.
- **Never a game:** browsers, video players and the like, from a fixed list.
- **Starts:** after the game has held the foreground for 3 seconds.
- **Ends:** when its process exits. Alt-tabbing out doesn't end it.
- **From the tray:** "This is a game" and "Not a game" correct a mistake.

## Left to the builder

The exact tile grid sizes, the page and editor look within Montrack's style, the icon cache size, and the reconnect back-off timing (within the limits the plan sets).
