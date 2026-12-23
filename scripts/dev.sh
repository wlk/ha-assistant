#!/bin/bash
# Runs a debug build against the mock server, which prints every action it receives.
# Nothing can happen in a real home: debug builds reach the mock server only, and the sandbox keeps the
# network on this Mac.
set -euo pipefail
cd "$(dirname "$0")/.."

readonly WAIT_SECONDS=10
work="$(mktemp -d)"
config="$work/config.json"
mock=""
trap '[[ -z "$mock" ]] || kill "$mock" 2>/dev/null || true; rm -rf "$work"' EXIT

swift build --product mock-home-assistant
scripts/bundle.sh debug .build/dev

# The mock picks a free port and prints it. A fixed one could belong to another program.
touch "$work/mock.log"
"$(swift build --show-bin-path)/mock-home-assistant" > >(tee "$work/mock.log") &
mock=$!
origin=""
deadline=$((SECONDS + WAIT_SECONDS))
until [[ -n "$origin" ]]; do
    kill -0 "$mock" 2>/dev/null && ((SECONDS < deadline)) || { echo "The mock server did not start." >&2; exit 1; }
    sleep 0.1
    origin="$(sed -n 's/^Mock Home Assistant at \([^,]*\),.*/\1/p' "$work/mock.log")"
done

cat > "$config" <<JSON
{
  "server": { "url": "$origin", "token": "mock-token" },
  "shortcuts": [
    { "name": "Desk lamp", "keys": "ctrl+opt+cmd+l", "action": "light.toggle", "entity_id": "light.desk" },
    { "name": "Garage (unavailable)", "keys": "ctrl+opt+cmd+g", "action": "light.toggle", "entity_id": "light.garage" }
  ]
}
JSON
echo "Config, deleted when the app quits: $config"
HA_ASSISTANT_MOCK_SERVER="$origin" sandbox-exec -f scripts/loopback-only.sb \
    ".build/dev/HA assistant.app/Contents/MacOS/HAAssistant" --config "$config"
