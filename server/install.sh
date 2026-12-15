#!/usr/bin/env bash
# One-time (and safe to re-run) setup on the Pi:  sudo ./install.sh
# Creates the data folder, builds the image, runs the tests inside it, starts the container, and checks it answers.
set -euo pipefail
cd "$(dirname "$0")"
DATA=/DATA/AppData/pocketdesk

mkdir -p "$DATA"
chown 1000:1000 "$DATA"   # the container runs as the "node" user (uid 1000)
chmod 700 "$DATA"

docker compose build
docker run --rm -v "$PWD/test.mjs:/app/test.mjs:ro" pocketdesk-sync:local node test.mjs
docker compose up -d

for _ in $(seq 1 20); do
  curl -fsS http://127.0.0.1:8081/api/health >/dev/null 2>&1 && { echo "pocketdesk: up on :8081"; exit 0; }
  sleep 1
done
echo "pocketdesk: did not answer on :8081" >&2
docker compose logs --tail 30 >&2
exit 1
