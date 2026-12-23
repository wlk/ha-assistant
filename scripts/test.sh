#!/bin/bash
# Runs all tests, with a network that ends at this Mac.
# Usage: scripts/test.sh [options for swift test]
set -euo pipefail
cd "$(dirname "$0")/.."

log="$(mktemp)"
trap 'rm -f "$log"' EXIT
sandbox-exec -f scripts/loopback-only.sb swift test --disable-sandbox "$@" 2>&1 | tee "$log"

# Swift Package Manager takes a test process that ends early for a success. AppKit can cause that by stopping
# the run loop. Only the summary at the end proves that all tests ran.
started="$(grep -c "Test run started" "$log" || true)"
finished="$(grep -c "Test run with .* passed" "$log" || true)"
if [[ "$started" -eq 0 || "$started" -ne "$finished" ]]; then
    echo "FAILED: $started test runs started, but only $finished reported success at the end." >&2
    exit 1
fi
