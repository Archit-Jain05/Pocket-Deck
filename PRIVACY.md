# PocketDesk privacy policy

Last updated: 15 December 2026

PocketDesk is an Android app that turns a phone into a deck for your own Windows laptop (or Mac). It is made by Archit Jain. This policy says what the app does with information. The short version: **PocketDesk has no accounts, no ads, no analytics and no servers of its own. Nothing is sent to the developer.**

## What stays between your phone and your laptop

The app connects to PocketDesk Desk, the program you install on your own laptop, over USB, Bluetooth or (for a Mac) Wi-Fi. Over that link:

- **From the phone to the laptop:** the pairing code you type, button presses, text and keys typed on the Keyboard page, trackpad movements, and your choices (which app to open, which window to bring forward, volume, and so on).
- **From the laptop to the phone:** the list of open windows and installed apps (with their icons), performance figures, what is playing, AI usage limits, battery and To Do information, Claude Code session names and similar details the pages show.

This traffic goes only to the laptop you paired. It does not pass through the developer or any other server. The laptop shows a code the first time and only a paired phone can control it.

## What the app stores on your phone

The app keeps these on the phone only, in its own private storage (Android backup is switched off, so they are not copied to Google Drive or another device):

- the pairing token and the phone's name for the laptop,
- the laptop's Bluetooth name and address, if you chose it,
- your page layout and settings, your best Cat Hop score,
- the city you picked for the clock's weather (its name and coordinates),
- the address and read-only key of a home server, if you use the Server page. The key is kept in Android's secure storage.

You can remove all of it at any time: Android Settings, Apps, PocketDesk, Storage, Clear data (or uninstall the app). Nothing is held anywhere else, so there is nothing for the developer to delete.

## Connections the app makes to other services

Only when you use these features:

- **Weather on the clock page (Open-Meteo, open-meteo.com).** The text you type into the city search, and the coordinates of the city you picked, are sent to find it and fetch its forecast. No account or device identifier is sent.
- **Lyrics (lrclib.net).** When you turn lyrics on, the song's title, artist and length are sent to find its words. Nothing else is sent.
- **Your own server (Server page).** If you type in an address and key, the app asks that address for its status. You choose where this goes. The key is sent only to that address.

These services have their own privacy policies. The app sends no advertising ID and has no analytics or crash-reporting library.

## Permissions

- **Nearby devices / Bluetooth (BLUETOOTH_CONNECT):** to connect to a laptop you have already paired in Android's settings. The app does not scan for or track other devices.
- **Internet (INTERNET):** the USB link is a local connection through the laptop, and Wi-Fi and the lookups above need it.
- **Vibration (VIBRATE):** a short buzz when you press a button.

The app does not ask for your location, contacts, files, camera, microphone or accounts.

## Children

PocketDesk is not directed at children and collects no personal information from anyone.

## Security

Pairing needs a short-lived code shown on the laptop; five wrong tries close pairing. Over Wi-Fi to a Mac the phone checks the Mac's certificate. The laptop program can only run the actions it offers (open an app from its list, press a listed key, and so on). It never runs a command line sent by the phone.

## Changes

If this policy changes, the new version will be published at this address with a new date.

## Contact

Questions: open an issue at https://github.com/Archit-Jain05/Pocket-Desk/issues
