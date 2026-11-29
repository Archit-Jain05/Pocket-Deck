# PocketDeck Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An Android stream deck, built in Flutter, that controls a Windows 11 laptop over a USB cable or Bluetooth. It has pages of pinned apps, the laptop's open windows, game stats that open by themselves, and pages of media, volume and shortcut tiles that you build yourself.

**Architecture:** One repo, three parts.
- `protocol/` holds the message definitions and the shared test examples.
- `desk/` is a C# .NET tray program ("Desk") on the laptop. All the logic lives in a project with no Windows calls, so it can be unit tested. The Windows calls are in a thin project of their own.
- `app/` is the Flutter Android app. Inside it, a `Session` speaks the protocol over a `Link`, which is either TCP through `adb reverse` or Bluetooth RFCOMM.

**Tech Stack:** .NET 10 (LTS), C# 14, WinForms (tray only), CsWin32 for Win32 calls, NAudio.Wasapi, System.Diagnostics.PerformanceCounter, LibreHardwareMonitorLib, NVML (P/Invoke to the driver's `nvml.dll`), Intel PresentMon (console build), xUnit. Flutter stable (3.44 or later) with Dart 3, `lucide_icons_flutter`, `wakelock_plus`, `path_provider`, and Kotlin for the Bluetooth plugin.

**Spec:** `docs/superpowers/specs/2026-11-29-pocketdeck-design.md` (read it first).

## Global Constraints

- Repo root: `D:\Projects\Flutter_projects\PocketDeck`. Commit locally after every task. The remote is `origin` = `https://github.com/Archit-Jain05/Pocket-Deck.git`, branch `main`. Push only when the user asks.
- Laptop: Windows 11 x64. The Desk projects that call Windows target `net10.0-windows10.0.19041.0`. `Deck.Core` targets `net10.0` and has no Windows calls.
- Phone: Android only, Flutter's default `minSdk`, package id `in.architjain.pocketdeck`.
- The wire format is newline-delimited UTF-8 JSON. Every message has `"t"` (its type). Protocol version `1`. A line longer than **1 048 576 bytes** is a protocol error and closes the connection.
- TCP port **47321**, listening on **127.0.0.1 only**.
- Bluetooth RFCOMM service UUID **`6f1a8f2e-3b7c-4d5a-9e21-5c7b0d4e8a13`**, service name "PocketDeck".
- Pairing opens only when the user picks "Pair a device" in the tray. That shows a **6-digit** code, valid **120 s** and for one device. After **5** wrong tries pairing closes until the user picks it again. A device that isn't paired can never open pairing or make the laptop show anything. The token is 32 random bytes in base64url. The laptop stores only its SHA-256.
- Until a connection has said a valid `hello` or `pair`, every message on it is ignored. Only `hello` and `pair` are accepted.
- The phone never sends a path or a command line. It names an app id from the laptop's list, a window handle the laptop listed, or a key combo from the fixed grammar (Task 10).
- Timings:
  - window list polled every **500 ms**, sent only when it changes
  - stats every **1000 ms**, only while some device has subscribed
  - `adb devices` and each device's reverse list checked every **3 s**
  - a game "starts" after **3 s** in the foreground
  - the GPU must be at least **60%** busy for the full-screen rule
- Icons: PNG, **64×64 px**, base64 in `icon` messages, keyed by the exe's path hash, and cached on the phone.
- Pinned apps start unelevated through `explorer.exe "<path>"`, never by starting them directly from Desk, which runs elevated.
- Phone look, copied from Montrack (`D:\Projects\Flutter_projects\MoneyMind`):
  - **Colours:** the `C`/`Tone` colour tokens (`lib/main.dart`, class `C` and class `Tone`).
  - **Surfaces and type:** `Glass`, `DotGround`, `dots()`, `mono()` and `roundButton()` (`lib/look.dart`).
  - **Fonts:** Doto, GeistMono and Rubik (`assets/fonts/`).
  - **Style:** black ground, grey smoked glass, Lucide icons.
- All spacing in multiples of **8**. Copy Montrack's `test/grid_test.dart` into `app/test/` and keep it passing.
- The phone keeps its screen on (`wakelock_plus`) while connected, and nowhere else.
- Never commit secrets, `local.properties`, keystores or `paired.json`.

## Review Focus

1. **The link drops mid-use:** a cable pulled, Bluetooth out of range, or the laptop asleep. The phone shows "Reconnecting…", keeps its pages, and is back within 5 s of the link returning. Desk drops the dead client without throwing. Tests in Task 5 (`Session reconnects after the link closes`) and Task 3 (`Hub forgets a closed client`).
2. **A window closes between the list and the tap.** A stale handle is ignored (`IsWindow` is false), a fresh list is sent, and nothing crashes. Test in Task 6 (`WindowCommands ignores a handle that is not in the last list`).
3. **Unusual titles:** emoji, Hindi script, or 2,000 characters. They survive the protocol unchanged, and the phone cuts them off with an ellipsis. Fixture `windows-unicode.json` in Task 1. Test in Task 7.
4. **Full-screen YouTube in Chrome, or a film in VLC,** is not a game, even with the GPU busy. Test in Task 14 (`a browser filling the screen is never a game`).
5. **Another app on the phone connects to 127.0.0.1:47321,** or the same app with a wrong token. It is ignored, can't open pairing, and can't guess the code: tries count only while the user has opened pairing from the tray, and five misses close it. Two paired devices (phone and tablet) both work at once. Tests in Task 3.

---

## File structure

```
PocketDeck/
  protocol/PROTOCOL.md                  every message, its fields, which way it goes
  protocol/fixtures/*.json              one example line per message; both sides round-trip them
  desk/Desk.sln
  desk/src/Deck.Core/                   net10.0, no Windows calls: protocol, framing, pairing, hub, pure logic
    Protocol/Msg.cs  Protocol/Protocol.cs  Protocol/LineFramer.cs
    Pairing/PairingStore.cs  Hub/Hub.cs  Hub/IConnection.cs  Hub/ICommandHandler.cs
    Windows/TaskbarFilter.cs  Windows/WindowOp.cs
    Apps/AppCatalog.cs  Input/KeyCombo.cs
    Metrics/RateMeter.cs  Metrics/FpsMeter.cs  Metrics/PresentMonCsv.cs
    Games/SteamLibrary.cs  Games/EpicManifests.cs  Games/GameDetector.cs
    Adb/AdbDevices.cs
  desk/src/Deck.Windows/                Windows calls only (CsWin32), each class small
    WindowEnumerator.cs  WindowCommands.cs  IconCache.cs  StartMenuScanner.cs  Launcher.cs
    Input.cs  Volume.cs  MetricsSampler.cs  Nvml.cs  CpuTemp.cs  PresentMonRunner.cs  ForegroundProbe.cs
  desk/src/Desk/                        the tray program: wiring, transports, settings
    Program.cs  TrayContext.cs  TcpServer.cs  AdbReverse.cs  BluetoothServer.cs  Handler.cs  Settings.cs
  desk/tests/Deck.Core.Tests/           xUnit, references Deck.Core and ../../protocol/fixtures
  desk/tools/README.md                  where to get PresentMon (the exe itself is not committed)
  desk/install.ps1                      publishes, then registers the log-on task
  app/                                  Flutter project
    lib/main.dart  lib/look/ (copied from Montrack)
    lib/protocol/msg.dart  lib/protocol/line_codec.dart
    lib/link/link.dart  lib/link/tcp_link.dart  lib/link/bt_link.dart
    lib/session.dart  lib/layout.dart  lib/game_switch.dart
    lib/pages/deck_view.dart  pinned_page.dart  windows_page.dart  stats_page.dart  custom_page.dart
    lib/edit/edit_pages.dart  lib/edit/pick_apps.dart  lib/edit/add_tile.dart  lib/connect_screen.dart
    android/app/src/main/kotlin/in/architjain/pocketdeck/BtLink.kt
    test/…
```

---

### Task 1: Protocol definition and C# messages

**Files:**
- Create: `protocol/PROTOCOL.md`, `protocol/fixtures/*.json`
- Create: `desk/Desk.sln`, `desk/src/Deck.Core/Deck.Core.csproj`, `desk/src/Deck.Core/Protocol/Msg.cs`, `Protocol.cs`, `LineFramer.cs`
- Test: `desk/tests/Deck.Core.Tests/ProtocolTests.cs`, `LineFramerTests.cs`

**Interfaces:**
- Produces, phone to laptop:
  - `Hello(int V, string Device, string? Token)` "hello"
  - `Pair(string Code, string Device)` "pair"
  - `Launch(string Id)` "launch"
  - `WindowCmd(long Hwnd, string Op)` "window", where Op is "toggle", "front" or "minimise"
  - `Keys(string Combo)` "keys"
  - `Media(string Op)` "media", where Op is "playpause", "next", "prev" or "stop"
  - `VolumeCmd(string Op, double? Level)` "volume", where Op is "up", "down", "mute" or "set", and Level is 0..1
  - `IconGet(string Key)` "icon_get"
  - `AppsGet()` "apps_get"
  - `StatsSub(bool On)` "stats_sub"
- Produces, laptop to phone:
  - `Welcome(int V, string Laptop, string Token)` "welcome"
  - `Denied(string Reason)` "denied", where Reason is "pair", "token" or "version"
  - `Windows(IReadOnlyList<WinItem> Items)` "windows"
  - `Apps(IReadOnlyList<AppItem> Items)` "apps"
  - `Icon(string Key, string Png)` "icon"
  - `VolumeState(double Level, bool Muted)` "volume_state"
  - `Game(string State, string Name, int Pid)` "game", where State is "started" or "ended"
  - `Stats(double Cpu, double? Gpu, double? CpuTemp, double? GpuTemp, long RamUsed, long RamTotal, double Down, double Up, double? Fps)` "stats"
  - `Error(string Message)` "error"
- Produces, the item types:
  - `WinItem(long Hwnd, string Title, string Exe, string Icon, bool Active, bool Minimised)`
  - `AppItem(string Id, string Name, string Icon)`
- All the messages above are records deriving from `abstract record Msg`. JSON property names are camelCase.
- Produces, the protocol functions:
  - `static Msg Protocol.Parse(string line)`, which throws `ProtocolException` on bad JSON or an unknown `t`
  - `static string Protocol.Serialize(Msg msg)`, with no trailing newline
  - `sealed class LineFramer { IEnumerable<string> Push(ReadOnlySpan<byte> chunk); }`, which throws `ProtocolException` past 1 048 576 bytes

- [ ] **Step 1: Write `PROTOCOL.md` and the fixtures.**
  - **`PROTOCOL.md`:** a table of every message above, with its direction, fields and units: bytes, bytes per second, 0..1 for levels, and % as 0..100 for CPU and GPU.
  - **Fixtures:** one file per message, holding exactly one JSON line, named after the message type (`hello.json`, `windows.json` and so on).
  - **The unicode fixture:** add `windows-unicode.json`, whose titles are `"नमस्ते 🎮 — Ünïcode"` and a 2,000-character string.
- [ ] **Step 2: Write the failing tests.**

```csharp
[Theory] [MemberData(nameof(FixtureLines))]                      // every file in protocol/fixtures
public void Every_fixture_round_trips(string line) =>
    Assert.Equal(JsonNode.Parse(line)!.ToJsonString(), JsonNode.Parse(Protocol.Serialize(Protocol.Parse(line)))!.ToJsonString());

[Fact] public void Type_may_come_after_other_fields() =>
    Assert.IsType<Launch>(Protocol.Parse("{\"id\":\"a1\",\"t\":\"launch\"}"));

[Fact] public void Unknown_type_is_an_error() =>
    Assert.Throws<ProtocolException>(() => Protocol.Parse("{\"t\":\"format_c\"}"));

[Fact] public void Framer_joins_split_lines_and_splits_joined_ones() {
    var f = new LineFramer();
    Assert.Empty(f.Push("{\"t\":\"ap"u8));
    Assert.Equal(new[] { "{\"t\":\"apps_get\"}", "{\"t\":\"apps_get\"}" }, f.Push("ps_get\"}\n{\"t\":\"apps_get\"}\n"u8));
}

[Fact] public void Framer_rejects_a_line_over_one_mebibyte() =>
    Assert.Throws<ProtocolException>(() => new LineFramer().Push(new byte[1_048_577]).ToList());
```

- [ ] **Step 3:** Run `dotnet test desk`. Expected: FAIL, because the types aren't defined yet.
- [ ] **Step 4: Implement the protocol.**
  - Use `System.Text.Json` polymorphism (`[JsonPolymorphic(TypeDiscriminatorPropertyName = "t")]` with a `[JsonDerivedType]` per record).
  - Set `AllowOutOfOrderMetadataProperties = true` and the camelCase naming policy.
  - Make `LineFramer` split on `\n` and drop a trailing `\r`.
- [ ] **Step 5:** Run `dotnet test desk`. Expected: PASS.
- [ ] **Step 6:** Add a `.gitignore` (the repo already exists) (bin, obj, .dart_tool, build, `*.jks`, `local.properties`, `paired.json`, `desk/tools/*.exe`), and commit "Protocol v1 and C# messages".

### Task 2: Dart messages and line codec

**Files:**
- Create: `app/` (`flutter create --org in.architjain --project-name pocketdeck --platforms android app`)
- Create: `app/lib/protocol/msg.dart`, `app/lib/protocol/line_codec.dart`
- Test: `app/test/protocol_test.dart`

**Interfaces:**
- Consumes: `protocol/fixtures/*.json`, read in tests from `../protocol/fixtures`.
- Produces:
  - `sealed class Msg` with one subclass per Task 1 message, with the same names and fields in camelCase (`Hello`, `Pair`, `Launch`, `WindowCmd`, … `Stats`, `Error`), plus `WinItem` and `AppItem`.
  - `static Msg Msg.parse(String line)`, which throws `FormatException` on bad input.
  - `String Msg.encode()`
  - `class LineCodec { List<String> add(List<int> bytes); }`, a UTF-8 decoder kept across chunks, which throws `FormatException` past 1 048 576 bytes.

- [ ] **Step 1: Write the failing tests.** They mirror Task 1:
  - `every fixture round-trips`: parse, encode, then compare as decoded JSON.
  - `type may come after other fields`
  - `unknown type throws`
  - `codec joins split lines and splits joined ones`: the same bytes as in Task 1.
  - `a multi-byte character split across two chunks survives`: push `"🎮"`'s 4 bytes as 2 and 2, inside a line.
  - `codec rejects a line over one mebibyte`
- [ ] **Step 2:** Run `cd app && flutter test test/protocol_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement `msg.dart` and `line_codec.dart`.** Make `Msg.parse` switch on `json['t']`. For `LineCodec`, use `Utf8Decoder` in chunked conversion so a split character isn't broken.
- [ ] **Step 4:** Run `flutter test`. Expected: PASS.
- [ ] **Step 5:** Commit "Dart messages and line codec".

### Task 3: Pairing and the connection hub

**Files:**
- Create: `desk/src/Deck.Core/Pairing/PairingStore.cs`, `Hub/Hub.cs`, `Hub/IConnection.cs`, `Hub/ICommandHandler.cs`
- Test: `desk/tests/Deck.Core.Tests/PairingTests.cs`, `HubTests.cs`

**Interfaces:**
- Consumes: `Protocol`, `Msg`, `LineFramer` (Task 1).
- Produces:
  - `sealed class PairingStore(string path, TimeProvider clock)`, which persists `{ device, sha256 }[]` as JSON at `path`. Members:
    - `string Open()`: opens pairing for 120 s with a fresh code and returns the code. Only the tray calls it.
    - `bool IsOpen { get; }`: false once 120 s pass, a device pairs, or the fifth wrong try lands.
    - `string? TryPair(string code, string device)`: returns the token, or null. Always null while pairing is closed.
    - `bool IsKnown(string token)`
  - `interface IConnection { string Id { get; } Task SendAsync(Msg m); void Close(); }`
  - `interface ICommandHandler { Task OnCommandAsync(IConnection from, Msg m); Task OnPairedAsync(IConnection c); }`
  - `sealed class Hub(PairingStore pairing, ICommandHandler handler, string laptopName)`, with these members:
    - `Task OnLineAsync(IConnection c, string line)`
    - `void OnClosed(IConnection c)`
    - `Task BroadcastAsync(Msg m)`, which goes to paired connections only
    - `int Subscribers { get; }`, which counts paired connections that sent `StatsSub(true)`

- [ ] **Step 1: Write the failing tests.** Use a fake `IConnection` that records what it was sent.

```csharp
[Fact] public async Task Unpaired_hello_is_denied_and_opens_nothing() {
    var (hub, pairing, a) = Make();
    await hub.OnLineAsync(a, """{"t":"hello","v":1,"device":"S25"}""");
    Assert.Equal("pair", Assert.IsType<Denied>(a.Sent.Single()).Reason);
    Assert.False(pairing.IsOpen);
}
[Fact] public async Task Pair_while_closed_is_denied() { /* no Open(); pair with any code → Denied("pair"), handler never called */ }
[Fact] public async Task Commands_before_pairing_are_ignored() { /* Launch from an unpaired connection never reaches the handler */ }
[Fact] public async Task Right_code_pairs_and_the_token_works_next_time() { /* Open(); pair → Welcome with token, IsOpen false; new connection hello{token} → Welcome, handler.OnPairedAsync called */ }
[Fact] public async Task Five_wrong_codes_close_pairing() { /* Open(); 5 bad pairs → IsOpen false; the right code is now denied too */ }
[Fact] public void Code_expires_after_120_seconds() { /* Open(); advance FakeTimeProvider 121 s; IsOpen false, the code is rejected */ }
[Fact] public async Task Two_paired_devices_both_get_broadcasts() { /* phone and tablet paired; Broadcast Windows → both Sent contain it */ }
[Fact] public async Task Hub_forgets_a_closed_client() { /* OnClosed then Broadcast → closed fake not sent; no exception */ }
[Fact] public async Task Wrong_version_is_denied() { /* hello v:2 → Denied("version") */ }
[Fact] public void Store_keeps_only_the_hash() { /* file text does not contain the token */ }
```

- [ ] **Step 2:** Run `dotnet test desk`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Compare codes with `CryptographicOperations.FixedTimeEquals`.
  - Generate tokens with `RandomNumberGenerator.GetBytes(32)`.
  - Use the `TimeProvider` everywhere, and `FakeTimeProvider` from `Microsoft.Extensions.TimeProvider.Testing` in tests.
- [ ] **Step 4:** Run `dotnet test desk`. Expected: PASS.
- [ ] **Step 5:** Commit "Pairing and hub".

### Task 4: Tray program, TCP over USB, and adb reverse

**Files:**
- Create: `desk/src/Desk/Desk.csproj` (WinExe, UseWindowsForms, net10.0-windows10.0.19041.0) with `Program.cs`, `TrayContext.cs`, `TcpServer.cs`, `AdbReverse.cs`, `Handler.cs` and `Settings.cs`
- Create: `desk/src/Deck.Core/Adb/AdbDevices.cs`, and `desk/install.ps1`
- Test: `desk/tests/Deck.Core.Tests/AdbDevicesTests.cs`

**Interfaces:**
- Consumes: `Hub`, `PairingStore`, `IConnection` and `ICommandHandler` (Task 3), and `LineFramer` (Task 1).
- Produces:
  - `static IReadOnlyList<string> AdbDevices.ParseSerials(string output)`: the serials in state `device` only.
  - `static bool AdbDevices.HasReverse(string listOutput, int port)`: true if a line of `adb reverse --list` ends with `tcp:<port> tcp:<port>`.
  - `sealed class TcpServer(Hub hub)`, with `Start()` binding `127.0.0.1:47321` (one `IConnection` per socket) and `Stop()`.
  - `sealed class AdbReverse(string adbPath)`: polls every 3 s. For each ready serial it runs `adb -s <serial> reverse --list`, and runs `adb -s <serial> reverse tcp:47321 tcp:47321` only if `HasReverse` is false. It remembers no serials, so a replugged cable or a restarted adb server (Android Studio restarts it) gets the forward back within 3 s.
  - `sealed class Settings`, stored as JSON at `%AppData%\PocketDeck\settings.json` with these fields:
    - `string AdbPath`
    - `List<string> AlwaysGames`
    - `List<string> NeverGames`
    - `string PresentMonPath`
  - `Handler : ICommandHandler`, which dispatches to the later tasks' services. For now it only acknowledges `apps_get` with an empty `Apps`.

- [ ] **Step 1: Write the failing tests.**

```csharp
[Fact] public void Only_ready_devices_count() => Assert.Equal(
    new[] { "RZCY621AGJF", "192.168.29.24:44141" },
    AdbDevices.ParseSerials("List of devices attached\nRZCY621AGJF\tdevice\nemulator-5554\toffline\n192.168.29.24:44141\tdevice\nX\tunauthorized\n\n"));

[Theory]
[InlineData("RZCY621AGJF tcp:47321 tcp:47321\n", true)]
[InlineData("UsbFfs tcp:47321 tcp:47321\r\n", true)]
[InlineData("RZCY621AGJF tcp:8081 tcp:8081\n", false)]
[InlineData("", false)]
public void Reverse_is_spotted(string list, bool expected) => Assert.Equal(expected, AdbDevices.HasReverse(list, 47321));
```

- [ ] **Step 2:** Run `dotnet test desk`. Expected: FAIL.
- [ ] **Step 3: Implement `ParseSerials`, `HasReverse`, `TcpServer`, `AdbReverse` and `TrayContext`.**
  - **`TcpServer`:** a `TcpListener` on `IPAddress.Loopback`, with one read loop per client feeding a `LineFramer`. A protocol error closes that client only.
  - **`AdbReverse`:** find `adb` from `Settings.AdbPath`, else on PATH, else at `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`.
  - **`TrayContext`:** an `ApplicationContext` with a `NotifyIcon`. Its menu has "Pair a device" (calls `pairing.Open()` and shows the code in a balloon), "This is a game" and "Not a game" (wired up in Task 14), "Open settings folder" and "Quit". Nothing else shows a balloon.
- [ ] **Step 4: Write `install.ps1`.** It runs elevated, publishes `desk/src/Desk` as a self-contained single file to `%LocalAppData%\PocketDeck`, and registers the log-on task with highest privileges:

  `schtasks /Create /TN PocketDeck /TR "\"<exe>\"" /SC ONLOGON /RL HIGHEST /F`

  It then starts the task.
- [ ] **Step 5: Check it by hand.**
  1. Run `dotnet test desk`. Expected: PASS.
  2. Run Desk from Visual Studio as administrator.
  3. With the phone on USB, `adb reverse --list` shows `tcp:47321 tcp:47321`.
  4. Unplug the cable and plug it back in: within 3 s, `adb reverse --list` shows it again.
- [ ] **Step 6:** Commit "Tray program with USB transport".

### Task 5: Phone session, TCP link, pairing screen

**Files:**
- Create: `app/lib/link/link.dart`, `tcp_link.dart`, `app/lib/session.dart`, `app/lib/connect_screen.dart`, and `app/lib/look/` (copied from Montrack: `Tone`, `C`, `Glass`, `DotGround`, `dots`, `mono`, `roundButton` and fonts)
- Modify: `app/lib/main.dart`, `app/pubspec.yaml` (adding `wakelock_plus`, `path_provider`, `lucide_icons_flutter`, and the fonts)
- Test: `app/test/session_test.dart`, and `app/test/grid_test.dart` (copied from Montrack)

**Interfaces:**
- Consumes: `Msg` and `LineCodec` (Task 2).
- Produces:
  - `abstract interface class Link { Stream<String> get lines; void send(String line); Future<void> close(); }`, with lines closing when the link drops.
  - `class TcpLink implements Link { static Future<TcpLink> connect({int port = 47321}); }`
  - `enum LinkState { searching, pairing, connected, reconnecting }`
  - `class Session`, constructed as `Session({required Future<Link> Function() open, required Store store, Duration retry = const Duration(seconds: 2)})`, with these members:
    - `ValueNotifier<LinkState> state`
    - `ValueNotifier<String?> laptop`
    - `ValueNotifier<List<WinItem>> windows`
    - `ValueNotifier<List<AppItem>> apps`
    - `ValueNotifier<Stats?> stats`
    - `ValueNotifier<Game?> game`
    - `ValueNotifier<VolumeState?> volume`
    - `void send(Msg m)`
    - `Future<void> pair(String code)`
    - `Future<Uint8List?> icon(String key)`: memory cache plus a request, completing when the `Icon` arrives, or null after 3 s.
    - `void start()` and `void stop()`
  - `class Store`, kept as a JSON file in app documents, with these members:
    - `String? token`
    - `String device`
    - `Layout? layout` (filled in by Task 9)
    - `Future<void> save()`

- [ ] **Step 1: Write the failing tests.** Use a fake `Link` built on a `StreamController`.
  - `hello carries the saved token`: the first line sent is `Hello(v:1, device, token)`.
  - `denied pair moves to pairing and pair sends the code`: after `Denied('pair')`, the state is pairing, and `pair('123456')` sends `Pair`.
  - `welcome stores the token and connects`: the state is connected, and `store.token` is set.
  - `Session reconnects after the link closes`: after the fake link closes, the state is reconnecting. The `open` callback is called again within `retry`, and after `Welcome` the state is connected.
  - `windows message updates the list`
  - `icon request resolves when the icon arrives and times out to null`
- [ ] **Step 2:** Run `flutter test`. Expected: FAIL.
- [ ] **Step 3: Implement `Link`, `TcpLink` (`Socket.connect('127.0.0.1', port)`) and `Session`.**
  - **Retry:** 2 s, growing to 8 s at most, resetting to 2 s once connected.
  - **Screen:** turn the wakelock on while connected and off otherwise.
  - **`ConnectScreen`:** shows "Plug the phone into the laptop" while searching, the 6-digit pad (reuse the keypad style from Montrack's Add screen) with the line "On the laptop: tray icon → Pair a device" while pairing, and "Reconnecting…" while reconnecting.
- [ ] **Step 4: Check it by hand.**
  1. Run `flutter test`. Expected: PASS.
  2. With the phone on USB and Desk running, the phone pairs with the code from the tray and shows "Connected to <laptop>".
- [ ] **Step 5:** Commit "Phone session over USB with pairing".

### Task 6: Windows list and switching (Desk)

**Files:**
- Create: `desk/src/Deck.Core/Windows/TaskbarFilter.cs`, `WindowOp.cs`
- Create: `desk/src/Deck.Windows/Deck.Windows.csproj` (CsWin32 with a `NativeMethods.txt`), `WindowEnumerator.cs`, `WindowCommands.cs`, `IconCache.cs`
- Modify: `desk/src/Desk/Handler.cs`, `Program.cs` (a 500 ms timer that pushes `Windows` when the list differs)
- Test: `desk/tests/Deck.Core.Tests/TaskbarFilterTests.cs`, `WindowOpTests.cs`

**Interfaces:**
- Consumes: `Hub.BroadcastAsync` (Task 3), and `WinItem`, `WindowCmd` and `Icon` (Task 1).
- Produces:
  - `record WindowFacts(long Hwnd, string Title, bool Visible, bool Cloaked, bool ToolWindow, bool AppWindow, bool HasOwner)`
  - `static bool TaskbarFilter.IsTaskbarWindow(WindowFacts f)`
  - `static string WindowOp.Decide(string op, bool isForeground, bool isMinimised)`, returning `"front"` or `"minimise"`
  - `static bool WindowOp.ShouldApply(long hwnd, IReadOnlyList<WinItem> lastList, bool isWindow)`: true only if the handle is in the last list sent and still exists
  - `sealed class WindowEnumerator { IReadOnlyList<WinItem> List(); }`
  - `sealed class WindowCommands { bool Apply(long hwnd, string op, IReadOnlyList<WinItem> lastList); }`, which returns false and does nothing if the handle isn't in `lastList` or `IsWindow` is false
  - `sealed class IconCache { string KeyFor(string exePath); string? Png(string key); }`, where the key is the first 16 hex of the SHA-1 of the lowercased path

- [ ] **Step 1: Write the failing tests.**

```csharp
[Theory]
[InlineData(true,  false, false, false, false, "Chrome", true)]   // ordinary window
[InlineData(false, false, false, false, false, "Hidden", false)]  // not visible
[InlineData(true,  true,  false, false, false, "Store",  false)]  // cloaked (other desktop / suspended app)
[InlineData(true,  false, true,  false, false, "Tool",   false)]  // tool window
[InlineData(true,  false, false, false, true,  "Dialog", false)]  // owned, no APPWINDOW
[InlineData(true,  false, false, true,  true,  "Owned",  true)]   // owned but APPWINDOW
[InlineData(true,  false, false, false, false, "",       false)]  // no title
public void Taskbar_rule(bool visible, bool cloaked, bool tool, bool app, bool owner, string title, bool expected) =>
    Assert.Equal(expected, TaskbarFilter.IsTaskbarWindow(new(1, title, visible, cloaked, tool, app, owner)));

[Theory]
[InlineData("toggle", true,  false, "minimise")]
[InlineData("toggle", false, false, "front")]
[InlineData("toggle", false, true,  "front")]
[InlineData("minimise", false, false, "minimise")]
[InlineData("front", true, false, "front")]
public void Toggle_rule(string op, bool fg, bool min, string expected) => Assert.Equal(expected, WindowOp.Decide(op, fg, min));
```

  Add `WindowCommands ignores a handle that is not in the last list`. `WindowOp.ShouldApply(42, [item with Hwnd 7], true)` is false, `(7, [Hwnd 7], false)` is false, and `(7, [Hwnd 7], true)` is true. `WindowCommands.Apply` calls it before touching any window.
- [ ] **Step 2:** Run `dotnet test desk`. Expected: FAIL.
- [ ] **Step 3: Implement the Windows calls.**
  - **`WindowEnumerator`:** `EnumWindows`, `GetWindowTextW`, `IsWindowVisible`, `GetWindowLongPtr(GWL_EXSTYLE)` (`WS_EX_TOOLWINDOW`, `WS_EX_APPWINDOW`), `GetWindow(GW_OWNER)`, `DwmGetWindowAttribute(DWMWA_CLOAKED)`, `IsIconic`, `GetForegroundWindow`, `GetWindowThreadProcessId` and `QueryFullProcessImageName`.
  - **`WindowCommands`:** to bring a window to the front, call `ShowWindow(SW_RESTORE)` if it is minimised, then send Alt down and Alt up with `SendInput`, then `SetForegroundWindow`. To minimise, call `ShowWindow(SW_MINIMIZE)`.
  - **`IconCache`:** try `WM_GETICON` (`ICON_BIG`), then `GetClassLongPtr(GCLP_HICON)`, then `Icon.ExtractAssociatedIcon(exe)`. Render to 64×64 PNG and cache by key.
  - **`Handler`:** on `IconGet`, reply with `Icon(key, png)`.
- [ ] **Step 4: Check it by hand.**
  1. Run `dotnet test desk`. Expected: PASS.
  2. Open a full-screen game (borderless and exclusive), then send `WindowCmd(toggle)` for Chrome from a quick test client (`ncat 127.0.0.1 47321` after pairing). Chrome comes to the front.
- [ ] **Step 5:** Commit "Window list and switching".

### Task 7: Windows page (phone)

**Files:**
- Create: `app/lib/pages/deck_view.dart` (a `PageView` of the layout's pages, with a dot indicator), `app/lib/pages/windows_page.dart`
- Test: `app/test/windows_page_test.dart`

**Interfaces:**
- Consumes: `Session.windows`, `Session.icon` and `Session.send` (Task 5), and `WinItem` and `WindowCmd` (Task 2).
- Produces:
  - `class DeckView extends StatefulWidget { const DeckView({required Session session, required List<Widget> pages}); }`, which exposes a `PageController` through a `DeckViewState.jumpTo(int index)` used by Task 15. Task 9 swaps `pages` for a `Layout`.
  - `class WindowsPage extends StatelessWidget { const WindowsPage({required Session session}); }`

- [ ] **Step 1: Write the failing tests.** Render with a fake session.
  - `a tile per window with its title`
  - `tapping a tile sends toggle for its handle`: the sent message is `WindowCmd(hwnd, 'toggle')`.
  - `the active window is marked`
  - `a minimised window is dimmed`
  - `a 2000-character title is cut off with an ellipsis and does not overflow`: no `FlutterError` from overflow, and `Text.overflow` is ellipsis.
- [ ] **Step 2:** Run `flutter test`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - A grid of `Glass` tiles: tile width 160 on a phone and 200 on a tablet (`SliverGridDelegateWithMaxCrossAxisExtent`), with an 8 px gap.
  - Each tile has a 48 px icon, two lines of title, and an accent rim when active.
  - Use `HapticFeedback.selectionClick` on tap.
- [ ] **Step 4:** Run `flutter test`. Expected: PASS. Then check on the phone: tapping switches windows on the laptop.
- [ ] **Step 5:** Commit "Windows page".

### Task 8: App list and launching (Desk)

**Files:**
- Create: `desk/src/Deck.Core/Apps/AppCatalog.cs`, `desk/src/Deck.Windows/StartMenuScanner.cs`, `Launcher.cs`
- Modify: `desk/src/Desk/Handler.cs` (`AppsGet` replies with `Apps`; `Launch` runs it)
- Test: `desk/tests/Deck.Core.Tests/AppCatalogTests.cs`

**Interfaces:**
- Consumes: `IconCache.KeyFor` (Task 6), and `AppItem` and `Launch` (Task 1).
- Produces:
  - `record AppEntry(string Id, string Name, string Path)`
  - `static IReadOnlyList<AppEntry> AppCatalog.Build(IEnumerable<(string root, string path)> shortcuts)`:
    - **Id:** the first 12 hex of the SHA-1 of the lowercased path relative to its root.
    - **Name:** the file name without its extension.
    - **Duplicates:** for the same name, prefer the user's own Start menu root.
    - **Excluded:** names containing "uninstall", "readme" or "help".
    - **Order:** sorted by name.
  - `static AppEntry? AppCatalog.Find(IReadOnlyList<AppEntry> all, string id)`
  - `sealed class StartMenuScanner { IEnumerable<(string root, string path)> Scan(); }`, covering `*.lnk` and `*.url` under `%ProgramData%\Microsoft\Windows\Start Menu\Programs` and `%AppData%\Microsoft\Windows\Start Menu\Programs`
  - `static void Launcher.Start(AppEntry app)`, which runs `explorer.exe "<path>"`

- [ ] **Step 1: Write the failing tests.**
  - `ids are stable across scans`: the same input gives the same ids.
  - `user start menu wins a name clash`
  - `uninstallers are left out`
  - `Find returns null for an unknown id`: Desk must never launch something not in the list.
- [ ] **Step 2:** Run `dotnet test desk`. Expected: FAIL.
- [ ] **Step 3: Implement.** The `Launch` handler calls `AppCatalog.Find`, and on null replies `Error("That app isn't on the laptop's list any more.")`. The catalogue is rescanned when `AppsGet` arrives, at most once every 30 s. Icons for `.lnk` files come from the shortcut's target through `IconCache`.
- [ ] **Step 4: Check it by hand.**
  1. Run `dotnet test desk`. Expected: PASS.
  2. Check that Notepad, launched from the deck, runs unelevated: Task Manager → Details → Elevated = No.
- [ ] **Step 5:** Commit "App list and launching".

### Task 9: Layout, pinned page and page editor (phone)

**Files:**
- Create: `app/lib/layout.dart`, `app/lib/pages/pinned_page.dart`, `app/lib/edit/edit_pages.dart`, `app/lib/edit/pick_apps.dart`
- Modify: `app/lib/pages/deck_view.dart` (the constructor becomes `DeckView({required Session session, required Layout layout})` and builds one page per `DeckPage`), `app/lib/session.dart` (`Store.layout`)
- Test: `app/test/layout_test.dart`, `app/test/pinned_page_test.dart`

**Interfaces:**
- Consumes: `Session.apps`, `send(AppsGet())`, `send(Launch(id))` and `Store` (Task 5).
- Produces:
  - `enum PageKind { pinned, windows, stats, custom }`
  - `sealed class Tile` with these subclasses:
    - `AppTile(String appId)`
    - `MediaTile(String op)`
    - `VolumeTile(String op)`, where op is up, down, mute or slider
    - `KeysTile(String combo, String label)`
  - `class DeckPage { String id; PageKind kind; String title; List<Tile> tiles; }`
  - `class Layout`, with these members:
    - `List<DeckPage> pages`
    - `int get statsIndex`, which is -1 if there is none
    - `Map toJson()` and `factory Layout.fromJson(Map j)`
    - `static Layout initial()`, which is [Pinned (empty), Windows, Game stats]
  - `class PinnedPage extends StatelessWidget { PinnedPage({required Session session, required DeckPage page}); }`
  - `Future<Layout?> editPages(BuildContext, Layout)`: add, rename, reorder and remove pages. The stats page can't be removed, only moved.
  - `Future<List<String>?> pickApps(BuildContext, Session, List<String> chosen)`

- [ ] **Step 1: Write the failing tests.**
  - `layout round-trips through JSON` for every tile kind.
  - `initial layout has pinned, windows, stats`
  - `an unknown tile kind in saved JSON is skipped, not a crash`: this is for a newer app version's saved layout.
  - `pinned tile for an app no longer on the laptop shows as unavailable and sends nothing`
  - `tapping a pinned app sends Launch with its id`
- [ ] **Step 2:** Run `flutter test`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - **Pinned page:** a grid like the Windows page's, plus an "Edit" tile that opens `pickApps`.
  - **App picker:** a searchable list from `Session.apps`, multi-select, ordered by the order you pick.
  - **Editing:** a long press on the page dots opens `editPages`.
  - **Saving:** every change saves `Store`.
- [ ] **Step 4:** Run `flutter test`. Expected: PASS. Then pin three apps on the phone and launch each.
- [ ] **Step 5:** Commit "Layout, pinned apps and page editor".

### Task 10: Keys, media and volume (Desk)

**Files:**
- Create: `desk/src/Deck.Core/Input/KeyCombo.cs`, `desk/src/Deck.Windows/Input.cs`, `Volume.cs`
- Modify: `desk/src/Desk/Handler.cs` (`Keys`, `Media`, `VolumeCmd`; push `VolumeState` on change and on pairing)
- Test: `desk/tests/Deck.Core.Tests/KeyComboTests.cs`

**Interfaces:**
- Consumes: `Keys`, `Media`, `VolumeCmd` and `VolumeState` (Task 1), and `ICommandHandler.OnPairedAsync` (Task 3).
- Produces:
  - `static IReadOnlyList<ushort> KeyCombo.Parse(string combo)`, returning Windows virtual-key codes, modifiers first, in the order given. The grammar:
    - Tokens are joined by `+` and are case-insensitive.
    - Modifiers: `ctrl`, `shift`, `alt`, `win`.
    - The single main key, which comes last, is one of:
      - `a`–`z`, `0`–`9`, `f1`–`f24`
      - `enter`, `esc`, `tab`, `space`, `backspace`, `delete`, `insert`, `home`, `end`, `pgup`, `pgdn`
      - `up`, `down`, `left`, `right`, `printscreen`
    - Anything else throws `FormatException`.
  - `static void Input.Press(IReadOnlyList<ushort> vks)`: presses down in order, releases in reverse, all in one `SendInput` call.
  - `static void Input.Media(string op)`: one of `VK_MEDIA_PLAY_PAUSE`, `VK_MEDIA_NEXT_TRACK`, `VK_MEDIA_PREV_TRACK`, `VK_MEDIA_STOP`.
  - `sealed class Volume : IDisposable`, with these members:
    - `double Level`
    - `bool Muted`
    - `void Apply(string op, double? level)`: up and down step by 0.05, clamped to 0..1.
    - `event Action<double, bool> Changed`, raised from `AudioEndpointVolume.OnVolumeNotification`, debounced to 100 ms.

- [ ] **Step 1: Write the failing tests.**

```csharp
[Fact] public void Ctrl_shift_m() => Assert.Equal(new ushort[] { 0x11, 0x10, 0x4D }, KeyCombo.Parse("Ctrl+Shift+M"));
[Fact] public void Win_d() => Assert.Equal(new ushort[] { 0x5B, 0x44 }, KeyCombo.Parse("win+d"));
[Fact] public void F13() => Assert.Equal(new ushort[] { 0x7C }, KeyCombo.Parse("f13"));
[Theory] [InlineData("")] [InlineData("ctrl")] [InlineData("ctrl+")] [InlineData("ctrl+a+b")] [InlineData("cmd /c del")] [InlineData("f25")]
public void Rejects(string bad) => Assert.Throws<FormatException>(() => KeyCombo.Parse(bad));
```

- [ ] **Step 2:** Run `dotnet test desk`. Expected: FAIL.
- [ ] **Step 3: Implement.** Use `MMDeviceEnumerator().GetDefaultAudioEndpoint(Render, Multimedia)` from NAudio.Wasapi. When the default device changes, rebind to the new one. A bad combo in a `Keys` message is answered with `Error("That shortcut isn't valid.")`.
- [ ] **Step 4: Check it by hand.**
  1. Run `dotnet test desk`. Expected: PASS.
  2. `keys win+d` shows the desktop, `media playpause` pauses Spotify, and `volume set 0.3` moves the Windows volume slider.
- [ ] **Step 5:** Commit "Keys, media and volume".

### Task 11: Custom pages (phone)

**Files:**
- Create: `app/lib/pages/custom_page.dart`, `app/lib/edit/add_tile.dart`
- Modify: `app/lib/pages/deck_view.dart`
- Test: `app/test/custom_page_test.dart`

**Interfaces:**
- Consumes: `Layout`, the `Tile` kinds and `editPages` (Task 9), and `Session.send` and `Session.volume` (Task 5).
- Produces:
  - `class CustomPage extends StatelessWidget { CustomPage({required Session session, required DeckPage page, required ValueChanged<DeckPage> onChanged}); }`
  - `Future<Tile?> addTile(BuildContext)`: choose media, volume or shortcut. For a shortcut, the combo is built from modifier chips plus one key from a list matching the Task 10 grammar, so it can never be invalid. It also takes a label.

- [ ] **Step 1: Write the failing tests.**
  - `media tile sends its op`
  - `volume slider sends set with the dragged level, at most every 100 ms`
  - `the slider follows volume_state from the laptop`
  - `shortcut tile sends its combo`
  - `the shortcut builder can only produce combos the laptop accepts`: build every listed key with every modifier set, and check each matches the regex `^((ctrl|shift|alt|win)\+)*[a-z0-9]+$`, all keys belonging to the Task 10 list.
- [ ] **Step 2:** Run `flutter test`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Tiles share the `Glass` grid from Task 7.
  - The volume slider tile spans two columns.
  - Long-press a tile to remove or move it.
- [ ] **Step 4:** Run `flutter test`. Expected: PASS. Then build a page on the phone with play/pause, a volume slider and Win+D, and use each.
- [ ] **Step 5:** Commit "Custom pages".

### Task 12: Metrics (Desk)

**Files:**
- Create: `desk/src/Deck.Core/Metrics/RateMeter.cs`, `desk/src/Deck.Windows/MetricsSampler.cs`, `Nvml.cs`, `CpuTemp.cs`
- Modify: `desk/src/Desk/Program.cs` (a 1000 ms timer, running only while `Hub.Subscribers > 0` or a game is on; sends `Stats`)
- Test: `desk/tests/Deck.Core.Tests/RateMeterTests.cs`

**Interfaces:**
- Consumes: `Hub.Subscribers` and `Hub.BroadcastAsync` (Task 3), and `Stats` and `StatsSub` (Task 1).
- Produces:
  - `sealed class RateMeter { double? Add(long total, DateTimeOffset at); }`: bytes per second since the previous sample. It returns null on the first sample, when the counter went backwards (an adapter reset), or when less than 100 ms has passed.
  - `sealed class MetricsSampler : IDisposable { Stats Sample(double? fps); }`, where every source that fails gives null, apart from CPU and RAM, which always work.
  - `sealed class Nvml : IDisposable`, with `static Nvml? TryOpen()`, `double? GpuLoad()`, `double? GpuTemp()` and `long? GpuMemUsed()`.
  - `sealed class CpuTemp : IDisposable { static CpuTemp? TryOpen(); double? Read(); }`

- [ ] **Step 1: Write the failing tests.**
  - `first sample is null`
  - `1 MB over 1 s is 1 MB/s`
  - `a counter that goes backwards gives null, then recovers`
  - `samples closer than 100 ms give null`
- [ ] **Step 2:** Run `dotnet test desk`. Expected: FAIL.
- [ ] **Step 3: Implement the sources.**
  - **CPU:** `PerformanceCounter("Processor Information", "% Processor Utility", "_Total")`, reading once at start to discard the first value, and capped at 100.
  - **RAM:** `GlobalMemoryStatusEx`.
  - **Network:** the sum of `GetIPv4Statistics().BytesReceived/BytesSent` over adapters that are up and not loopback or tunnel, fed through `RateMeter`.
  - **NVML:** P/Invoke `nvml.dll` (`nvmlInit_v2`, `nvmlDeviceGetHandleByIndex_v2(0)`, `nvmlDeviceGetUtilizationRates`, `nvmlDeviceGetTemperature(NVML_TEMPERATURE_GPU = 0)`, `nvmlDeviceGetMemoryInfo`).
  - **CPU temperature:** LibreHardwareMonitorLib's `Computer { IsCpuEnabled = true }`. Read the "CPU Package" sensor (Intel) or "Core (Tctl/Tdie)" (AMD), else the highest CPU temperature sensor.
  - **Verify before relying on CPU temperature:** older LibreHardwareMonitor releases load the WinRing0 driver, which Microsoft Defender blocks. Use a release that doesn't. If the driver can't load, `TryOpen` returns null and CPU temperature is reported as null.
- [ ] **Step 4: Check it by hand.**
  1. Run `dotnet test desk`. Expected: PASS.
  2. With the laptop idle, then running a game: `stats` lines show plausible CPU, GPU, temperatures and network figures, against Task Manager.
- [ ] **Step 5:** Commit "Metrics".

### Task 13: FPS through PresentMon (Desk)

**Files:**
- Create: `desk/src/Deck.Core/Metrics/PresentMonCsv.cs`, `FpsMeter.cs`, `desk/src/Deck.Windows/PresentMonRunner.cs`, `desk/tools/README.md`
- Test: `desk/tests/Deck.Core.Tests/PresentMonTests.cs`, with `desk/tests/Deck.Core.Tests/fixtures/presentmon-v1.csv` and `presentmon-v2.csv` (a header and 10 rows each)

**Interfaces:**
- Consumes: `MetricsSampler.Sample(double? fps)` (Task 12).
- Produces:
  - `static int PresentMonCsv.FrameColumn(string header)`: the index of `MsBetweenPresents`, else `FrameTime`, else -1.
  - `static double? PresentMonCsv.FrameMs(string line, int column)`: null for a bad or empty field.
  - `sealed class FpsMeter(TimeProvider clock) { void Add(double frameMs); double? Fps(); }`: frames in the last 1 s. It returns null if no frame arrived in the last 2 s.
  - `sealed class PresentMonRunner(string exePath) : IDisposable { void Watch(int pid); void Stop(); double? Fps(); }`, which starts PresentMon hidden for that process id with output to stdout.

- [ ] **Step 1: Write the failing tests.**
  - `finds the frame column in both versions`
  - `reads frame times from the fixture rows`
  - `a blank or text field is null`
  - `60 frames of 16.7 ms in a second is 60 fps`
  - `no frames for 2 s is null`
- [ ] **Step 2:** Run `dotnet test desk`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - **Runner:** check `PresentMon --help` for the installed version's exact flags. It must target one process id, write CSV to stdout, and use a fixed session name so a crash doesn't leave sessions behind. Use the stop-existing-session flag.
  - **Reading:** read the header first, then feed each line to `FpsMeter`.
  - **Missing exe:** if `Settings.PresentMonPath` doesn't exist, `Fps()` is always null.
  - **`tools/README.md`:** say to download the console build from Intel's PresentMon GitHub releases (MIT licence), and to put the exe path in settings.
- [ ] **Step 4: Check it by hand.**
  1. Run `dotnet test desk`. Expected: PASS.
  2. With a game running, the `fps` in `stats` matches the game's own counter to within ±5.
- [ ] **Step 5:** Commit "FPS through PresentMon".

### Task 14: Game detection (Desk)

**Files:**
- Create: `desk/src/Deck.Core/Games/SteamLibrary.cs`, `EpicManifests.cs`, `GameDetector.cs`, and `desk/src/Deck.Windows/ForegroundProbe.cs`
- Modify: `desk/src/Desk/Program.cs` (a 1 s timer feeding `GameDetector` and sending `Game`; on start, `PresentMonRunner.Watch(pid)`; on end, `Stop()`), and `TrayContext.cs` ("This is a game" and "Not a game" add the foreground exe to `Settings.AlwaysGames` / `NeverGames`)
- Test: `desk/tests/Deck.Core.Tests/GamesTests.cs`, with fixtures `libraryfolders.vdf` and `epic.item`

**Interfaces:**
- Consumes: `Game` (Task 1), `Settings` (Task 4), `Nvml.GpuLoad` (Task 12) and `PresentMonRunner` (Task 13).
- Produces:
  - `static IReadOnlyList<string> SteamLibrary.GameFolders(string libraryFoldersVdf)`: each library's `<path>\steamapps\common`.
  - `static string? EpicManifests.InstallLocation(string itemJson)`
  - `record GameRules(IReadOnlyList<string> GameFolders, IReadOnlySet<string> AlwaysGames, IReadOnlySet<string> NeverGames)`. The default `NeverGames` (lowercase exe names) are: chrome.exe, msedge.exe, firefox.exe, brave.exe, opera.exe, vlc.exe, mpc-hc64.exe, potplayermini64.exe, explorer.exe, applicationframehost.exe, obs64.exe, discord.exe, spotify.exe.
  - `record GameSample(DateTimeOffset At, int ForegroundPid, string ForegroundExePath, bool CoversMonitor, double? GpuLoad, IReadOnlySet<int> RunningPids)`, where `GpuLoad` is 0..100, the same as `Stats.Gpu` and `Nvml.GpuLoad()`
  - `record GameEvent(string State, string Name, int Pid)`
  - `sealed class GameDetector(GameRules rules) { GameEvent? Sample(GameSample s); }`
  - `sealed class ForegroundProbe { GameSample Sample(double? gpuLoad); }`: the monitor-covering test compares `GetWindowRect` with `GetMonitorInfo(MonitorFromWindow)`.rcMonitor.

  The rules for `GameDetector`, followed exactly:
  1. NeverGames always wins.
  2. A candidate is an exe under a GameFolder (case-insensitive prefix), an exe in AlwaysGames, or `CoversMonitor && GpuLoad >= 60`.
  3. "started" fires once the same candidate pid has been in the foreground for samples spanning at least 3 s.
  4. "ended" fires when that pid is no longer in RunningPids. Losing the foreground doesn't end it.
  5. One game at a time.
  6. Name is the exe's file name without extension.

- [ ] **Step 1: Write the failing tests.**
  - `steam library folders are read from the vdf`: two libraries, including one on `D:\`.
  - `epic install location is read`
  - `a game in a steam folder starts after three seconds, not before`
  - `a browser filling the screen is never a game` (Chrome, CoversMonitor true, GPU 95)
  - `an unknown full-screen app with a busy GPU counts`
  - `the same app with an idle GPU does not`
  - `alt-tabbing out does not end the game`
  - `the game ends when its process exits`
  - `always-games wins without full screen, never-games wins over a steam folder`
  - `only one game at a time`
- [ ] **Step 2:** Run `dotnet test desk`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - The vdf parser only needs the `"path"` values; read them with a regex like `"path"\s+"([^"]+)"` and unescape `\\`.
  - Steam lives at `HKCU\Software\Valve\Steam\SteamPath`. Epic manifests are at `%ProgramData%\Epic\EpicGamesLauncher\Data\Manifests\*.item`.
  - Rebuild `GameRules` at start and when Settings change.
- [ ] **Step 4: Check it by hand.**
  1. Run `dotnet test desk`. Expected: PASS.
  2. Open a Steam game: within about 3 s a `game started` line goes out. Quit it, and `game ended` goes out. A full-screen YouTube video sends nothing.
- [ ] **Step 5:** Commit "Game detection".

### Task 15: Stats page and the automatic switch (phone)

**Files:**
- Create: `app/lib/pages/stats_page.dart`, `app/lib/game_switch.dart`
- Modify: `app/lib/pages/deck_view.dart` (send `StatsSub(true)` while the stats page is visible or a game is on, and `false` otherwise)
- Test: `app/test/game_switch_test.dart`, `app/test/stats_page_test.dart`

**Interfaces:**
- Consumes: `Session.stats`, `Session.game` and `Session.send` (Task 5), `Layout.statsIndex` (Task 9), and `DeckViewState.jumpTo` (Task 7).
- Produces:
  - `class GameSwitch`, with these members:
    - `int? started({required int current, required int statsIndex})`: remembers `current` and returns `statsIndex`. It returns null if `statsIndex` is -1 or you're already there.
    - `void userMoved(int page)`
    - `int? ended({required int current})`: returns the remembered page if you haven't moved since the switch, and null otherwise.
  - `class StatsPage extends StatelessWidget { StatsPage({required Session session}); }`

- [ ] **Step 1: Write the failing tests.**
  - `switches to stats and back`: start on 0, `started` gives 2, then `ended` gives 0.
  - `does not jump back if you moved meanwhile`
  - `no stats page means no switch`
  - `already on stats does nothing`
  - `missing figures show a dash, not 0`: with `fps`, `cpuTemp` and `gpuTemp` null, three dashes are shown.
  - `temperatures colour amber at 80 and red at 90`: amber is `C.watch` and red is `C.error`.
- [ ] **Step 2:** Run `flutter test`. Expected: FAIL.
- [ ] **Step 3: Implement the stats page.**
  - Big dot-font figures for FPS, CPU and GPU, with temperatures beside them.
  - A 60-second line for FPS and one for CPU/GPU, reusing Montrack's chart style.
  - Network ↓/↑ in Mb/s, and RAM as used of total.
  - The game's name on top while one is on.
  - Lay it out to fit one landscape screen on the phone with no scrolling, and in two columns on the tablet.
- [ ] **Step 4: Check it by hand.**
  1. Run `flutter test`. Expected: PASS.
  2. Open a game on the laptop: the phone switches to stats by itself. Quit the game: it returns to the page it was on.
- [ ] **Step 5:** Commit "Stats page and automatic switch".

### Task 16: Bluetooth

**Files:**
- Create: `desk/src/Desk/BluetoothServer.cs`, `app/lib/link/bt_link.dart`, `app/android/app/src/main/kotlin/in/architjain/pocketdeck/BtLink.kt`
- Modify: `app/android/app/src/main/AndroidManifest.xml` (`BLUETOOTH_CONNECT`; `BLUETOOTH` with `maxSdkVersion 30`), `MainActivity.kt` (register the plugin), `app/lib/connect_screen.dart` (a choice of "USB cable" or a paired Bluetooth device, remembered in `Store`), and `app/lib/session.dart` (open the chosen link; USB is always tried first)
- Test: `app/test/bt_link_test.dart`

**Interfaces:**
- Consumes: `Hub` and `IConnection` (Task 3), `Link` and `Session(open:)` (Task 5), and `LineCodec` (Task 2).
- Produces:
  - `sealed class BluetoothServer(Hub hub) { Task StartAsync(); void Stop(); }`, which uses `RfcommServiceProvider.CreateAsync(RfcommServiceId.FromUuid(<UUID>))`, a `StreamSocketListener.BindServiceNameAsync(..., SocketProtectionLevel.BluetoothEncryptionAllowNullAuthentication)` and `StartAdvertising(listener, true)`. Set the SDP service name attribute to "PocketDeck".
  - Kotlin: a `MethodChannel('deck/bt')` with `bonded() -> List<{name, address}>`, `connect(address)`, `write(bytes)` and `close()`, plus an `EventChannel('deck/bt/in')` carrying byte chunks, then done on disconnect. It uses `createRfcommSocketToServiceRecord(UUID)`, connects off the main thread, and cancels discovery first.
  - `class BtLink implements Link { static Future<BtLink> connect(String address, {BtChannel channel}); static Future<List<(String name, String address)>> bonded(); }`, where `BtChannel` wraps the platform channels so tests can pass a fake.

- [ ] **Step 1: Write the failing tests.** Use a fake `BtChannel`.
  - `bytes from the channel become lines`
  - `send writes the line plus a newline as UTF-8`
  - `channel done closes lines`
- [ ] **Step 2:** Run `flutter test`. Expected: FAIL.
- [ ] **Step 3: Implement both ends.** Ask for `BLUETOOTH_CONNECT` at run time, from the connect screen, only when you choose Bluetooth.
- [ ] **Step 4: Check it by hand.**
  1. Run `flutter test`. Expected: PASS.
  2. Pair the phone with the laptop in Android settings, choose it in the app with the cable unplugged, and confirm pairing, windows, launching and stats all work.
  3. Unplug the cable mid-use while Bluetooth is set up: the phone reconnects over Bluetooth by itself.
- [ ] **Step 5:** Commit "Bluetooth link".

### Task 17: Install, polish and the end-to-end check

**Files:**
- Modify: `desk/install.ps1`, `README.md` (new: building both parts, installing, pairing, PresentMon, and how to uninstall with `schtasks /Delete /TN PocketDeck /F`), and `app/lib/main.dart` (immersive full screen; landscape and portrait both supported)
- Test: `app/test/grid_test.dart` stays green.

**Interfaces:**
- Consumes: everything above.
- Produces: an installed Desk that starts at log-on, and a release APK of the phone app.

- [ ] **Step 1:** Run `dotnet test desk` and `cd app && flutter analyze && flutter test`. Expected: all PASS, no issues.
- [ ] **Step 2:** Run `install.ps1` (elevated), sign out and back in, and confirm Desk is in the tray with no prompt.
- [ ] **Step 3:** Run `flutter build apk --release` and install it on the phone and the tablet.
- [ ] **Step 4: Go through the end-to-end check on the phone, then the tablet, and write the results in `README.md`.**
  1. Pair the device.
  2. Pin and launch 3 apps, and confirm they aren't elevated.
  3. Switch and minimise windows, including over a full-screen game.
  4. Try a custom page with media, volume and a shortcut.
  5. Start a game: the deck switches to stats, and returns when the game closes.
  6. Pull the cable: the deck reconnects.
  7. Use Bluetooth only.
  8. Use the phone and tablet at the same time.
- [ ] **Step 5:** Commit "Install script, README and end-to-end check".
