# PocketDesk sync server

One file (`server.mjs`), no dependencies; it needs Node 24 or later (SQLite and crypto are built in). It is the optional server behind **Edit pages, Account and leaderboard** in the app:

- one settings document per account, newest edit wins, so a layout follows you between phones;
- each account's best Cat Hop score and a leaderboard (top 20, plus your own place).

Accounts are made by email, password and a leaderboard name, from the app. The app never needs it: without an account nothing is sent anywhere.

## Run it on the homelab Pi

| What | Where |
|---|---|
| Code, Dockerfile, compose | `~/apps/pocketdesk/` (this folder) |
| Database | `/DATA/AppData/pocketdesk/pocketdesk.db` |
| Container | `pocketdesk`, port 8081, restarts on its own |
| Public address | `https://desk.<your domain>`: the homelab proxy (nginx, `homelab-dashboard/pi/proxy`) serves it on the normal https port through the Cloudflare tunnel |

```sh
cd ~/apps/pocketdesk
sudo ./install.sh                  # first time, or after changing server.mjs: builds, runs test.mjs, starts it
sudo docker compose logs -f
curl localhost:8081/api/health     # {"ok":true}
```

Then make nginx answer for `desk.` (the proxy's `nginx.conf` has the block; Cloudflare's `*` hostname already points at it):

```sh
cd ~/homelab-dashboard/pi/proxy     # or wherever the repo is on the Pi
sudo bash install.sh <your domain>  # prints HTTP 200 for desk.<your domain>
curl https://desk.<your domain>/api/health
```

In the app, type `https://desk.<your domain>` as the server address. The address lives only in the app, never in this repo.

## Who can make an account

Anyone who can reach the server can, unless you set an invite code (it stays on the Pi, never in git):

```sh
echo 'INVITE_CODE=your-code-here' > ~/apps/pocketdesk/.env
sudo docker compose up -d
```

People then type the code in the app's *Invite code* box when creating an account. Wrong codes and wrong passwords share one lock-out (10 tries, 15 minutes), and nginx limits `login`, `signup` and `delete` to a few a minute.

## Back up and delete

```sh
sudo docker exec pocketdesk node -e "new (require('node:sqlite').DatabaseSync)('/data/pocketdesk.db').exec(\"VACUUM INTO '/data/backup.db'\")"
```

A user deletes their own account in the app (it needs their password). Settings, score, password hash and email are removed and the file is rewritten.

## Protocol

```
POST /api/signup {email, password, name, invite}   -> {token, name}
POST /api/login  {email, password}                 -> {token, name}
POST /api/sync   {updated, data}                   -> {updated, data}    newer copy wins
POST /api/score  {score}                           -> {best, rank}
GET  /api/leaderboard                              -> {top: [{name, score, me}], me: {rank, score}}
POST /api/delete {password}
GET  /api/health
```

Everything but signup, login and health needs `Authorization: Bearer <token>`.

## Test

`node test.mjs` (also run by `install.sh` inside the image). The app's `test/sync_test.dart` starts this server and drives the real client against it.
