#!/bin/bash
# Starts the finished app in a throwaway setup and checks what the other tests cannot: that the bundle
# launches, sets itself up, runs only once, and stays small. The only server it can reach is a closed port
# on this Mac, and the sandbox keeps the network there.
set -euo pipefail
cd "$(dirname "$0")/.."

readonly WAIT_SECONDS=10
work="$(mktemp -d)"
app="$work/HA assistant.app"
config="$work/config/config.json"
pid=""
trap '[[ -z "$pid" ]] || kill "$pid" 2>/dev/null || true; rm -rf "$work"' EXIT

fail() {
    echo "FAILED: $1" >&2
    cat "$work/app.log" >&2 || true
    exit 1
}

# Waits until a command succeeds.
eventually() {
    local deadline=$((SECONDS + WAIT_SECONDS))
    until "$@" 2>/dev/null; do
        ((SECONDS < deadline)) || return 1
        sleep 0.2
    done
}

# Leaves the process ID in "$!". Without "disown", the shell would report the end of the app like an error.
launch() {
    HA_ASSISTANT_MOCK_SERVER="http://127.0.0.1:9" sandbox-exec -f scripts/loopback-only.sb \
        "$app/Contents/MacOS/HAAssistant" --config "$config" 2>> "$work/app.log" &
    disown
}

is_gone() { ! kill -0 "$1"; }

# Its own identity keeps it apart from an installed copy that may be running.
ditto "dist/HA assistant.app" "$app"
plutil -replace CFBundleIdentifier -string "io.github.wlk.ha-assistant.smoke" "$app/Contents/Info.plist"
codesign --force --options runtime --sign - "$app"
codesign --verify --strict "$app" || fail "the signature is not valid"

launch
pid=$!
eventually test -s "$config" || fail "the first launch did not create a config file"
[[ "$(stat -f %Lp "$config")" == 600 ]] || fail "others can read the config file"
echo "ok: creates a private config file on first launch"

launch
second=$!
eventually is_gone "$second" || { kill "$second"; fail "a second copy keeps running"; }
kill -0 "$pid" || fail "the first copy is gone"
echo "ok: a second copy quits by itself"

sleep 2
kill -0 "$pid" || fail "the app quit by itself"
echo "ok: still running, with $(footprint "$pid" | sed -n 's/.*Footprint: \([^(]*[KMG]B\).*/\1/p' | head -1) of memory"

kill "$pid"
eventually is_gone "$pid" || fail "the app does not quit"
pid=""
echo "ok: quits when asked"
