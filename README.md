# PocketDesk

A stream deck of your own: turn an Android phone or tablet (and, early, an iPhone) into a control surface for your laptop. Pinned apps, open windows, game and system stats, now playing, a trackpad, a dock clock and more, over a USB cable, wireless debugging or Bluetooth.

> **Source-available, not open source.** The code is public so it can be read, but it is **all rights reserved**: you may not copy, modify, redistribute or use it without the author's written permission. See [LICENSE](LICENSE).

## What it does

- **Pinned apps:** ten spots per page for apps from the laptop's Start menu. Tap to launch (always unelevated), long-press to edit.
- **Windows:** the laptop's open windows as tiles, each terminal tab on its own. Tap to bring to front or minimise.
- **PC stats:** CPU and RAM history graphs, GPU, network, battery and fans, and the frame rate, with games detected automatically. The deck jumps to it when a game starts.
- **Now playing:** a turntable (or a cassette) with album art, a segmented progress bar, DJ-style buttons and volume fader, and synced lyrics. It appears only while a player has a media session.
- **Clock:** a full-screen dock clock with nine faces (flip, digital, glow, night, analog, dial with weather, battery rings, laptop control tiles, and a laptop dashboard). A long press zooms out to swipe through faces and edit each one's colour, 12/24-hour time and tiles.
- **Also:** a trackpad, buttons and workflows (one tap runs up to 16 steps), Claude Code sessions, GitHub contributions, AI usage limits, device batteries and To Do.
- **Navigation:** pages loop without end. Tap the title for a dial to spin through them, or use the phone's volume keys.

## How it fits together

| Folder | What it is |
|---|---|
| `app/` | The Flutter app (Android, with an iPhone build). |
| `PRIVACY.md`, `docs/play-store/` | The privacy policy, and what to fill in on Google Play. |
| `desk/` | **Desk**, the C# (WinUI 3) tray app on a Windows 11 laptop, with its tests. |
| `desk-mac/` | **Mac Desk**, the same for a Mac (Swift, in the menu bar). Early. |
| `protocol/` | The messages between app and Desk (`PROTOCOL.md`) and one example of each. |
| `docs/` | The [setup and usage notes](docs/USAGE.md) and the design documents. |

The phone never sends a path or a command to run: it can only ask Desk to do things from a fixed list, and nothing that isn't paired can control the laptop.

## Build and test

You need the .NET 10 SDK, Flutter 3.44 or later, and adb.

```sh
dotnet test desk                      # laptop logic
cd app && flutter analyze && flutter test
```

Setup, pairing, Bluetooth and every page are described in [docs/USAGE.md](docs/USAGE.md).

## Licence

Copyright (c) 2026 Archit Jain. All rights reserved. No permission to copy, modify, distribute or use this code is granted without the author's written permission: see [LICENSE](LICENSE). To ask, reach the author through their [GitHub profile](https://github.com/Archit-Jain05).
