# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

HA assistant is a macOS menu bar app (Swift 6.2, AppKit, no dependencies) that runs Home Assistant actions with
global keyboard shortcuts. [docs/DESIGN.md](docs/DESIGN.md) records why things are the way they are. Read its
"Decisions" section before changing behavior, and update it when a decision changes.

## Git

Branch names follow the commit types: `feat/…`, `fix/…`. Pull requests go to `main`.

## Commands

```sh
make test         # all tests, sandboxed
make coverage     # tests plus line coverage, fails below 80 %
make lint         # swift-format, strict
make format       # fixes most of what lint reports
make dev          # debug build against a mock server that prints every action it receives
make smoke        # builds the release bundle and checks that it launches, runs once, and quits
make mutation     # Muter on HAAssistantCore, fails below a score of 95; slow
make crap         # runs the tests, then lists functions with a CRAP score of 10 or more
make dry          # fails if two pieces of code are at least 80 % alike

scripts/test.sh --filter ServerAddressTests            # one suite
scripts/test.sh --filter ServerAddressTests/rejects    # one test
scripts/mutation-test.sh --files-to-mutate <file>      # mutation testing for one file
```

`--filter` matches type and function names, not the display names in `@Suite("…")` and `@Test("…")`.

CI runs lint, dry, coverage, smoke and mutation on every pull request.

The skill `/ub-mode` in `.claude/skills/ub-mode` asks for `make crap` and `make dry`. `make crap` only
reports. After `make coverage`, `scripts/quality.sh crap` gives the same list without running the tests again.

## Never reach a real home

- Run tests with `scripts/test.sh` or `make`, never with plain `swift test`. The script adds the network sandbox
  (`scripts/loopback-only.sb`), and it notices when AppKit ends the test process early, which SwiftPM reports as a
  success. For the same reason, never start crapper yourself. It runs plain `swift test` unless told otherwise.
- Run the app with `make dev`. Debug builds refuse every address except the loopback mock server named in
  `HA_ASSISTANT_MOCK_SERVER`, and port 8123 even there. Do not weaken `GuardedTransport` or the sandbox profile to
  get something to work.
- Addresses in tests must be loopback or reserved names and ranges, such as `ha.test`, `ha.invalid` or `192.0.2.1`.

## Architecture

- `HAAssistantCore` holds everything that decides something: config, key parsing, validation, shortcut engine,
  client. It must not import AppKit. Put logic here, because only this target is mutation tested.
- `HAAssistantUI` holds the menu bar item, the settings window, notifications, sounds, and the code that touches Carbon
  and `SMAppService`. The target and its tests are `MainActor` by default. Core is not, and annotates explicitly.
- `HAAssistant` is only the entry point. `MockHomeAssistant` is the stand-in server and never part of the app.

`AppModel` (Core) is the hub. A change to the configuration always takes this path:

1. The settings window calls `AppModel.update` with a function from the old `AppConfig` to the new one.
2. `update` loads the file again and applies the function to what is in it now, so edits made in another program
   survive. It then saves through `ConfigStore`.
3. `apply` hands the shortcuts to `ShortcutEngine`, which registers the hot keys, and notifies the observers. Menu,
   icon and settings redraw from the model.

Edits to the file itself arrive through `ConfigWatcher` and `AppModel.reload`, and end in the same `apply`.

A key press goes from `CarbonHotKeys` through `ShortcutEngine` to `AppModel`, which builds a `ServiceCall` and sends
it with `HomeAssistantClient`.

Everything outside the process sits behind a protocol: `HotKeyRegistering`, `LoginItemControlling`,
`HTTPTransport`, `NotificationCenterConnecting`, `SoundPlaying`. The fakes are in `Tests/TestSupport`, the one for
notifications next to its tests, and the one for sounds in `Tests/HAAssistantUITests/Support.swift`. `ModelFixture` in
the same file wires the others to an `AppModel` on a temporary config file.

## Rules that are easy to break

- An action is sent once and never retried. After a timeout it may have run, and repeating a `toggle` undoes it.
- A config file with a mistake is never overwritten. The app keeps running with the last good version.
- Unknown keys in the config file are errors (`strictContainer`). A new setting needs a case in the `CodingKeys` of
  its type and a row in the README table.
- Values are immutable. Make changed copies with `CopyUpdating.setting(_:to:)`.
- No dependencies, and no SwiftUI: its macros need Xcode, and the app has to build with the command line tools.
- `ReadmeTests` decodes the first `json` block in `README.md`, so that example has to stay valid.
- Never post events in UI tests. That ends the test process early. Hand events to the object under test, as the
  helpers in `Support.swift` do.
- Mutation testing copies only `Package.swift`, `README.md`, `Sources` and `Tests`. Core and integration tests that
  read other files fail there.
