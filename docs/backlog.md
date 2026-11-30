# PocketDeck backlog

Features asked for, not built yet. Each needs a short design before building.

## 1. Workflows screen

One tap runs a set of steps: launch several apps, maybe snap them into a layout, and run commands.

- **Security:** the spec says the phone may never send a command line. So commands must be defined **on the laptop** (for example a list in Desk's settings, or a tray "Workflows" editor). The phone names a workflow by id, the same way it names apps today. The phone may only build workflows from things it can already ask for: apps from the laptop's list, window snaps, key combos and media keys.
- **Open question:** where workflows are edited. On the phone, for apps, snaps and keys, with laptop-defined commands picked from a list?

## 2. System stats redesign

Show every metric the laptop has, on one landscape screen:
- CPU, per-core load and clock;
- GPU load, clock, memory and power;
- temperatures;
- RAM and swap;
- disks (use, read/write);
- network per adapter;
- battery (charge, rate, time left);
- fan speeds;
- FPS and frame time.

**Notes:** LibreHardwareMonitor can provide most of these, but it needs PawnIO for CPU sensors. NVML covers the NVIDIA GPU. The protocol's `stats` message grows (or a second, slower `system` message carries the rarely changing parts).

## 3. System control screen

The Windows quick settings from the phone: Wi-Fi on/off (and networks), Bluetooth on/off, brightness, volume (already there) and mute, night light, airplane mode, focus/Do Not Disturb, power mode, battery saver, mic mute, and maybe projection.

**Notes:** each needs its own Windows API: WinRT `Radio` for Wi-Fi and Bluetooth, WMI or `IPhysicalMonitor` for brightness, registry or CloudStore for night light. Some need Desk elevated, which the log-on task already gives.

## 4. Media player screen

When media plays on the laptop, the phone switches to a now-playing page: artwork, title and artist, progress, play/pause, next/previous, seek and volume. When playback stops, it goes back, like the game switch.

**Notes:** Windows' Global System Media Transport Controls (`GlobalSystemMediaTransportControlsSessionManager`) give the current session, its metadata, its thumbnail and its controls, for Spotify, browsers, VLC and so on. A new `media_state` message would carry it. The switch logic can reuse `GameSwitch` (game first, if both are on).

## 5. Claude Code screen

Its own page for:
- **Quick launch:** start a Claude Code session on the laptop with one tap (for example one tile per project folder).
- **cswap switching:** see the Claude accounts and switch the active one.

**Notes:** the same rule as workflows applies: the phone sends no path or command. Project folders are listed on the laptop (Desk's settings) and the phone picks one by id. Switching names an account from `cswap list`. Sessions start unelevated. The AI usage screen already reads `cswap list --json`.
