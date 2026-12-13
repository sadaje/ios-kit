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

echo "==> Waiting for the iPhone screen"
SHOT_OK=""
for _ in $(seq 1 24); do  # up to about 2 minutes
  if xcrun simctl io "$UDID" screenshot --type=jpeg "$LOGS/first-screen.jpg" >/dev/null 2>"$LOGS/first-screen.txt"; then
    SHOT_OK=1; break
  fi
  sleep 5
done
if [ -n "$SHOT_OK" ]; then
  echo "The iPhone screen can be read."
else
  echo "::warning::The iPhone screen could not be read after 2 minutes, so the picture may stay blank. Details:"
  tail -n 5 "$LOGS/first-screen.txt" || true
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

PROVIDER=""
start_cloudflare() {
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
  if [ -n "$URL" ]; then PROVIDER=cloudflare; return 0; fi
  kill "$TUNNEL_PID" 2>/dev/null || true
  if grep -q '429' "$LOGS/tunnel.txt"; then
    echo "Cloudflare is busy (too many requests)."
  else
    echo "Cloudflare did not give a link:"; tail -n 3 "$LOGS/tunnel.txt" || true
  fi
  return 1
}

# Second free link service, used when Cloudflare refuses. No account needed.
lhr_url() {
  grep -Eo 'https://[a-z0-9-]+\.lhr\.life' "$LOGS/tunnel.txt" | tail -n 1 || true
}
start_lhr() {
  : > "$LOGS/tunnel.txt"
  ssh -T -n -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
    -o UserKnownHostsFile="$LOGS/known_hosts" -o ServerAliveInterval=30 \
    -o ServerAliveCountMax=3 -o ExitOnForwardFailure=yes \
    -R 80:127.0.0.1:8080 nokey@localhost.run >"$LOGS/tunnel.txt" 2>&1 &
  TUNNEL_PID=$!
  URL=""
  for _ in $(seq 1 45); do
    URL="$(lhr_url)"
    [ -n "$URL" ] && break
    kill -0 "$TUNNEL_PID" 2>/dev/null || break
    sleep 1
  done
  if [ -n "$URL" ]; then PROVIDER=lhr; return 0; fi
  kill "$TUNNEL_PID" 2>/dev/null || true
  echo "The second link service did not give a link either."
  return 1
}

# Tries for about 10 minutes before giving up.
open_link() {
  local round wait
  for round in 1 2 3 4 5 6; do
    start_cloudflare && return 0
    if [ "$round" -ge 2 ]; then
      echo "Trying the second link service (localhost.run)."
      start_lhr && return 0
    fi
    [ "$round" -lt 6 ] || break
    wait=$(( round * 20 ))
    [ "$wait" -le 90 ] || wait=90
    echo "Trying again in $wait seconds (try $round of 6 failed)."
    sleep "$wait"
  done
  return 1
}

echo "==> Opening the web link"
if ! open_link; then
  echo "::error::Could not open a web link after about 10 minutes. The free link services are busy; run this again later."
  exit 1
fi

END=$(( $(date +%s) + minutes * 60 ))
summary "## Live iPhone is on"
summary ""
summary "Open: $URL"
summary ""
summary "Enter the password you saved as the LIVE_PASSWORD secret. The link may take up to a minute to start working."
summary "It stays on for $minutes minutes, until $(date -u -r "$END" '+%H:%M UTC' 2>/dev/null || date -u -d "@$END" '+%H:%M UTC')."
summary "To stop it sooner, press **Cancel workflow** on this run."
echo "::notice title=Live iPhone link::$URL"

# The Mac's own DNS can remember "no such name" from before the link existed,
# so also look the name up through public DNS (1.1.1.1, then 8.8.8.8).
link_answers() {
  local host ip dns
  curl -fsS --max-time 10 "$URL/healthz" >/dev/null 2>&1 && return 0
  host="${URL#https://}"
  for dns in 1.1.1.1 8.8.8.8; do
    ip="$(dig +short +time=3 +tries=1 @"$dns" "$host" A 2>/dev/null | grep -E '^[0-9]+(\.[0-9]+){3}$' | head -n 1 || true)"
    [ -n "$ip" ] || continue
    curl -fsS --max-time 10 --resolve "$host:443:$ip" "$URL/healthz" >/dev/null 2>&1 && return 0
  done
  return 1
}

echo "==> Checking that the link answers from the internet"
LINK_OK=""
for attempt in 1 2 3; do
  for _ in $(seq 1 24); do  # about 2 minutes per link
    if link_answers; then LINK_OK=1; break; fi
    sleep 5
  done
  [ -n "$LINK_OK" ] && break
  [ "$attempt" -lt 3 ] || break
  echo "The link did not answer within 2 minutes, so the run is opening a new one."
  kill "$TUNNEL_PID" 2>/dev/null || true
  wait "$TUNNEL_PID" 2>/dev/null || true
  open_link || break
  summary ""
  summary "The first link did not work. New link: $URL"
  echo "::notice title=New Live iPhone link::$URL"
done
if [ -n "$LINK_OK" ]; then
  echo "The link answers from the internet."
else
  echo "::warning::The link did not answer from the internet. Try it anyway; if it doesn't open, cancel and run again."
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
    if open_link; then
      summary ""
      summary "The link changed. New link: $URL"
      echo "::notice title=New Live iPhone link::$URL"
    else
      echo "::error::Could not open a new web link."
      exit 1
    fi
  elif [ "$PROVIDER" = lhr ]; then
    NEW_URL="$(lhr_url)"
    if [ -n "$NEW_URL" ] && [ "$NEW_URL" != "$URL" ]; then
      URL="$NEW_URL"
      summary ""
      summary "The link changed. New link: $URL"
      echo "::notice title=New Live iPhone link::$URL"
    fi
  fi
  if [ $(( $(date +%s) - LAST_NOTE )) -ge 600 ]; then
    echo "Still on. $(( (END - $(date +%s)) / 60 )) minutes left. Link: $URL"
    LAST_NOTE=$(date +%s)
  fi
  sleep 15
done

echo "Time is up. Turning the live iPhone off."
