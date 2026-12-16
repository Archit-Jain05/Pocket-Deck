# PocketDesk privacy policy

Last updated: 16 December 2026 (account server added)

PocketDesk is an Android app that turns a phone into a deck for your own Windows laptop (or Mac). It is made by Archit Jain. This policy says what the app does with information. The short version: **PocketDesk has no ads and no analytics, and nothing leaves your phone except to your own laptop, unless you choose to make the optional PocketDesk account. Only then does the developer's server hold your email, a name, your settings and your Cat Hop score.**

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
- if you make a PocketDesk account (below): your email, your leaderboard name and a sign-in token,
- the city you picked for the clock's weather (its name and coordinates),
- the address and read-only key of a home server, if you use the Server page. The key is kept in Android's secure storage.

You can remove all of it at any time: Android Settings, Apps, PocketDesk, Storage, Clear data (or uninstall the app). The developer holds none of it. If you made a server account, delete it as described below too.

## Optional account (settings sync and the Cat Hop leaderboard)

PocketDesk can sync your settings between your phones and show a Cat Hop leaderboard. This uses a small server **run by the developer, Archit Jain**, on a home server. **Nothing in this section happens unless you open Edit pages, then Account and leaderboard, and make an account or sign in.** Until then the app sends nothing to that server.

If you create an account or sign in, the app sends to that server:

- **Your email, a password and a name** when you create an account. The email is your login. The name is shown to other people on the leaderboard, so don't use your real name if you'd rather not. The server keeps the password only as a salted hash.
- **Your settings:** page layout and order, hidden pages, clock look, weather city (its name and coordinates), trackpad speed and the display switches. They are sent a few seconds after you change them, and kept as one copy per account so another phone signed in to the account gets them. **Not** sent: the pairing token, your laptop's addresses, the Server page's key, or anything you type on the Keyboard page.
- **Your best Cat Hop score**, sent as soon as you beat it, with your leaderboard name. Everyone signed in to the same server can see the names and best scores on the board.

The server is reached over https. The developer can see what is stored on it: your email, name, settings and score; they are used only to run the account, the sync and the leaderboard, are not shared with anyone or used for advertising or analytics, and are kept until you delete the account. If the server cannot be reached the app carries on as normal, the leaderboard stays blank, and a new best score is sent the next time it can be.

### Deleting your account

In the app: Edit pages, Account and leaderboard, **Delete account and synced data**, then your password. The server then deletes your email, name, password hash, settings and score, and rewrites its file so nothing is left in it (the server's own backups, if any, are overwritten within 30 days). The phone keeps its own copy of your settings. **Sign out** only removes the sign-in from the phone and leaves the account on the server. If you can no longer sign in, ask for deletion by opening an issue at the address under Contact, without putting your password in it, and the developer will delete the account.

## Connections the app makes to other services

Only when you use these features:

- **Checking for updates (the GitHub download of the app only, not the Google Play version).** A few seconds after the app opens, and when you tap Check for updates, the app asks api.github.com for this project's newest release, and downloads the new app from github.com if you tap Update. GitHub sees your IP address and the request, as with any download. Nothing about you or your phone is sent. The Google Play version never does this; Google Play updates it.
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

Questions or deletion requests: open an issue at https://github.com/Archit-Jain05/Pocket-Desk/issues
