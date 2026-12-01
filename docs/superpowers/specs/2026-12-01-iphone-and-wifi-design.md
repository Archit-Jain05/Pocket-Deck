# PocketDeck on iPhone, and over Wi-Fi: design

Written 1 December 2026 from a conversation with the user. Project 1 of 2 in bringing PocketDeck to Apple devices.

## What it is, and why

The user wants to use PocketDeck **from an iPhone**, controlling both their **Windows laptop** and (once project 2 is done) their **Mac**. Android → Windows keeps working as it does today.

The two projects, in this order:

1. **This one: the iPhone app, and the links it needs.** The Flutter app gets an iPhone build. Two new links are added: the iPhone's USB cable and Wi-Fi. Desk on Windows learns both, so the iPhone controls the Windows laptop as soon as this is done.
2. **Later: Desk for macOS.** It reuses this project's link code; only the Mac's pages are new. Not designed here.

One phone controls **one computer at a time** (the user's pick). Each computer has its own pairing and its own pages.

## Goals

- The iPhone app does everything the Android app does, except Bluetooth.
- An iPhone controls the Windows laptop over the USB cable or over Wi-Fi.
- An Android phone can use Wi-Fi too, as a third link next to the cable and Bluetooth.
- One phone knows several computers. Plugging the cable into one switches to it; the computer's name in the title bar switches by hand.
- Over the cable, taps still reach the computer within 200 ms, as in the first design. Over Wi-Fi, they should feel the same on a normal home network.

## Not doing (now)

- **Desk for macOS** (project 2).
- **Bluetooth on the iPhone.** iPhones don't let apps use classic Bluetooth serial links, and Bluetooth Low Energy is too slow for icons and album art.
- **Pairing without a cable** (a QR code, or the code typed over Wi-Fi). Possible later; see *Approaches*.
- **Two computers at once** on one phone.
- **The App Store or TestFlight.** The user installs from Xcode.
- **A tuned iPad layout.** The iPhone build also runs on an iPad (the app already handles tablets), but only the iPhone is checked.

## Must not

Everything in the first design's *Must not* still holds. And:

- **Anything on the Wi-Fi network must not be able to control the computer, or read what's sent.** Wi-Fi is encrypted, Wi-Fi never pairs, and the phone sends its token only to the computer whose identity it learned over the cable.
- **A shortcut meant for one computer must never fire on another.** Each computer has its own pages, and a phone never sends one computer's token to a different one.
- **Android must not get worse.** The adb cable and Bluetooth work as they do today.

## Approaches considered

**How the iPhone app is made.**
1. *Chosen:* **The same Flutter app, with an iPhone build added.** Almost all of it is plain Dart. Only Bluetooth (Kotlin) and the button click (a Kotlin vibration) are Android-only.
2. A native Swift app. Rejected: about 7,000 lines would exist twice.

**How an iPhone connects.** Neither of today's links works on an iPhone: adb is Android-only, and iOS doesn't allow classic Bluetooth serial.
1. *Chosen:* **The cable first, through Apple's USB channel (`usbmuxd`), with Wi-Fi as the wireless link.** The cable is private and needs no network. Wi-Fi serves both phones.
2. Wi-Fi only. Simpler, but always on the network, and nothing for a phone with no Wi-Fi.
3. Bluetooth Low Energy. No cable or network, but slow: icons and album art take seconds.

**One phone, two computers.**
1. *Chosen (the user's pick):* **One at a time.** Each computer has its own pages, and you switch between them.
2. Both at once, with mixed pages. Every page and button would have to say which computer it's for, and the phone would keep two links alive.

**How a phone pairs over Wi-Fi.**
1. *Chosen (the user's pick, "for now"):* **Pair over the cable once, then use Wi-Fi.** You type the same 6-digit code as today, and the cable also gives the phone the computer's identity. There are no new screens.
2. A QR code on the computer's screen, scanned by the phone. No cable is ever needed, but it takes a camera permission, a QR window in Desk and a scanner in the app.
3. The code typed over Wi-Fi. To stop someone on the network from intercepting it, it needs a password-authenticated key exchange, written in both Dart and C#. It's the most code and the easiest to get subtly wrong.

## How it works

```
Phone (Flutter, Android or iPhone)                Computer (Desk)
 Session ── Link
  cable, Android:  connects to 127.0.0.1:47321 ─USB── adb reverse ─────► 127.0.0.1:47321 TCP, plain
  cable, iPhone:   listens on  127.0.0.1:47321 ◄USB── usbmuxd ◄──────── Desk connects in
  Wi-Fi, both:     TLS to <computer>:47322 ────────── home network ───► 0.0.0.0:47322 TLS, never pairs
  Bluetooth, Android only: RFCOMM ─────────────────────────────────────► RFCOMM service
 newline-delimited JSON, protocol v2; on every link, Desk speaks first with `desk`
```

### The computer's identity

On its first run, Desk makes itself a **self-signed TLS certificate** (ECDSA P-256, valid for 100 years) and keeps it in its settings folder. On Windows the file is protected with DPAPI for the current user.

The computer's **id** is the SHA-256 of that certificate (DER), in base64url: 43 characters. It never changes unless the certificate file is deleted. If that happens, phones have to pair again.

### Desk speaks first: `desk`

On every new connection, whatever the link, Desk sends one line before anything else:

```json
{"t":"desk","v":2,"id":"<43 chars>","laptop":"LOQ"}
```

The phone needs it because on a cable it can't know which computer is on the other end. An iPhone may be plugged into the Mac or the Windows laptop, and Android's `127.0.0.1` reaches whichever computer set up `adb reverse`. With `desk`, the phone learns which computer it's talking to before it sends a token, so it never offers one computer's token to another.

The phone waits up to 3 s for `desk`. Without it, the computer is running an old Desk, and the phone says so ("Update PocketDeck on this computer") instead of trying to pair.

### The iPhone's cable

- **The phone listens; the computer connects.** While the app is in front, it listens on its own `127.0.0.1:47321`. That's the only direction Apple's USB channel allows.
- **Desk** talks to `usbmuxd`. On Windows that's the Apple Mobile Device Service at `127.0.0.1:27015`, which comes with Apple's free **Devices** app from the Microsoft Store. (On a Mac it's the built-in `/var/run/usbmuxd` socket, for project 2.)
  - Desk sends `Listen` and keeps the connection open to hear devices come and go (`Attached` and `Detached`). It only uses devices whose `ConnectionType` is `USB`, not ones synced over the network.
  - For each attached iPhone, it sends `Connect` to port 47321 (the port is sent in network byte order) every 2 s until it works. Then the socket is a plain byte stream to the app, served like the loopback TCP link (`StreamConnection` → `Hub`). When it drops, Desk tries again.
  - If the Apple Mobile Device Service isn't there, Desk tries again every 30 s and nothing else changes. The iPhone can still use Wi-Fi.
- **The phone keeps the newest cable connection.** When the app goes to the background, iOS takes its listening socket away, so the app listens again when it comes back to the front.
- The first time the iPhone is plugged into a computer, it may ask to **Trust This Computer**. Tap Trust.

### Wi-Fi

- **Desk listens on port 47322** on all networks, with TLS 1.2 or later and its own certificate. It also announces itself with DNS-SD/Bonjour as `_pocketdeck._tcp`, port 47322, with TXT `id=<id>` and `v=2`. On Windows it announces through Windows' built-in `DnsServiceRegister`, so Apple's Bonjour isn't needed.
- **The phone finds the computer** by browsing `_pocketdeck._tcp` and picking the service whose `id` matches the computer it wants. It tries that service's addresses in turn, starting with the address that worked last time. A computer may have several addresses: Wi-Fi, Ethernet, virtual adapters.
- **The phone checks the certificate.** It connects with `SecureSocket` and accepts the certificate only if its SHA-256 equals the stored id. The certificate is self-signed, so `onBadCertificate` is always called and the fingerprint is the only test. Then the `desk` line's `id` must match too. Only after that does the phone send `hello` with its token.
- **No pairing over Wi-Fi.** Desk answers a `pair` that arrives over Wi-Fi with `denied` and reason `cable`. If a computer no longer knows the phone (`denied` with reason `token` over Wi-Fi), the phone says "*LOQ* doesn't know this phone any more. Plug in the cable to pair again." It doesn't show the keypad.
- **No idle strangers.** A Wi-Fi connection that hasn't sent a valid `hello` within 10 s is closed. Cable connections may sit idle, because the phone keeps a cable to a computer that isn't current open on purpose (see *Several computers*).
- **The Windows firewall:** `install.ps1` adds an inbound rule for Desk on TCP 47322, for **Private** networks only. On public Wi-Fi the firewall blocks it, and only the cable and Bluetooth work.
- Desk announces itself on every network, including public ones. That reveals the computer's name and that PocketDeck runs there, nothing more. Accepted.

### Pairing

Pairing is the same as today (tray → **Pair a device**, a 6-digit code, 2 minutes, one device, five tries). Only these change:

- It works over the **loopback/adb cable, the iPhone cable and Bluetooth**, never over Wi-Fi. `IConnection` gains `MayPair`, false only for Wi-Fi connections, and `Hub` checks it before `TryPair`.
- The phone already knows the computer's `id` and name from `desk`. After `welcome`, it stores them along with the token.
- On the pairing screen, the phone names the computer: "Pair with *LOQ*".

### Several computers on one phone

**The phone's store** becomes:

```
device, place (weather), showAppLabels, stayBright, trackpadSpeed, pagesOpen, showLyrics   ← the phone's own, shared
current: <id>
computers: [ { id, name, token, layout, btAddress?, btName?, lastHost? } ]                     ← one per computer
```

- **A new computer starts with the first-run pages** (`Layout.initial()`).
- **Migration:** today's single `token`/`layout`/`btAddress` becomes one computer with no `id`. The first computer that accepts that token (`welcome` after `hello` with it) gets that `id`. If a computer turns the token down, it is offered to the next computer that connects, until one accepts it or the user pairs afresh.

**The current computer** is the one the deck shows. It changes in two ways:

1. **Plugging in.** A cable connection from computer X counts as plugging in when:
   - it's the first cable since the app started;
   - the cable last reached a different computer; or
   - X's cable was gone for at least 10 s.

   Then X becomes current. If X is unknown, the phone shows "Pair with *X*". When the same computer comes back within 10 s, it's a hiccup, such as Desk restarting, not a plug-in.
2. **By hand.** Tap the computer's name in the title bar and pick another. That choice holds while the cable stays in: a cable to another computer is kept open but idle (no `hello`), so pulling it out and plugging it in again is what switches back.

So "plugging the cable in switches to that computer" holds, and an iPhone charging from the Mac can still control the Windows laptop over Wi-Fi.

**Which link reaches the current computer,** in order:

1. **The cable,** if the computer on it is the current one.
2. **Wi-Fi,** if the computer is found on the network.
3. **Bluetooth** (Android only), if a Bluetooth device is set for this computer.

While on Wi-Fi or Bluetooth, a cable to the current computer that appears takes over at once. Android tries `127.0.0.1:47321` every 5 s to notice it; the iPhone is listening anyway. The swap looks like a short reconnect: the deck already sends its subscriptions again after one.

**Switching computers** closes the link and clears everything the last computer sent: windows, apps, commands, stats, media, the game, volume, widget data and cached icons. Then the deck shows the new computer's pages. The connect screen and "Reconnecting…" use the computer's name in place of "the laptop".

**The title bar** gets the current computer's name, only once the phone knows two or more computers. With one computer nothing changes. A sketch (the look is the builder's, in the deck's style):

```
┌────────────────────────────────────────────────────────────────┐
│  ›   Buttons                        LOQ ▾    ✎   🖱   ▦   🔒    │
└────────────────────────────────────────────────────────────────┘
          tap "LOQ ▾":
          ┌──────────────────────────────┐
          │ ● LOQ          Wi-Fi         │   ← current, and how it's connected
          │   MacBook      on the cable  │   ← found nearby
          │   Old PC       not found     │
          │ ─────────────────────────── │
          │   Forget a computer…         │
          └──────────────────────────────┘
```

**Forgetting** a computer removes its pairing and pages from the phone, after a confirmation. To add a computer, plug the phone into it.

### The iPhone app

- `flutter create --platforms=ios` in `app/`, with the same bundle id as Android's application id (`in.architjain.pocketdeck`) unless Apple refuses it, and the user's own signing team.
- **Landscape only,** like Android: `UISupportedInterfaceOrientations` set to landscape left and right. The home indicator auto-hides (`prefersHomeIndicatorAutoHidden`), and the screen edges defer system gestures, so the trackpad isn't interrupted. The status bar is hidden.
- **The button click** (`deck/buzz`): `UIImpactFeedbackGenerator` (rigid, or light if it feels better), prepared ahead so it's immediate.
- **No Bluetooth:** the Bluetooth choice on the connect screen and `BtLink` are Android-only.
- **Info.plist:** `NSLocalNetworkUsageDescription` ("PocketDeck finds your computer on the Wi-Fi network.") and `NSBonjourServices` = `_pocketdeck._tcp`.
- **The device name** sent in `hello`/`pair` is `iPhone` or `iPad`.
- **In the background,** iOS suspends the app and the link drops. When it comes back to the front, it listens again and reconnects; the existing reconnect loop handles this.
- **The connect screen** on iPhone says "Plug the iPhone into the computer", with "PocketDeck needs to be running there". It doesn't mention USB debugging, and on Windows it adds "and Apple's Devices app".
- `wakelock_plus` and `path_provider` already support iOS.

### Desk on Windows: what changes

- **Identity** (certificate and id), **`desk` first** on every connection, **`MayPair`**.
- **The Wi-Fi listener** (TLS, 47322) and the **DNS-SD announcement**.
- **The usbmuxd client** for iPhones.
- **`install.ps1`:** the firewall rule, and a line pointing iPhone users to Apple's Devices app.
- **Shared code:** whatever doesn't call Windows goes in `Deck.Core`, so the Mac's Desk reuses it. That covers the identity, the `desk` message, the TLS listener, the usbmuxd messages and framing, and the device tracking. Only the DNS-SD call, DPAPI and the `usbmuxd` address are Windows-specific.

### Protocol changes (v2)

- `Version` becomes 2 on both sides, because `desk` changes how a connection starts. An old phone gets `denied` with reason `version`.
- **New laptop → phone message `desk`:** `v` int, `id` string, `laptop` string. It is the first line on every connection.
- **`denied` reason `cable`:** pairing isn't possible over this link.
- **Links:** add the iPhone cable (usbmuxd to the phone's port 47321) and Wi-Fi (TLS on 47322, `_pocketdeck._tcp`).
- **Fixtures:** `desk.json` and `denied-cable.json`. Both sides round-trip them, as with every fixture.

### Testing

- **Dart (`flutter test`):**
  - choosing the current computer (plug-in switches; a pick by hand holds while the cable stays; an unknown computer leads to pairing);
  - the order of links, and the cable taking over;
  - the store migration;
  - the per-computer store;
  - the fingerprint check;
  - `denied` `cable`, and `token` over Wi-Fi;
  - the `desk` timeout;
  - the new fixtures.
  Links are faked, as `bt_link_test` and `session_test` do today.
- **C# (`dotnet test desk`, `Deck.Core` only, which runs on the Mac too):**
  - the usbmuxd header and plist encoding and decoding, against captured bytes;
  - `Attached`/`Detached` tracking, and the `Connect` port byte order;
  - `Hub` sending `desk` first, and refusing `pair` when `MayPair` is false;
  - the identity being made once and loaded after that;
  - a TLS round trip over loopback with the pinned fingerprint.
- **By hand:** add rows to the README's *Full check* for the iPhone on the cable, Wi-Fi, plug-in switching, a pick by hand holding, and Wi-Fi refusing to pair.

## What the user has to do

- **On the Mac:** install Flutter (Xcode is already there) and sign in to Xcode with an Apple ID. With a free account, the app stops opening after 7 days and needs reinstalling from Xcode. A paid developer account ($99 a year) makes each install last a year.
- **On the Windows laptop:** install Apple's **Devices** app from the Microsoft Store (for the iPhone cable), and run `install.ps1` again (for the firewall rule).
- **The Windows side is checked on the Windows laptop.** It can be compiled on the Mac, but only `Deck.Core`'s tests run here.

## Left to the builder

- How the title bar's computer name and the computers sheet look, within the deck's style.
- The exact timings (the 2 s connect retry, the 5 s Android cable check, the 10 s "cable appeared" gap, the 3 s `desk` wait), within reason.
- The Bonjour plugin (`bonsoir` is a good fit: it uses the system's own service browser on iOS and Android, so it doesn't need Apple's multicast entitlement).
- The certificate details beyond "self-signed, pinned by SHA-256". On Windows, load it through a PKCS#12 round trip so Schannel can use its key.
- The wording of messages.
- Listening on IPv6 as well as IPv4 for Wi-Fi.

## Calls made in writing this up (for the user to check)

- **Protocol v2,** with Desk speaking first (`desk`), so the phone knows which computer is on a cable.
- **A computer's id is its certificate's fingerprint,** so Wi-Fi is locked to the computer paired over the cable.
- **The cable switches computers only when plugged in;** a pick by hand holds while it stays in.
- **A new computer starts with the first-run pages,** not a copy of another computer's.
- **No Wi-Fi on/off switch in Desk:** the firewall's Private-only rule keeps it off public networks.
- **The iPhone build runs on iPad too,** unchecked.
