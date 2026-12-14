#!/bin/sh
# pre-push: the build and the unit tests on the host (swift build, swift
# test). CI runs them again, and also runs the unit tests on the iOS simulator
# (scripts/test-ios.sh).
set -eu
swift build --build-tests
swift test --skip-build
