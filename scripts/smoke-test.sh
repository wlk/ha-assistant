#!/bin/bash
# Starts the finished app in a throwaway setup and checks what the other tests cannot: that the bundle
# launches, sets itself up, runs only once, and stays small. The only server it can reach is a closed port
# on this Mac, and the sandbox keeps the network there.
set -euo pipefail
cd "$(dirname "$0")/.."

readonly WAIT_SECONDS=10
# Its own identity keeps it apart from an installed copy and from other smoke tests that may be running.
readonly IDENTIFIER="io.github.wlk.ha-assistant.smoke-$$"
work="$(mktemp -d)"
app="$work/HA assistant.app"
config="$work/config/config.json"
pids=()
trap 'pkill -f "$work/" || true; rm -rf "$work"' EXIT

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

# Starts a copy of the app, by default the first one with its config file. Leaves the process ID in "$!".
launch() {
    HA_ASSISTANT_MOCK_SERVER="http://127.0.0.1:9" sandbox-exec -f scripts/loopback-only.sb \
        "${1:-$app}/Contents/MacOS/HAAssistant" --config "${2:-$config}" 2>> "$work/app.log" &
    pids+=("$!")
}

# Asks the app to quit, as its menu does. "kill" would end it without a chance to refuse.
quit() {
    osascript -l JavaScript - "$1" <<'JS' > /dev/null || fail "cannot ask the app to quit"
function run([pid]) {
    ObjC.import("AppKit")
    return $.NSRunningApplication.runningApplicationWithProcessIdentifier(Number(pid)).terminate
}
JS
    eventually is_gone "$1" || fail "the app does not quit"
    has_no_crash "$1"
}

# A crash also ends the app. Only for copies that are gone.
has_no_crash() { wait "$1" || fail "the app crashed instead of quitting"; }

is_gone() { ! kill -0 "$1"; }

# Prints which of the copies started so far are still running.
running() {
    local pid
    for pid in "${pids[@]}"; do ! kill -0 "$pid" 2>/dev/null || echo "$pid"; done
}

is_only_one() { [[ "$(running | wc -l)" -eq 1 ]]; }

# Succeeds if a process has this many windows on the screen.
has_windows() {
    [[ "$(osascript -l JavaScript - "$1" <<'JS'
function run([pid]) {
    ObjC.import("CoreGraphics")
    const windows = $.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, 0)
    return ObjC.deepUnwrap(ObjC.castRefToObject(windows))
        .filter(window => window.kCGWindowOwnerPID == pid && window.kCGWindowLayer == 0).length
}
JS
    )" -eq "$2" ]]
}

ditto "dist/HA assistant.app" "$app"
plutil -replace CFBundleIdentifier -string "$IDENTIFIER" "$app/Contents/Info.plist"
codesign --force --options runtime --sign - "$app"
codesign --verify --strict "$app" || fail "the signature is not valid"

launch
pid=$!
eventually test -s "$config" || fail "the first launch did not create a config file"
[[ "$(stat -f %Lp "$config")" == 600 ]] || fail "others can read the config file"
echo "ok: creates a private config file on first launch"

ditto "$app" "$work/Other place.app"
launch "$work/Other place.app" "$work/other.json"
other=$!
eventually is_only_one || fail "a second copy keeps running"
[[ "$(running)" == "$pid" ]] || fail "the first copy is gone"
has_no_crash "$other"
[[ ! -e "$work/other.json" ]] || fail "the second copy created a config file before it quit"
echo "ok: another copy quits by itself, wherever it is and whatever config file it uses"

disown "$pid" # Otherwise the shell reports its end like an error.
kill -9 "$pid"
eventually is_gone "$pid" || fail "the app cannot be killed"
launch
pid=$!
sleep 2
kill -0 "$pid" || fail "the app does not start again after a crash"
has_windows "$pid" 0 || fail "the app opens a window although it is set up"
echo "ok: starts quietly the next time, with $(footprint "$pid" | sed -n 's/.*Footprint: \([^(]*[KMG]B\).*/\1/p' | head -1) of memory"

quit "$pid"
echo "ok: quits when asked"

pids=()
for _ in 1 2 3 4 5; do launch; done
eventually is_only_one || fail "$(running | wc -l) of five copies started together keep running"
pid="$(running)"
eventually has_windows "$pid" 1 || fail "opening the app again does not bring up the settings"
sleep 1
is_only_one || fail "the last copy quit by itself"
for other in "${pids[@]}"; do [[ "$other" == "$pid" ]] || has_no_crash "$other"; done
echo "ok: one of five copies started together stays, and brings up the settings for the others"

quit "$pid"
echo "ok: quits when asked, also while the settings are open"
