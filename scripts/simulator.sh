#!/bin/sh
# Writes the xcodebuild destination of an available iPhone simulator:
# "platform=iOS Simulator,id=<UDID>".
#
#   scripts/simulator.sh [<name>]   (default: iPhone 17)
#
# The script selects the device with the name on the newest iOS runtime. If no device
# has the name, it selects the first iPhone of the newest iOS runtime. The images of
# the GitHub runners do not have the same devices at each time, thus a fixed name with
# OS=latest can fail. The variable DEVELOPER_DIR selects the Xcode.
set -eu
name=${1:-iPhone 17}
udid=$(xcrun simctl list devices available --json | jq -r --arg name "$name" '
  [.devices | to_entries[]
    | select(.key | test("SimRuntime\\.iOS-"))
    | (.key | capture("iOS-(?<major>[0-9]+)-(?<minor>[0-9]+)") | (.major | tonumber) * 100 + (.minor | tonumber)) as $version
    | .value[] | select(.isAvailable) | select(.name | startswith("iPhone"))
    | {name, udid, $version}]
  | sort_by(-.version) as $devices
  | (([$devices[] | select(.name == $name)] | first) // ($devices | first) | .udid) // empty')
if [ -z "$udid" ]; then
  echo "simulator: no available iPhone simulator." >&2
  exit 1
fi
echo "platform=iOS Simulator,id=$udid"
