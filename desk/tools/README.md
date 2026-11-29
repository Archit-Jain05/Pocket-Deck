# Tools Desk can use

## PresentMon (FPS)

Desk reads a game's frame rate with Intel's PresentMon, the **console** build (MIT licence). It isn't committed here.

1. Download the latest `PresentMon-2.x.x-x64.exe` from <https://github.com/GameTechDev/PresentMon/releases> (the console app, not the "PresentMon" GUI installer).
2. Put it anywhere, for example `%LocalAppData%\PocketDeck\PresentMon.exe`.
3. Set its full path in `%AppData%\PocketDeck\settings.json`:

   ```json
   "PresentMonPath": "C:\\Users\\you\\AppData\\Local\\PocketDeck\\PresentMon.exe"
   ```

4. Quit Desk from the tray and start it again (or sign out and in).

Without it, the stats page shows a dash for FPS and everything else still works. PresentMon needs Desk to run elevated, which the log-on task already does.

## PawnIO (CPU temperature)

CPU temperature comes from LibreHardwareMonitorLib, which talks to the CPU through the PawnIO driver (not the old WinRing0 driver that Microsoft Defender blocks). Install PawnIO once from <https://pawnio.eu>. Without it, the stats page shows a dash for CPU °C.
