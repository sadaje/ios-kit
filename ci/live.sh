#!/usr/bin/env bash
# Live iPhone: puts the booted simulator on a web link you can open on Windows
# or Android, protected by the LIVE_PASSWORD repository secret.
#
# Run after `bash ci/ios.sh live`. Needs: LIVE_PASSWORD (from the secret),
# MINUTES (how long to stay on). The password is never printed.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
MAX_MINUTES=330

summary() {
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$*" >> "$GITHUB_STEP_SUMMARY"; fi
  echo "$*"
}

if [ -z "${LIVE_PASSWORD:-}" ]; then
  echo "::error::The LIVE_PASSWORD secret is not set, so the session will not start. See GUIDE.md, part 9."
  exit 1
fi

[ -f "$ROOT/build/live.env" ] || { echo "::error::Run 'bash ci/ios.sh live' first."; exit 1; }
# shellcheck disable=SC1091
source "$ROOT/build/live.env"
export UDID

minutes="${MINUTES:-60}"
if ! [[ "$minutes" =~ ^[0-9]+$ ]] || [ "$minutes" -lt 1 ]; then
  echo "Minutes must be a whole number; using 60."
  minutes=60
fi
if [ "$minutes" -gt "$MAX_MINUTES" ]; then
  echo "GitHub stops a job after 6 hours, so the session is capped at $MAX_MINUTES minutes."
  minutes=$MAX_MINUTES
fi

LOGS="$ROOT/build/live-logs"
mkdir -p "$LOGS"
SERVER_PID=""
TUNNEL_PID=""
cleanup() {
  [ -n "$TUNNEL_PID" ] && kill "$TUNNEL_PID" 2>/dev/null || true
  [ -n "$SERVER_PID" ] && kill "$SERVER_PID" 2>/dev/null || true
}
trap cleanup EXIT

echo "==> Checking that taps can reach the simulator"
if axe describe-ui --udid "$UDID" >/dev/null 2>"$LOGS/axe-check.txt"; then
  echo "AXe can see the simulator."
else
  echo "::warning::AXe could not read the simulator screen, so taps may not work. Details:"
  head -n 20 "$LOGS/axe-check.txt" || true
fi

echo "==> Starting the live server"
# The password goes to the server through its environment only, then is
# removed from this script's environment.
python3 ci/live_server.py >"$LOGS/server.txt" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 30); do
  curl -fsS http://127.0.0.1:8080/healthz >/dev/null 2>&1 && break
  kill -0 "$SERVER_PID" 2>/dev/null || { cat "$LOGS/server.txt"; echo "::error::The live server stopped."; exit 1; }
  sleep 1
done
curl -fsS http://127.0.0.1:8080/healthz >/dev/null || { cat "$LOGS/server.txt"; echo "::error::The live server did not start."; exit 1; }

echo "==> Self-test: sign in, see the screen, tap the sample app's button"
python3 ci/live_selftest.py || echo "The self-test found a problem (see above). The session still starts."
unset LIVE_PASSWORD
sed -n '1,20p' "$LOGS/server.txt"

start_tunnel() {
  : > "$LOGS/tunnel.txt"
  cloudflared tunnel --no-autoupdate --url http://127.0.0.1:8080 >"$LOGS/tunnel.txt" 2>&1 &
  TUNNEL_PID=$!
  URL=""
  for _ in $(seq 1 60); do
    URL="$(grep -Eo 'https://[a-z0-9-]+\.trycloudflare\.com' "$LOGS/tunnel.txt" | head -n 1 || true)"
    [ -n "$URL" ] && break
    kill -0 "$TUNNEL_PID" 2>/dev/null || break
    sleep 1
  done
}

echo "==> Opening the web link"
start_tunnel
if [ -z "$URL" ]; then
  echo "First try failed; trying once more."
  kill "$TUNNEL_PID" 2>/dev/null || true
  start_tunnel
fi
[ -n "$URL" ] || { tail -n 30 "$LOGS/tunnel.txt"; echo "::error::Could not open a web link."; exit 1; }

END=$(( $(date +%s) + minutes * 60 ))
summary "## Live iPhone is on"
summary ""
summary "Open: $URL"
summary ""
summary "Enter the password you saved as the LIVE_PASSWORD secret. The link may take up to a minute to start working."
summary "It stays on for $minutes minutes, until $(date -u -r "$END" '+%H:%M UTC' 2>/dev/null || date -u -d "@$END" '+%H:%M UTC')."
summary "To stop it sooner, press **Cancel workflow** on this run."
echo "::notice title=Live iPhone link::$URL"

echo "==> Checking that the link answers from the internet"
LINK_OK=""
for _ in $(seq 1 18); do
  if curl -fsS --max-time 10 "$URL/healthz" >/dev/null 2>&1; then LINK_OK=1; break; fi
  sleep 5
done
if [ -n "$LINK_OK" ]; then
  echo "The link answers from the internet."
else
  echo "::warning::The link did not answer within 90 seconds. It may still start working; if not, cancel and run again."
fi

LAST_NOTE=$(date +%s)
while [ "$(date +%s)" -lt "$END" ]; do
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    tail -n 30 "$LOGS/server.txt"
    echo "::error::The live server stopped."
    exit 1
  fi
  if ! kill -0 "$TUNNEL_PID" 2>/dev/null; then
    echo "The web link dropped; opening a new one."
    start_tunnel
    if [ -n "$URL" ]; then
      summary ""
      summary "The link changed. New link: $URL"
      echo "::notice title=New Live iPhone link::$URL"
    else
      echo "::error::Could not open a new web link."
      exit 1
    fi
  fi
  if [ $(( $(date +%s) - LAST_NOTE )) -ge 600 ]; then
    echo "Still on. $(( (END - $(date +%s)) / 60 )) minutes left. Link: $URL"
    LAST_NOTE=$(date +%s)
  fi
  sleep 15
done

echo "Time is up. Turning the live iPhone off."
