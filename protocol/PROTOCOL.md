# PocketDeck protocol v1

Newline-delimited UTF-8 JSON, both directions. One message per line. Every message has `t`, its type. Field names are camelCase.

- A line longer than 1 048 576 bytes is a protocol error and closes the connection.
- Until a connection has sent a valid `hello` (with a known token) or `pair`, only `hello` and `pair` are read; everything else is ignored.
- Links: TCP `127.0.0.1:47321` (over USB via `adb reverse`), or Bluetooth RFCOMM service `6f1a8f2e-3b7c-4d5a-9e21-5c7b0d4e8a13`. Mac Desk also listens on Wi-Fi: TLS on port 47322 with its own self-signed certificate, which the phone learns from `welcome`'s `wifi` over the cable and is the only one it accepts there. And over Bluetooth LE: it advertises a service of its own (`welcome`'s `bluetooth` `id`) whose characteristic `6f1a8f2e-3b7c-4d5a-9e21-5c7b0d4e8a14` gives, read encrypted (so the first read pairs the two in Bluetooth), the PSM of an encrypted L2CAP channel that carries the same lines. `pair` is refused over Wi-Fi and Bluetooth: pairing takes the cable.

Units: bytes for memory, bytes per second for network, 0..1 for volume levels, 0..100 for CPU and GPU %, °C for temperatures. A figure the laptop can't read is `null`.

## Phone → laptop

| `t` | Fields | Meaning |
|---|---|---|
| `hello` | `v` int, `device` string, `token` string? | Start of every connection. No token before pairing. |
| `pair` | `code` string (6 digits), `device` string | Pair with the code the laptop's tray shows. |
| `launch` | `id` string | Start an app from the laptop's `apps` list. Mac Desk: if the app is already in front with windows showing, it minimises them instead, and the next `launch` brings those windows back (as `window` `toggle` does for one window). |
| `window` | `hwnd` int, `op` `toggle` \| `front` \| `minimise` \| `close`, `tab` int? | Act on a window from the last `windows` list. `close` asks it to close, like its title bar ×. For a terminal's tab (`tab` as listed), `front` and `toggle` pick that tab and bring the window forward, and `close` closes only that tab. |
| `keys` | `combo` string | Press a combo, e.g. `ctrl+shift+m`. Modifiers `ctrl shift alt win`, then one key: `a`–`z`, `0`–`9`, `f1`–`f24`, `enter esc tab space backspace delete insert home end pgup pgdn up down left right printscreen`. |
| `media` | `op` `playpause` \| `next` \| `prev` \| `stop` | Media keys. |
| `volume` | `op` `up` \| `down` \| `mute` \| `set`, `level` 0..1? | Master volume. `level` only with `set`. |
| `icon_get` | `key` string | Ask for an icon by key. |
| `mouse` | `op` `move` \| `scroll` \| `zoom` \| `left` \| `right` \| `down` \| `up` \| `switch` \| `switch_end` \| `switch_cancel`, `dx` int, `dy` int | The trackpad. `move`: pixels. `scroll`: wheel units (120 a notch). `zoom`: `dy` wheel units with Ctrl held. `switch`: open the window switcher (Alt held) and move one window, back if `dx` < 0; `switch_end` picks it, `switch_cancel` closes it. Distances are clamped to 2000; a held button is released after 10 s of silence. |
| `claude_start` | `id` string, `resume` bool | Open Claude Code in a new terminal on the laptop: `resume` reopens the listed session (if it's `open`, its terminal tab comes to the front instead), otherwise a new one starts in its folder. |
| `claude_close` | `id` string | End a listed session that's `open`: Claude Code quits and its terminal tab closes, as if closed by hand; the conversation stays saved and listed. |
| `claude_switch` | `number` int | `cswap switch` to a listed account. |
| `repo_open` | `id` string | Open a listed repository's GitHub page in the laptop's browser. |
| `apps_get` | — | Ask for the app list. |
| `stats_sub` | `on` bool | Start or stop `stats` messages. |
| `commands_get` | — | Ask for the laptop's commands. |
| `workflow` | `steps` Step[] (1 to 16) | Run the steps in order. If any step isn't allowed, none run. One workflow runs at a time. |
| `system_sub` | `on` bool | Start or stop `system_state` messages (while the System controls page is showing). |
| `system_set` | `op` `wifi` \| `bluetooth` \| `mic_mute` \| `brightness` \| `power_mode`, `value` int | Change one setting. `wifi`, `bluetooth`: 0 off, 1 on. `mic_mute`: 1 muted. `brightness`: 0..100. `power_mode`: 0 best efficiency, 1 balanced, 2 best performance. Anything else is refused with `error`. |
| `media_seek` | `position` seconds | Move the current media session to that point, if its app allows it. |
| `media_like` | `liked` bool | Add the current track to its player's likes, or take it out. Only sent while `media_state` carries `liked` (Mac Desk so far). |
| `widget_sub` | `widget` `ai` \| `batteries` \| `todo`, `on` bool | A widget page is showing, or no longer is. The laptop reads that data only while it is. |
| `todo_tick` | `id` string, `done` bool | Tick off, or reopen, a task from the last `todo` list. Repeating tasks can't be ticked off. |

## Laptop → phone

| `t` | Fields | Meaning |
|---|---|---|
| `welcome` | `v` int, `laptop` string, `token` string, `wifi` {`host` string (its Name.local), `addresses` string[] (IPv4 now), `port` int, `cert` string (its TLS certificate, DER in base64)}?, `bluetooth` {`id` string (the Bluetooth LE service it advertises)}? | Connection accepted. Keep the token. `wifi`: where this laptop listens on the network; `bluetooth`: the service to find it by (both Mac Desk only; left out otherwise). Keep them to reach the laptop that way next time, and forget each when a welcome comes without it. |
| `denied` | `reason` `pair` \| `token` \| `version` | Connection not accepted. `pair`: needs pairing. |
| `windows` | `items` WinItem[] | The taskbar windows. Sent on pairing and whenever it changes. |
| `apps` | `items` AppItem[] | Reply to `apps_get`. |
| `icon` | `key` string, `png` base64 | 256×256 PNG. Reply to `icon_get`. Artwork (`art:` keys) is a JPEG, and is sent unasked just before the `media_state` that names a new one. |
| `volume_state` | `level` 0..1, `muted` bool | Sent on pairing and whenever it changes. |
| `game` | `state` `started` \| `ended`, `name` string, `pid` int | A game started or ended. |
| `stats` | `cpu` %, `gpu` %?, `cpuTemp` °C?, `gpuTemp` °C?, `ramUsed` bytes, `ramTotal` bytes, `down` B/s, `up` B/s, `fps`?, `fpsNote` string? (left out unless a game is on with no `fps`: why, as the Mac says it) | Every second while subscribed. |
| `system` | see below | The rest of the system, after each `stats` while a phone is subscribed. |
| `system_state` | `wifi` bool?, `network` string?, `bluetooth` bool?, `brightness` 0..100?, `micMuted` bool?, `powerMode` 0..2?, `batterySaver` bool? | While subscribed: at once, every 2 s and after each `system_set`. `null`: the laptop can't offer it (`network`: no Wi-Fi network joined). Volume and its mute stay on `volume` / `volume_state`. `batterySaver` can only be read. Airplane mode, night light and Do Not Disturb have no supported Windows API, so they aren't here. |
| `claude` | `sessions` {`id`, `name`, `open` bool? (running in a terminal now; left out when not, or when the laptop can't tell)}[] (at most 200) | While `claude` is subscribed (`widget_sub`), when it changes: most recently used first, then keeping their places. Only titles cross the link, no paths or chat text. |
| `github` | `available`, `login`, `total`, `followers`, `repoCount`, `from` (date), `weeks` string[] (7 levels `0`–`4`, Sunday first, `.` = no day), `repos` {`id`, `name`, `private`, `stars`, `language`?, `color`?, `pushedAt`?}[] (at most 100) | While `github` is subscribed; read with the GitHub CLI at most every 10 minutes. No tokens or addresses cross the link. |
| `error` | `message` string | Something the phone asked for failed. Shown to the user. |
| `commands` | `items` CommandItem[] | Reply to `commands_get`. |
| `media_state` | `state` `playing` / `paused` / `stopped`, `title`, `artist`, `app` strings, `position` s, `duration` s (0: unknown), `canSeek` bool, `art` string?, `liked` bool? | Windows' current media session. Sent on pairing and whenever it changes. `art` is a key for `icon_get`; the picture is at most 384 px a side, so the reply fits in a line. `liked` is left out where the player can't tell (Windows Desk never sends it); Mac Desk sends it for Music, YouTube, and Spotify once connected. |
| `ai_limits` | `available` bool, `accounts` AiAccount[] | While `ai` is on, when it changes (read once a minute). `available` is false if `cswap` can't be read. |
| `batteries` | `pulse` bool, `items` DeviceBattery[] | While `batteries` is on, when it changes. The laptop comes first. `pulse` false: no device batteries (Pulse isn't running). |
| `todo` | `pulse` bool, `lists` TodoList[], `tasks` TodoTask[], `pending` int, `synced` int? | While `todo` is on, when it changes. `pending`: changes waiting for To Do on the laptop to close. `synced`: Unix seconds of the data. |

**WinItem:** `hwnd` int, `title` string, `exe` string (file name), `icon` string (icon key), `active` bool, `minimised` bool, `tab` int? (a Windows Terminal with several tabs is one item per tab, each with its own `tab`, 0 for the first; `title` is the tab's, and `active` is true for the tab showing while the terminal is in front).

**AppItem:** `id` string, `name` string, `icon` string (icon key).

**`system`:** `cores` % [] (logical processors), `cpuClock` MHz?, `commitUsed` bytes?, `commitLimit` bytes?, `pageFile` %?, `gpuAsleep` bool (powered down, so not read: the GPU figures are `null`), `gpuClock` MHz?, `gpuMemClock` MHz?, `gpuMemUsed` bytes?, `gpuMemTotal` bytes?, `gpuPower` W?, `gpuPowerLimit` W?, `disks` DiskItem[], `nets` NetItem[] (adapters that are up and have carried traffic), `temps` TempItem[] (besides the CPU and GPU ones in `stats`), `fans` FanItem[], `battery` Battery?, `frameMsMax` ms? (the slowest frame of the last second).

**DiskItem:** `name` string, `used` bytes, `total` bytes, `read` B/s?, `write` B/s?. **NetItem:** `name` string, `down` B/s, `up` B/s. **TempItem:** `name` string, `c` °C. **FanItem:** `name` string, `rpm` int. **Battery:** `percent` %, `charging` bool, `plugged` bool, `watts` W? (positive charging, negative draining), `minutes` int? (to full while charging, else left).

**CommandItem:** `id` string, `name` string. A command's path and arguments are defined in Desk's `settings.json` and never cross the link.

**Step:** `kind` string, `value` string, `snap` string? (left out when unused). By `kind`: `app` (`value`: an id from `apps`; `snap`: `left` `right` `top` `bottom` `top-left` `top-right` `bottom-left` `bottom-right` `left-third` `center-third` `right-third` `left-two-thirds` `right-two-thirds` `centre` `maximise`, otherwise it opens like a `launch`), `keys` (`value`: a combo, as in `keys`), `media` (an op, as in `media`), `command` (an id from `commands`). The phone never sends a path or a command line.
**AiAccount:** `name` string (the part of the email before `@`, never more), `active` bool, `fiveHour` and `week` Window? — `pct` 0..100, `resetsAt` Unix seconds?.

**DeviceBattery:** `name` string, `level` 0..100?, `kind` string (`laptop`, `phone`, `earbuds`, `headphones`, `mouse`, `keyboard`, `gamepad`, `speaker`, `other`), `charging` bool.

**TodoList:** `id` string, `name` string, `isDefault` bool.

**TodoTask:** `id` string? (null: can't be ticked yet), `list` string, `title` string, `due` `yyyy-MM-dd`?, `important` bool, `repeating` bool, `done` bool.

## Fixtures

`fixtures/` holds one example line per message, named after its type, plus variants (`windows-unicode.json`, `stats-nulls.json`, `system-nulls.json`). Both sides parse and re-encode every fixture and must get the same JSON back.
