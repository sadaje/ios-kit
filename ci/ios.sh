#!/usr/bin/env bash
# Build and test an iOS app on a cloud Mac. Runs on GitHub Actions and Codemagic.
#
#   bash ci/ios.sh simulator    build, run UI tests on the iOS Simulator, record video,
#                               take screenshots, zip the simulator app (for Appetize)
#   bash ci/ios.sh device-zip   build the app + tests for real iPhones and package them
#                               the way Firebase Test Lab wants (out/ios-tests.zip)
#   bash ci/ios.sh live         build the app, boot a simulator, install and open the app,
#                               and write build/live.env for ci/live.sh (Live iPhone run)
#
# Everything it produces goes into ./out
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
OUT="$ROOT/out"
mkdir -p "$OUT"

# Defaults, then the user's settings.
XCODEGEN_SPEC="project.yml"
PROJECT=""
WORKSPACE=""
SCHEME=""
RUN_TESTS="1"
SIM_DEVICE=""
LAUNCH_WAIT="6"
# shellcheck disable=SC1091
[ -f ci/config.env ] && source ci/config.env

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1

log() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

summary() {
  # Writes to the GitHub run page if we're on GitHub Actions; otherwise just prints.
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$*" >> "$GITHUB_STEP_SUMMARY"; fi
  echo "$*"
}

prepare() {
  log "Toolchain"
  sw_vers || true
  xcodebuild -version

  if [ -n "$XCODEGEN_SPEC" ] && [ -f "$XCODEGEN_SPEC" ]; then
    log "Generating the Xcode project from $XCODEGEN_SPEC"
    command -v xcodegen >/dev/null || brew install xcodegen
    xcodegen generate --spec "$XCODEGEN_SPEC"
  fi

  if [ -f Podfile ]; then
    log "Installing CocoaPods"
    command -v pod >/dev/null || brew install cocoapods
    pod install
  fi

  if [ -n "$WORKSPACE" ]; then
    CONTAINER=(-workspace "$WORKSPACE")
  elif [ -n "$PROJECT" ]; then
    CONTAINER=(-project "$PROJECT")
  else
    die "Set PROJECT or WORKSPACE in ci/config.env"
  fi
  [ -n "$SCHEME" ] || die "Set SCHEME in ci/config.env"
  [ -e "${CONTAINER[1]}" ] || die "${CONTAINER[1]} not found. Check PROJECT/WORKSPACE in ci/config.env"

  log "Schemes available"
  xcodebuild "${CONTAINER[@]}" -list || true
}

pick_simulator() {
  # Prints the UDID of the requested simulator, or the newest available iPhone.
  xcrun simctl list -j devices available | SIM_DEVICE="$SIM_DEVICE" python3 -c '
import json, os, re, sys
wanted = os.environ.get("SIM_DEVICE", "").strip()
devices = json.load(sys.stdin)["devices"]
best = None
for runtime, devs in devices.items():
    if ".iOS-" not in runtime:
        continue
    m = re.search(r"iOS-(\d+)-(\d+)", runtime)
    version = (int(m.group(1)), int(m.group(2))) if m else (0, 0)
    for d in devs:
        if not d.get("isAvailable", True):
            continue
        name = d["name"]
        if wanted and name != wanted:
            continue
        if not wanted and not name.startswith("iPhone"):
            continue
        key = (version, name)
        if best is None or key > best[0]:
            best = (key, d["udid"], name, runtime)
if best is None:
    sys.exit("no matching simulator")
print(best[1])
print("Using simulator: %s (%s)" % (best[2], best[3].split(".")[-1]), file=sys.stderr)
'
}

stop_recording() {
  # Ctrl-C makes simctl finish writing the video. If it hasn't stopped after
  # 20 seconds, end it so the job never hangs.
  log "Stopping the recording"
  kill -INT "$REC_PID" 2>/dev/null || true
  for _ in $(seq 1 40); do
    kill -0 "$REC_PID" 2>/dev/null || break
    sleep 0.5
  done
  if kill -0 "$REC_PID" 2>/dev/null; then
    echo "Recording didn't stop by itself; ending it (the video may be cut short)."
    kill -TERM "$REC_PID" 2>/dev/null || true
    sleep 2
    kill -KILL "$REC_PID" 2>/dev/null || true
  fi
  wait "$REC_PID" 2>/dev/null || true
}

find_app() {
  # The app bundle in a products folder, skipping the UI test runner.
  find "$1" -maxdepth 1 -name '*.app' ! -name '*-Runner.app' | head -n 1
}

simulator() {
  prepare

  log "Picking a simulator"
  UDID="$(pick_simulator)" || die "No iPhone simulator found. Set SIM_DEVICE to a name from: xcrun simctl list devices available"
  DD="$ROOT/build/sim"
  mkdir -p "$OUT/screenshots"

  local action=build-for-testing
  [ "$RUN_TESTS" = "1" ] || action=build

  log "Building for the simulator ($action)"
  set +e
  xcodebuild "${CONTAINER[@]}" -scheme "$SCHEME" -configuration Debug \
    -destination "id=$UDID" -derivedDataPath "$DD" \
    CODE_SIGNING_ALLOWED=NO "$action" 2>&1 | tee "$OUT/build.log" | grep -E 'error:|BUILD (SUCCEEDED|FAILED)|\*\* '
  local rc=${PIPESTATUS[0]}
  set -e
  [ "$rc" -eq 0 ] || die "Build failed. Read build.log in the ios-results download."

  log "Booting the simulator"
  xcrun simctl boot "$UDID" 2>/dev/null || true
  xcrun simctl bootstatus "$UDID" -b

  log "Recording the screen"
  xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/simulator-run.mp4" &
  REC_PID=$!
  sleep 3

  TEST_RC=0
  if [ "$RUN_TESTS" = "1" ]; then
    log "Running the tests on the simulator"
    rm -rf "$OUT/TestResults.xcresult"
    set +e
    xcodebuild "${CONTAINER[@]}" -scheme "$SCHEME" -configuration Debug \
      -destination "id=$UDID" -derivedDataPath "$DD" \
      -resultBundlePath "$OUT/TestResults.xcresult" \
      test-without-building 2>&1 | tee "$OUT/test.log"
    TEST_RC=${PIPESTATUS[0]}
    set -e
  fi

  log "Launching the app for a screenshot"
  APP="$(find_app "$DD/Build/Products/Debug-iphonesimulator")"
  [ -n "$APP" ] || die "Built app not found in $DD/Build/Products/Debug-iphonesimulator"
  BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
  xcrun simctl install "$UDID" "$APP"
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE_ID"
  sleep "$LAUNCH_WAIT"
  xcrun simctl io "$UDID" screenshot "$OUT/screenshots/app-launch.png"

  stop_recording

  if [ -d "$OUT/TestResults.xcresult" ]; then
    log "Saving the screenshots the UI test took"
    mkdir -p "$OUT/screenshots/ui-test"
    xcrun xcresulttool export attachments --path "$OUT/TestResults.xcresult" \
      --output-path "$OUT/screenshots/ui-test" \
      || echo "(Could not export test screenshots; they are still inside TestResults.xcresult)"
  fi

  log "Zipping the simulator app (this is what Appetize runs)"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/app-simulator.zip"

  summary "## iOS simulator run"
  summary "- Simulator: $(xcrun simctl list devices | grep "$UDID" | sed 's/^ *//')"
  summary "- Xcode: $(xcodebuild -version | head -n 1)"
  if [ "$RUN_TESTS" = "1" ]; then
    if [ "$TEST_RC" -eq 0 ]; then summary "- Tests: **passed**"; else summary "- Tests: **failed** (see test.log)"; fi
  else
    summary "- Tests: skipped (RUN_TESTS=0)"
  fi
  summary "- Download **ios-results** below for the video, screenshots and logs."

  return "$TEST_RC"
}

device_zip() {
  prepare
  DD="$ROOT/build/device"

  log "Building app + tests for real iPhones (unsigned)"
  set +e
  xcodebuild "${CONTAINER[@]}" -scheme "$SCHEME" -configuration Debug \
    -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$DD" \
    CODE_SIGNING_ALLOWED=NO build-for-testing 2>&1 | tee "$OUT/device-build.log" | grep -E 'error:|BUILD (SUCCEEDED|FAILED)|\*\* '
  local rc=${PIPESTATUS[0]}
  set -e
  [ "$rc" -eq 0 ] || die "Device build failed. Read device-build.log in the download."

  PRODUCTS="$DD/Build/Products"
  log "Ad-hoc signing (Test Lab re-signs with its own certificate)"
  for app in "$PRODUCTS"/Debug-iphoneos/*.app; do
    codesign --force --deep --sign - --timestamp=none "$app"
    codesign --verify --deep --verbose "$app"
  done

  XCTESTRUN="$(find "$PRODUCTS" -maxdepth 1 -name '*.xctestrun' | head -n 1)"
  [ -n "$XCTESTRUN" ] || die "No .xctestrun file. Does the scheme have a test target?"

  log "Packaging for Firebase Test Lab"
  rm -f "$OUT/ios-tests.zip"
  (cd "$PRODUCTS" && zip -qr "$OUT/ios-tests.zip" Debug-iphoneos "$(basename "$XCTESTRUN")")
  ls -lh "$OUT/ios-tests.zip"
}

live() {
  prepare

  log "Picking a simulator"
  UDID="$(pick_simulator)" || die "No iPhone simulator found. Set SIM_DEVICE to a name from: xcrun simctl list devices available"
  DD="$ROOT/build/sim"

  log "Building the app for the simulator"
  set +e
  xcodebuild "${CONTAINER[@]}" -scheme "$SCHEME" -configuration Debug \
    -destination "id=$UDID" -derivedDataPath "$DD" \
    CODE_SIGNING_ALLOWED=NO build 2>&1 | tee "$OUT/build.log" | grep -E 'error:|BUILD (SUCCEEDED|FAILED)|\*\* '
  local rc=${PIPESTATUS[0]}
  set -e
  [ "$rc" -eq 0 ] || die "Build failed. The errors are printed above."

  log "Booting the simulator"
  xcrun simctl boot "$UDID" 2>/dev/null || true
  xcrun simctl bootstatus "$UDID" -b

  APP="$(find_app "$DD/Build/Products/Debug-iphonesimulator")"
  [ -n "$APP" ] || die "Built app not found in $DD/Build/Products/Debug-iphonesimulator"
  BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"

  log "Installing and opening the app"
  xcrun simctl install "$UDID" "$APP"
  xcrun simctl launch "$UDID" "$BUNDLE_ID"

  mkdir -p "$ROOT/build"
  printf 'UDID=%s\nBUNDLE_ID=%s\n' "$UDID" "$BUNDLE_ID" > "$ROOT/build/live.env"
  echo "Simulator ready: $(xcrun simctl list devices | grep "$UDID" | sed 's/^ *//')"
}

case "${1:-}" in
  simulator) simulator ;;
  device-zip) device_zip ;;
  live) live ;;
  *) echo "Usage: bash ci/ios.sh simulator|device-zip|live" >&2; exit 2 ;;
esac
