# Releasing PocketDeck on Google Play

What to fill in in Play Console, from what the app really does. The app bundle is built with `flutter build appbundle --release` (signed with the upload key in `app/android/key.properties`, which is not in git).

- **Package name:** `in.architjain.pocketdeck`
- **Privacy policy URL:** https://github.com/Archit-Jain05/Pocket-Deck/blob/main/PRIVACY.md
- **Category:** Tools. **Contact email:** yours (Play shows it publicly).
- **Ads:** no. **Account / login:** none, so no account-deletion page is needed.

## Store listing

**Title:** PocketDeck

**Short description (80 characters):**
Your phone as a deck for your laptop: apps, windows, stats, music and a keyboard.

**Full description:**

PocketDeck turns a spare phone or tablet into a control deck for your Windows laptop, shown on its side next to your keyboard.

- Pinned apps and the taskbar: launch apps, bring a window forward, minimise it.
- Live game and system stats: FPS, CPU, GPU, temperatures, network and battery.
- Now playing with a turntable or cassette, lyrics and volume.
- A full keyboard and numpad for the laptop, or the phone's own keyboard, plus a trackpad.
- Workflows, system switches (Wi-Fi, Bluetooth, mic), buds battery and more pages you can add, hide and reorder.
- Cat Hop, a small runner game for the wait.

It needs the free PocketDeck Desk program on your laptop (Windows 11), from github.com/Archit-Jain05/Pocket-Deck. Connect over Bluetooth (no developer mode needed) or USB. Pairing uses a code shown on the laptop. No account, no ads, no tracking; the phone only talks to your own laptop.

**Screenshots:** at least two phone screenshots (landscape is fine), plus a 512x512 icon and a 1024x500 feature graphic. Take them from the deck pages with the laptop connected.

## Review notes (App access)

The app is only useful with the laptop program. Tell the reviewer: "Install PocketDeck Desk on a Windows 11 laptop from github.com/Archit-Jain05/Pocket-Deck/releases, pair the phone in Windows Bluetooth settings, then choose the laptop on the app's connect screen and type the code shown on the laptop." Consider a short demo video link.

## Data safety form

- **Does the app collect or share user data?** No data is collected by the developer. The app does send some data to third-party services you choose to use; answer the form as follows.
- **Data collected (sent off the device):**
  - *Approximate/precise location:* the coordinates of a city the user picks (not the device's location), sent to Open-Meteo for weather. Purpose: app functionality. Optional. Not shared for ads.
  - *Audio files / other:* the title, artist and length of the playing song, sent to lrclib.net for lyrics. Purpose: app functionality. Optional.
- **Data shared with third parties:** the two above (service providers).
- **Encrypted in transit:** yes (HTTPS) for both. Traffic to the laptop is a direct local link and is not sent to the developer.
- **Can users request deletion?** There is no account or server-side data; clearing the app's data removes everything.
- **Stored on the device only:** pairing token, settings, layout, optional server address and key (secure storage). Not collected by the developer.

## Permissions declarations

- `BLUETOOTH_CONNECT`: connects to the user's already-paired laptop over Bluetooth RFCOMM. Core function.
- `INTERNET`: local USB link, Wi-Fi to a Mac, weather and lyrics lookups.
- `VIBRATE`: button feedback.
- No sensitive permissions (location, contacts, SMS, storage, camera, microphone).

## Content rating (questionnaire)

Utility app, no violence, no user-generated content, no sharing between users, no purchases. Expect "Everyone". The game is a cartoon cat jumping over mugs.

## Target audience and other forms

Not designed for children (13+ / general audience, not "primarily children"). No ads. Not a news or health app. Declare no government or financial features.

## Before each release

1. Raise `version:` in `app/pubspec.yaml` (the number after `+` must rise every upload).
2. `cd app && flutter build appbundle --release --no-pub`
3. Upload `build/app/outputs/bundle/release/app-release.aab` (try Internal testing first).
4. Keep the keystore (`~/pocketdeck-upload.jks`) and `key.properties` backed up.
