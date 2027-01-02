#!/bin/bash
# Takes the screenshots of the app's screens on the newest iPhone and iPad Pro simulators, like the `screens` swamp
# workflow, in light mode with a clean status bar.
# To add a screen, add a line to `screens` when a launch argument opens it, or to `test_screens` when it takes taps.
# Usage: tools/ci/take-screenshots.sh <derived data of build-for-testing> <output folder>
set -euo pipefail

products=$1/Build/Products
app=$products/Debug-iphonesimulator/MeasureUp.app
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

# name of a `screenshot(app, "...")` in AppUITests, then the test that takes it
test_screens=(
  "onboarding-instrument:testOnboarding"
  "onboarding-heard:testOnboarding"
  "game-report:testPlayAChordSprintRound"
  "song-weak-bar:testPractiseTheWeakestBarOfARun"
  "song-warning:testWarnsAboutAWideLeftHand"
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

  only=()
  while read -r test; do only+=("-only-testing:MeasureUpUITests/AppUITests/$test"); done \
    < <(printf '%s\n' "${test_screens[@]#*:}" | sort -u)
  results=$(mktemp -d)
  # The checks judge the tests. Here a failed test only loses its own screens, and the table says so.
  xcodebuild test-without-building -xctestrun "$(ls "$products"/*.xctestrun)" -destination "id=$udid" \
    -parallel-testing-enabled NO -resultBundlePath "$results/tests.xcresult" "${only[@]}" -quiet \
    || echo "::warning::A UI test for the $label screenshots failed"
  xcrun xcresulttool export attachments --path "$results/tests.xcresult" --output-path "$results/attachments" || true
  for entry in "${test_screens[@]}"; do
    name=${entry%%:*}
    # The manifest calls an attachment "<name>_<number>_<uuid>.png".
    file=$(jq -r --arg name "$name" '
      [.[].attachments[] | select(.suggestedHumanReadableName | test("^" + $name + "_[0-9]+_")) | .exportedFileName] | last // empty' \
      "$results/attachments/manifest.json" || true)
    if [ -n "$file" ]; then
      cp "$results/attachments/$file" "$out/$label-$name.png"
    else
      echo "::warning::No $label screenshot of $name"
    fi
  done
  xcrun simctl shutdown "$udid"
done
ls -l "$out"
