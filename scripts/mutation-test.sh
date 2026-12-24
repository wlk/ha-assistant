#!/bin/bash
# Mutation testing: changes the code in many small ways and checks that a test fails each time.
# Usage: scripts/mutation-test.sh [Muter options, for example --files-to-mutate <file>]
#
# Works on a temporary copy, without network beyond this Mac. See scripts/loopback-only.sb.
set -euo pipefail
cd "$(dirname "$0")/.."

readonly MINIMUM_SCORE=95
readonly MUTER_VERSION=17
readonly MUTER_COMMIT=9e46bd62c69ab0c89651dc59d3bca4687ad88a77
root="$PWD"
source="$root/.tools/muter-$MUTER_VERSION"
report="$root/.build/mutation-report.json"

if [[ ! -d "$source" ]]; then
    git clone --quiet --depth 1 --branch "$MUTER_VERSION" https://github.com/muter-mutation-testing/muter.git "$source"
fi
if [[ "$(git -C "$source" rev-parse HEAD)" != "$MUTER_COMMIT" ]]; then
    echo "Muter $MUTER_VERSION is not at the expected commit. Not running it." >&2
    exit 1
fi
# Not a release build: optimizing takes minutes, and Muter spends its time waiting for tests.
swift build --package-path "$source" --product muter --force-resolved-versions
muter="$(swift build --package-path "$source" --show-bin-path)/muter"

work="$(mktemp -d)"
# Muter gives up on a test run that hangs. It cannot end the processes behind it, because it looks for them with
# "ps", which does not run in the sandbox.
trap 'pkill -f "$work/" || true; rm -rf "$work"' EXIT
mkdir -p "$work/project" "$root/.build"
cp -R Package.swift README.md Sources Tests muter.conf.yml "$work/project/"
cd "$work/project"
sandbox-exec -f "$root/scripts/loopback-only.sb" "$muter" run \
    --skip-coverage --skip-update-check --format json --output "$report" "$@"
python3 "$root/scripts/mutation-summary.py" "$report" "$MINIMUM_SCORE"
