#!/usr/bin/env bash
# Builds Demo.xcodeproj, runs both screens on a fresh iOS Simulator device, checks
# the app is still running after each launch, copies each run's evidence JSON out of
# the app's Documents folder, takes screenshots, and deletes the device. Used locally and in CI.
#
# Output goes to build/evidence/<configuration> and build/screenshots by default, so a
# run never touches the committed evidence that the tests check. To regenerate the
# committed set: OUT=Demo/Evidence/<configuration> SHOTS=Demo/Screenshots RUNS=5.
#
# Usage: Scripts/simulator-run.sh [Debug|Release]   (default Debug; screenshots are taken in Debug only)
# RUNS=5 (default) launches each screen that many times, so run-to-run spread is visible.
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${1:-Debug}"
RUNS="${RUNS:-5}"
BUNDLE_ID="com.rajatlakhina.AnimationEvidenceDemo"
SHOTS="${SHOTS:-build/screenshots}"
EVIDENCE="${OUT:-build/evidence/$CONFIG}"
DEVICE_NAME="AnimationEvidence-$CONFIG-$(date +%s)"

# Newest available iOS runtime (by version, preferring a general runtime over a
# device-specific one), and the newest "iPhone N Pro" that runtime supports.
read -r RUNTIME DEVICE_TYPE < <(xcrun simctl list runtimes available -j | python3 -c '
import json, re, sys
runtimes = [r for r in json.load(sys.stdin)["runtimes"] if r["platform"] == "iOS"]
def version(r): return tuple(int(x) for x in r["version"].split("."))
general = [r for r in runtimes if re.search(r"\.iOS-\d+(-\d+)*$", r["identifier"])]
pool = sorted(general or runtimes, key=version)
if not pool: sys.exit("No available iOS Simulator runtime")
runtime = pool[-1]
best = None
for d in runtime.get("supportedDeviceTypes", []):
    m = re.fullmatch(r"iPhone (\d+) Pro", d["name"])
    if m and (best is None or int(m.group(1)) > best[0]):
        best = (int(m.group(1)), d["identifier"])
if best is None:
    phones = [d for d in runtime.get("supportedDeviceTypes", []) if d["name"].startswith("iPhone")]
    if not phones: sys.exit("Runtime supports no iPhone device type")
    best = (0, phones[-1]["identifier"])
print(runtime["identifier"], best[1])') || { echo "Could not pick a Simulator runtime and device type" >&2; exit 1; }
UDID=$(xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE" "$RUNTIME")
echo "Created $DEVICE_NAME ($UDID) type=$DEVICE_TYPE runtime=$RUNTIME"
trap 'xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true; xcrun simctl delete "$UDID" >/dev/null 2>&1 || true; echo "Deleted $UDID"' EXIT

rm -rf build/DerivedData   # keep other configurations' evidence and screenshots under build/
xcodebuild -project Demo.xcodeproj -scheme Demo -configuration "$CONFIG" \
  -destination "id=$UDID" -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build > build-xcodebuild.log 2>&1 || { grep -E "error:" build-xcodebuild.log; exit 1; }
grep "\*\* BUILD" build-xcodebuild.log
APP="build/DerivedData/Build/Products/$CONFIG-iphonesimulator/Demo.app"

xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 || true
xcrun simctl install "$UDID" "$APP"
mkdir -p "$SHOTS" "$EVIDENCE"

run_screen() {
  local screen="$1" run="$2"
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  local docs out
  docs="$(xcrun simctl get_app_container "$UDID" "$BUNDLE_ID" data)/Documents"
  rm -f "$docs/evidence-$screen.json" "$docs/evidence-$screen-verdicts.txt"   # never copy a previous run's file
  xcrun simctl launch "$UDID" "$BUNDLE_ID" -screen "$screen"
  sleep 8   # the probe takes about 3 s after launch
  local services
  services=$(xcrun simctl spawn "$UDID" launchctl list)   # captured first: grep -q on a pipe can SIGPIPE launchctl
  if ! grep -q "$BUNDLE_ID" <<<"$services"; then
    echo "App is not running after launching screen '$screen'" >&2
    exit 1
  fi
  echo "Running after launch: screen=$screen config=$CONFIG run=$run"
  out="$EVIDENCE/evidence-$screen-run$run"
  cp "$docs/evidence-$screen.json" "$out.json"
  cp "$docs/evidence-$screen-verdicts.txt" "$out-verdicts.txt"
  echo "$(tr '\n' ' ' < "$out-verdicts.txt")"
  python3 -c 'import json,sys; t=json.load(open(sys.argv[1]))["tally"]; print("calls=%d onMain=%d insideWindow=%d insideWindowOnMain=%d afterWindow=%d dropped=%d threads=%s" % (t["total"], t["onMain"], t["insideWindow"], t["insideWindowOnMain"], t["afterWindow"], t["dropped"], t["threadNames"]))' "$out.json"
  if [ "$CONFIG" = "Debug" ] && [ "$run" = "$RUNS" ]; then
    xcrun simctl io "$UDID" screenshot "$SHOTS/$screen.png"
  fi
}

rm -f "$EVIDENCE"/evidence-*
for screen in probe prompt; do
  for run in $(seq 1 "$RUNS"); do
    run_screen "$screen" "$run"
  done
done
echo "Evidence: $EVIDENCE"
