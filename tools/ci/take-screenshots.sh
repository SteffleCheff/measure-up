#!/bin/bash
# Takes the screenshots of the app's screens on the newest iPhone and iPad Pro simulators, like the `screens` swamp
# workflow, in light mode with a clean status bar.
# Usage: tools/ci/take-screenshots.sh <MeasureUp.app> <output folder>
set -euo pipefail

app=$1
out=$2
mkdir -p "$out"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")

# name, then the launch arguments after -uiTesting
screens=(
  "home:"
  "songs:-screen songs"
  "path:-screen path"
  "games:-screen games"
  "song-setup:-screen song-setup"
  "song-practice:-screen song-practice"
)

newest() {
  xcrun simctl list devices available --json | jq -r --arg prefix "$1" '
    [.devices | to_entries[] | select(.key | contains("iOS")) | .value[] | select(.name | startswith($prefix))] | last | .udid'
}

for device in "iphone:iPhone" "ipad:iPad Pro"; do
  label=${device%%:*}
  udid=$(newest "${device#*:}")
  test -n "$udid" && test "$udid" != null
  xcrun simctl list devices | grep "$udid"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl ui "$udid" appearance light
  xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiBars 3 --cellularBars 4 \
    --batteryState charged --batteryLevel 100
  xcrun simctl install "$udid" "$app"
  for entry in "${screens[@]}"; do
    name=${entry%%:*}
    read -r -a args <<< "${entry#*:}"
    xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true
    xcrun simctl launch "$udid" "$bundle" -uiTesting ${args[@]+"${args[@]}"}
    # A screenshot only has to show the screen once its opening animation is over; nothing is checked here.
    sleep 5
    xcrun simctl io "$udid" screenshot "$out/$label-$name.png"
  done
  xcrun simctl shutdown "$udid"
done
ls -l "$out"
