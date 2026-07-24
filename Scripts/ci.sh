#!/bin/zsh
# CI build: compiles both app targets against simulators and runs core tests.
# Usage: Scripts/ci.sh
set -euo pipefail

cd "$(dirname "$0")/.."

echo "==> RaptureBoardCore tests"
(cd RaptureBoardCore && swift test)

echo "==> iOS build"
xcodebuild build \
  -project RaptureBoard.xcodeproj \
  -scheme RaptureBoard \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  -quiet

echo "==> tvOS build"
xcodebuild build \
  -project RaptureBoard.xcodeproj \
  -scheme RaptureBoardTV \
  -destination 'generic/platform=tvOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  -quiet

echo "==> All green"
