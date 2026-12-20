#!/bin/bash
# Run all macuake unit tests (via xcodebuild).
# XCUITests run separately from Xcode IDE.
#
# Usage:
#   scripts/test-all.sh

set -uo pipefail
cd "$(dirname "$0")/.."

echo "=== Unit Tests ==="
xcodebuild -scheme Macuake -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath .build/xcode test 2>&1 \
    | grep -E "Test run with|✘ Test .* recorded an issue|\*\* TEST"
EXIT=${PIPESTATUS[0]}

echo ""
echo "=== XCUITests ==="
echo "  Run from Xcode: generate the project with XcodeGen (project.yml) → Cmd+U"
echo ""

exit $EXIT
