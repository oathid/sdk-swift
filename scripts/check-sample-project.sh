#!/bin/sh
# CI: the Xcode project of the sample app has each Swift file of its folders. XcodeGen
# makes the project from Examples/SampleApp/project.yml. A file that a person adds
# without "xcodegen generate" is not in the project, and its tests do not run.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
project="$root/Examples/SampleApp/SampleApp.xcodeproj/project.pbxproj"
status=0
for file in $(cd "$root/Examples/SampleApp" && git ls-files 'SampleApp/*.swift' 'SampleAppTests/*.swift' 'SampleAppUITests/*.swift'); do
  name=${file##*/}
  if ! grep -q "path = $name;" "$project"; then
    echo "check-sample-project: $file is not in SampleApp.xcodeproj. Run \"xcodegen generate\" in Examples/SampleApp." >&2
    status=1
  fi
done
[ "$status" -ne 0 ] || echo "check-sample-project: the project has each Swift file of the sample app."
exit "$status"
