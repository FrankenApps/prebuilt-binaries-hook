#!/usr/bin/env bash
# Runs the end-to-end test on an Android emulator or an iOS simulator: builds
# and serves the prebuilt binaries on this machine, boots an emulator or
# simulator if none is running (and shuts it down afterwards), and runs
# prebuilt_binaries_flutter_e2e/integration_test in an app that downloads them.
#
# Usage: test/e2e/run_mobile.sh android|ios [flutter test options...]
#
# Environment:
#   PREBUILT_E2E_DEVICE  Flutter device id to run on (default: the running
#                        emulator or simulator, else one booted by this script).
#   ANDROID_AVD          AVD to boot if no Android device is connected
#                        (default: the first one).
#   IOS_SIMULATOR        Name prefix of the simulator to boot if none is booted
#                        (default: iPhone).
set -euo pipefail

platform="${1:-}"
case "$platform" in
  android | ios) shift ;;
  *)
    sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'
    exit 64
    ;;
esac

e2e_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
app_dir="$e2e_dir/prebuilt_binaries_flutter_e2e"
config="$app_dir/prebuilt_binaries_hook.toml"
work_dir="$(mktemp -d)"
server_pid=""
started_device=""

cleanup() {
  if [[ -n "$server_pid" ]]; then
    kill "$server_pid" 2>/dev/null || true
  fi
  if [[ -n "$started_device" ]]; then
    echo "Shutting down $started_device"
    if [[ "$platform" == android ]]; then
      "$adb" -s "$started_device" emu kill >/dev/null 2>&1 || true
    else
      xcrun simctl shutdown "$started_device" || true
    fi
  fi
  rm -f "$config"
  rm -rf "$work_dir"
}
trap cleanup EXIT

# --- Server -------------------------------------------------------------------

echo "Building and serving the prebuilt binaries"
cd "$e2e_dir/prebuilt_binaries_e2e"
dart tool/serve_prebuilt.dart "$platform" >"$work_dir/url" &
server_pid=$!
for _ in $(seq 1200); do
  [[ -s "$work_dir/url" ]] && break
  kill -0 "$server_pid" 2>/dev/null || { echo "The server exited." >&2; exit 1; }
  sleep 0.1
done
url="$(tail -n 1 "$work_dir/url")"
if [[ "$url" != http://* ]]; then
  echo "The server did not report its URL: $url" >&2
  exit 1
fi

# The build hook runs on this machine, so the device needs no access to the
# server.
printf '[prebuilt-binaries.native_add]\nurl = "%s"\n' "$url" >"$config"

# --- Device -------------------------------------------------------------------

device="${PREBUILT_E2E_DEVICE:-}"
if [[ "$platform" == android ]]; then
  sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
  adb="$(command -v adb || echo "$sdk/platform-tools/adb")"
  emulator="$sdk/emulator/emulator"

  if [[ -z "$device" ]]; then
    device="$("$adb" devices | awk 'NR > 1 && $2 == "device" { print $1; exit }')"
  fi
  if [[ -z "$device" ]]; then
    avd="${ANDROID_AVD:-$("$emulator" -list-avds | head -n 1)}"
    if [[ -z "$avd" ]]; then
      echo "No Android device connected and no AVD found. Create one in Android Studio." >&2
      exit 1
    fi
    echo "Booting the Android emulator $avd"
    "$emulator" -avd "$avd" -no-window -no-audio -no-boot-anim -no-snapshot-save \
      >"$work_dir/emulator.log" 2>&1 &
    "$adb" wait-for-device
    device="$("$adb" devices | awk 'NR > 1 && $2 == "device" && /^emulator-/ { print $1; exit }')"
    started_device="$device"
    until [[ "$("$adb" -s "$device" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]]; do
      sleep 2
    done
  fi
else
  if [[ -z "$device" ]]; then
    device="$(xcrun simctl list devices booted | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}' | head -n 1 || true)"
  fi
  if [[ -z "$device" ]]; then
    # Runtimes are listed oldest first: take the newest matching simulator.
    device="$(xcrun simctl list devices available \
      | grep -E "^ +${IOS_SIMULATOR:-iPhone}" \
      | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}' | tail -n 1 || true)"
    if [[ -z "$device" ]]; then
      echo "No iOS simulator matching '${IOS_SIMULATOR:-iPhone}' found." >&2
      exit 1
    fi
    echo "Booting the iOS simulator $device"
    xcrun simctl boot "$device"
    started_device="$device"
    xcrun simctl bootstatus "$device" -b >/dev/null
  fi
fi

# --- Tests --------------------------------------------------------------------

echo "Running the tests on $device"
cd "$app_dir"
attempts=3
for attempt in $(seq "$attempts"); do
  status=0
  flutter test integration_test/e2e_test.dart -d "$device" \
    --file-reporter "json:$work_dir/report.json" "$@" || status=$?
  [[ "$status" == 0 ]] && exit 0
  # On slow machines, flutter can lose the connection to the app it has just
  # launched. No test has run then, so only this failure is worth a retry.
  if ! grep -q 'Failed to start Dart Development Service' "$work_dir/report.json" 2>/dev/null; then
    exit "$status"
  fi
  echo "Lost the connection to the app before the tests started (attempt $attempt of $attempts)."
done
exit "$status"
