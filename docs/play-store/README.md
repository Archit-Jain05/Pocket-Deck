# Releasing PocketDesk on Google Play

What to fill in in Play Console, from what the app really does. The app bundle is built with `flutter build appbundle --release --flavor play` (the `play` flavor never declares `REQUEST_INSTALL_PACKAGES`, which Play restricts; only the GitHub build, flavor `sideload`, updates itself; signed with the upload key in `app/android/key.properties`, which is not in git).

- **Package name:** `in.architjain.pocketdesk`
- **Privacy policy URL:** https://github.com/Archit-Jain05/Pocket-Desk/blob/main/PRIVACY.md
- **Category:** Tools. **Contact email:** yours (Play shows it publicly).
- **Ads:** no. **Account / login:** none, so no account-deletion page is needed.

## Store listing

**Title:** PocketDesk

**Short description (80 characters):**
Your phone as a deck for your laptop: apps, windows, stats, music and a keyboard.

**Full description:**

PocketDesk turns a spare phone or tablet into a control deck for your Windows laptop, shown on its side next to your keyboard.

- Pinned apps and the taskbar: launch apps, bring a window forward, minimise it.
- Live game and system stats: FPS, CPU, GPU, temperatures, network and battery.
- Now playing with a turntable or cassette, lyrics and volume.
- A full keyboard and numpad for the laptop, or the phone's own keyboard, plus a trackpad.
- Workflows, system switches (Wi-Fi, Bluetooth, mic), buds battery and more pages you can add, hide and reorder.
- Cat Hop, a small runner game for the wait.

It needs the free PocketDesk Desk program on your laptop (Windows 11), from github.com/Archit-Jain05/Pocket-Desk. Connect over Bluetooth (no developer mode needed) or USB. Pairing uses a code shown on the laptop. No account, no ads, no tracking; the phone only talks to your own laptop.

**Screenshots:** at least two phone screenshots (landscape is fine), plus a 512x512 icon and a 1024x500 feature graphic. Take them from the deck pages with the laptop connected.

## Review notes (App access)

The app is only useful with the laptop program. Tell the reviewer: "Install PocketDesk Desk on a Windows 11 laptop from github.com/Archit-Jain05/Pocket-Desk/releases, pair the phone in Windows Bluetooth settings, then choose the laptop on the app's connect screen and type the code shown on the laptop." Consider a short demo video link.

## Data safety form

- **Does the app collect or share user data?** Yes, only if the user makes the optional account: the developer's own server (not a third party) then holds the items below. Answer **Yes, collected** and mark every item **Optional**. The app also sends data to the third-party services below, only when those features are used.
- **Data collected (sent off the device):**
  - *Approximate/precise location:* the coordinates of a city the user picks (not the device's location), sent to Open-Meteo for weather. Purpose: app functionality. Optional. Not shared for ads.
  - *Audio files / other:* the title, artist and length of the playing song, sent to lrclib.net for lyrics. Purpose: app functionality. Optional.
  - *Personal info: email address and name:* only if the user signs in to a PocketDesk server. Purpose: account management and app functionality (the leaderboard shows the name). Optional. Held on the developer's own server.
  - *App activity: in-game score (other user-generated content):* the best Cat Hop score, to the same optional server, for the leaderboard.
  - *App info and settings:* page layout and settings, to the same server, so they follow the account between phones.
- **Data shared with third parties:** Open-Meteo and lrclib.net (above). The account data stays on the developer's own server and is not shared. Not used for ads or analytics.
- **Encrypted in transit:** yes (HTTPS) for all of it; the account server is reached over https. Traffic to the laptop is a direct local link and is not sent to the developer.
- **Can users request deletion?** Yes. Accounts are optional. In the app: Edit pages, Account and leaderboard, Delete account and synced data. Play's account-deletion policy also asks for a web link: use the privacy policy's section `https://github.com/Archit-Jain05/Pocket-Desk/blob/main/PRIVACY.md#deleting-your-account`. Without an account, clearing the app's data removes everything.
- **Stored on the device:** pairing token, settings, layout, optional Server page address and key (secure storage), and the optional account's sign-in token. Not collected by the developer.

## Permissions declarations

- `BLUETOOTH_CONNECT`: connects to the user's already-paired laptop over Bluetooth RFCOMM. Core function.
- `INTERNET`: local USB link, Wi-Fi to a Mac, weather and lyrics lookups.
- `VIBRATE`: button feedback.
- `REQUEST_INSTALL_PACKAGES`: **not in the Play build.** The GitHub build declares it to install its own updates; check the bundle's manifest has no such line before uploading.
- No sensitive permissions (location, contacts, SMS, storage, camera, microphone).

## Content rating (questionnaire)

Utility app, no violence, no user-generated content, no sharing between users, no purchases. Expect "Everyone". The game is a cartoon cat jumping over mugs.

## Target audience and other forms

Not designed for children (13+ / general audience, not "primarily children"). No ads. Not a news or health app. Declare no government or financial features.

## Before each release

1. Raise `version:` in `app/pubspec.yaml` (the number after `+` must rise every upload).
2. `cd app && flutter build appbundle --release --flavor play --no-pub` (the file is `build/app/outputs/bundle/playRelease/app-play-release.aab`)
3. Upload `build/app/outputs/bundle/release/app-release.aab` (try Internal testing first).
4. Keep the keystore (`~/pocketdesk-upload.jks`) and `key.properties` backed up.
