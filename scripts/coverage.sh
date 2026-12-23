#!/bin/bash
# Runs all tests and prints line coverage of the app's own code. Fails below the minimum.
set -euo pipefail
cd "$(dirname "$0")/.."

readonly MINIMUM=80
scripts/test.sh --enable-code-coverage

# Before Swift 6.4.4, `swift test` writes the report of each test bundle over the one before, so only the last is left.
# GitHub's Macs have such a version. The data behind it is complete, so make a report for all bundles from that.
data="$(dirname "$(swift test --show-codecov-path)")"
bundles=("$data"/../*.xctest/Contents/MacOS/*)
xcrun llvm-cov export -summary-only -instr-profile "$data/default.profdata" "${bundles[@]/#/-object=}" \
    > "$data/all.json"
python3 scripts/coverage-summary.py "$data/all.json" "$MINIMUM"
