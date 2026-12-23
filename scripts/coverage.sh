#!/bin/bash
# Runs all tests and prints line coverage of the app's own code. Fails below the minimum.
set -euo pipefail
cd "$(dirname "$0")/.."

readonly MINIMUM=80
scripts/test.sh --enable-code-coverage
python3 scripts/coverage-summary.py "$(swift test --show-codecov-path)" "$MINIMUM"
