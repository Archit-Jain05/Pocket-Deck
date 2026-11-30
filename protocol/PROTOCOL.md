# PocketDeck protocol v1

Newline-delimited UTF-8 JSON, both directions. One message per line. Every message has `t`, its type. Field names are camelCase.

- A line longer than 1 048 576 bytes is a protocol error and closes the connection.
- Until a connection has sent a valid `hello` (with a known token) or `pair`, only `hello` and `pair` are read; everything else is ignored.
- Links: TCP `127.0.0.1:47321` (over USB via `adb reverse`), or Bluetooth RFCOMM service `6f1a8f2e-3b7c-4d5a-9e21-5c7b0d4e8a13`.

Units: bytes for memory, bytes per second for network, 0..1 for volume levels, 0..100 for CPU and GPU %, °C for temperatures. A figure the laptop can't read is `null`.

## Phone → laptop

| `t` | Fields | Meaning |
|---|---|---|
| `hello` | `v` int, `device` string, `token` string? | Start of every connection. No token before pairing. |
| `pair` | `code` string (6 digits), `device` string | Pair with the code the laptop's tray shows. |
| `launch` | `id` string | Start an app from the laptop's `apps` list. |
| `window` | `hwnd` int, `op` `toggle` \| `front` \| `minimise` \| `close` | Act on a window from the last `windows` list. `close` asks it to close, like its title bar ×. |
| `keys` | `combo` string | Press a combo, e.g. `ctrl+shift+m`. Modifiers `ctrl shift alt win`, then one key: `a`–`z`, `0`–`9`, `f1`–`f24`, `enter esc tab space backspace delete insert home end pgup pgdn up down left right printscreen`. |
| `media` | `op` `playpause` \| `next` \| `prev` \| `stop` | Media keys. |
| `volume` | `op` `up` \| `down` \| `mute` \| `set`, `level` 0..1? | Master volume. `level` only with `set`. |
| `icon_get` | `key` string | Ask for an icon by key. |
| `apps_get` | — | Ask for the app list. |
| `stats_sub` | `on` bool | Start or stop `stats` messages. |
| `widget_sub` | `widget` `ai` \| `batteries` \| `todo`, `on` bool | A widget page is showing, or no longer is. The laptop reads that data only while it is. |
| `todo_tick` | `id` string, `done` bool | Tick off, or reopen, a task from the last `todo` list. Repeating tasks can't be ticked off. |

## Laptop → phone

| `t` | Fields | Meaning |
|---|---|---|
| `welcome` | `v` int, `laptop` string, `token` string | Connection accepted. Keep the token. |
| `denied` | `reason` `pair` \| `token` \| `version` | Connection not accepted. `pair`: needs pairing. |
| `windows` | `items` WinItem[] | The taskbar windows. Sent on pairing and whenever it changes. |
| `apps` | `items` AppItem[] | Reply to `apps_get`. |
| `icon` | `key` string, `png` base64 | 256×256 PNG. Reply to `icon_get`. |
| `volume_state` | `level` 0..1, `muted` bool | Sent on pairing and whenever it changes. |
| `game` | `state` `started` \| `ended`, `name` string, `pid` int | A game started or ended. |
| `stats` | `cpu` %, `gpu` %?, `cpuTemp` °C?, `gpuTemp` °C?, `ramUsed` bytes, `ramTotal` bytes, `down` B/s, `up` B/s, `fps`? | Every second while subscribed. |
| `error` | `message` string | Something the phone asked for failed. Shown to the user. |
| `ai_limits` | `available` bool, `accounts` AiAccount[] | While `ai` is on, when it changes (read once a minute). `available` is false if `cswap` can't be read. |
| `batteries` | `pulse` bool, `items` BatteryItem[] | While `batteries` is on, when it changes. The laptop comes first. `pulse` false: no device batteries (Pulse isn't running). |
| `todo` | `pulse` bool, `lists` TodoList[], `tasks` TodoTask[], `pending` int, `synced` int? | While `todo` is on, when it changes. `pending`: changes waiting for To Do on the laptop to close. `synced`: Unix seconds of the data. |

**WinItem:** `hwnd` int, `title` string, `exe` string (file name), `icon` string (icon key), `active` bool, `minimised` bool.

**AppItem:** `id` string, `name` string, `icon` string (icon key).

**AiAccount:** `name` string (the part of the email before `@`, never more), `active` bool, `fiveHour` and `week` Window? — `pct` 0..100, `resetsAt` Unix seconds?.

**BatteryItem:** `name` string, `level` 0..100?, `kind` string (`laptop`, `phone`, `earbuds`, `headphones`, `mouse`, `keyboard`, `gamepad`, `speaker`, `other`), `charging` bool.

**TodoList:** `id` string, `name` string, `isDefault` bool.

**TodoTask:** `id` string? (null: can't be ticked yet), `list` string, `title` string, `due` `yyyy-MM-dd`?, `important` bool, `repeating` bool, `done` bool.

## Fixtures

`fixtures/` holds one example line per message, named after its type, plus variants (`windows-unicode.json`, `stats-nulls.json`). Both sides parse and re-encode every fixture and must get the same JSON back.
