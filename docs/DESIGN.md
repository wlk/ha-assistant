# Design

What the app is for, how it is built, and why it is built that way.

## Goals

- Sit in the menu bar, listen for global shortcuts, and run Home Assistant actions.
- Any number of shortcuts, added in a settings window or in the config file.
- All configuration in one JSON file, including the server address and the access token.
- Native, small, and quiet: no dependencies, no background work while idle.
- Work on its own. No other Home Assistant software on the Mac is needed or used.
- Never trigger anything in a real home during development or testing.

Not goals: showing states or dashboards, reacting to events from Home Assistant, more than one server, signing in
with a user name and password.

## Structure

```mermaid
flowchart LR
    file[(config.json)] <--> store[ConfigStore]
    file -. changes .-> watcher[ConfigWatcher] --> model
    store <--> model[AppModel]
    model --> engine[ShortcutEngine] --> carbon[CarbonHotKeys]
    carbon -- key press --> model
    model --> client[HomeAssistantClient] --> guard[GuardedTransport] --> server[(Home Assistant)]
    model <--> ui[Menu and settings window]
```

| Target | Contents |
| --- | --- |
| `HAAssistantCore` | Everything that decides something: configuration, key parsing, validation, shortcut engine, client. No AppKit. |
| `HAAssistantUI` | Menu bar item, settings window, notifications, sounds, and the code that touches Carbon and `SMAppService`. |
| `HAAssistant` | The executable. One line. |
| `MockHomeAssistant` | A stand-in server on the loopback interface, for tests and `make dev`. Not part of the app. |

`AppModel` holds the state. Values are immutable: a change produces a new `AppConfig`, which is saved and then
applied. Menu, icon, and settings observe the model and redraw from it.

### From key press to action

1. macOS delivers the hot key to `CarbonHotKeys`, which looks up the shortcut by its number.
2. `ServiceCall` turns the shortcut into a request body. Action names are checked here, because they become part
   of a URL.
3. `HomeAssistantClient` sends `POST /api/services/<domain>/<action>` with the access token, once.
4. If Home Assistant reports that nothing changed, the client looks up the named entities, to tell "was already
   on" from "does not exist".
5. The result becomes the icon in the menu bar and a line in the menu. Depending on the settings for failures and for
   successes, it also makes a sound and shows a notification.

## Decisions

**REST API with a long-lived access token.** It is documented, needs one request per key press, and leaves no
connection open. The WebSocket API would need a permanent connection for no benefit here. A webhook would need an
automation in Home Assistant for every shortcut.

**Carbon hot keys.** `RegisterEventHotKey` is old, but still the only way to reserve a key combination without the
Accessibility or Input Monitoring permission. An event tap would see everything the user types.

**AppKit instead of SwiftUI.** It starts faster, needs less memory, and builds with Apple's command line tools alone.
The SwiftUI macros only come with Xcode.

**Made for macOS 27.** Only that version is tested. The app does not refuse to start on older ones, down to macOS 14,
but nothing is done to make it work there.

**No dependencies.** The [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) package was
considered. It stores shortcuts in the user defaults instead of the config file, and does not report when macOS
refuses a combination. The parts needed here are small.

**The access token is in the config file.** The Keychain would protect it better, but all configuration is meant to
be in one JSON file. The file is created with mode 0600 and replaced in one step. If somebody else could read a
file written by hand, the app takes that permission away when it loads the file.

**Actions are never repeated.** Home Assistant finishes an action even if the app stops waiting. After a timeout
nobody knows whether it ran, and repeating a `toggle` would undo it. The icon shows this case separately from a
connection that never opened, where it is certain that nothing ran.

**Success is checked.** Home Assistant answers with status 200 even when an entity is missing or unavailable, and
only writes a line in its log. See step 4 above.

**Failures are notifications, successes are not, unless the user wants it otherwise.** In a full-screen app the icon
is out of sight, and a sound alone does not say what went wrong. So by default a failure makes the alert sound and
shows a notification, and a success does neither. Both can be changed, separately for failures and successes. The
settings of macOS are not enough for that: they treat all notifications of an app alike, and do not know the sounds,
which the app plays itself. An action without an answer counts as failed.

**Permission is asked for when it is needed.** That is before the first notification, so nobody is asked who never
gets one. Without permission, sounds and the icon still work. A new notification replaces the one before of the same
kind. A success never replaces a failure, because nobody may have seen it yet. A notification can show up on a locked
screen, so it leaves out addresses, which may contain a password. The menu shows them.

**A sound that is missing is not a mistake in the file.** Which sounds there are depends on the Mac, and the file may be
shared between several. The app plays the alert sound instead, and the settings window says so.

**A new connection for each request.** Hours can pass between two key presses. A connection kept open that long is
often dead after sleep, and the first press would fail.

**One copy at a time.** Two would both react to every key press, and a `toggle` would undo itself. The first copy
claims a name with macOS, which gives it to one process only and frees it when that process ends, even after a
crash. Every other copy asks the first one to show its settings and quits, before it reads the config file or
registers a hot key. Looking for the app in the list of running ones is not enough: copies that start at the same
moment see each other, and all of them quit. `LSMultipleInstancesProhibited` in `Info.plist` would also lock out
other users who are logged in on the same Mac.

**Redirects are refused.** Following one could hand the token to another host.

**An address needs `http://` or `https://`.** Adding `http://` silently could send the token unencrypted.

**Unknown settings are errors.** Otherwise `"enable": false` would silently leave a shortcut active. A file with a
mistake is never overwritten, and the app keeps running with the last good version.

**Edits look for their shortcut.** The file can change while the settings window is open. Every edit there is
applied to what is in the file at that moment, and to the shortcut that was on show, wherever it is by then. If that
shortcut was changed or removed in the file, the file wins and the window says so.

**Edits that cannot be saved are kept.** If the file cannot be written, for example because the disk is full, what was
typed stays in the window and is saved together with the next change that can be. Closing the window tries again, and
asks before anything is lost. Only an edit made to the file itself in the meantime wins over it.

**A shortcut needs ⌃ or ⌘,** except on function keys. ⌥ alone types letters on many layouts, for example ł.

**Plain http is allowed.** Most home installations use it, at addresses only the user knows. This is why
`Info.plist` contains `NSAllowsArbitraryLoads`. The settings window points out that the connection is not encrypted.

## Safety during development

Three independent layers keep a real home out of reach:

1. **In the code.** Debug builds send every request through `GuardedTransport`. It lets requests through to one
   address only: a mock server on this Mac, named in `HA_ASSISTANT_MOCK_SERVER`. Port 8123 is refused even there,
   because a real Home Assistant or a tunnel to one may be listening. Release builds are restricted in the same way
   when the variable is set.
2. **In the tests.** Addresses in tests are loopback addresses or names and ranges reserved for documentation, which
   lead nowhere.
3. **In the operating system.** `scripts/loopback-only.sb` cuts the network off at this Mac, closes port 8123 there
   too, and blocks name lookups. Tests, the smoke test, and `make dev` run inside. So does mutation testing, which
   breaks the code on purpose, possibly including the first layer.

Debug builds have their own config folder and bundle identifier, so they do not touch the installed app and can run
next to it.

## Testing

| Level | What it covers |
| --- | --- |
| Unit | Parsing, validation, engine, client with a stubbed transport, menu, settings panes, key events. |
| Integration | Real files, file events, and HTTP against the mock server. Real hot key registration with macOS. Two copies claiming the same name. |
| End to end | The whole app from config file to mock server. Only the physical key press is simulated. |
| Smoke | The finished bundle: starts, creates a private config file, quits. Runs only once, even if several copies start together or one crashes. |
| Mutation | [Muter](https://github.com/muter-mutation-testing/muter) changes `HAAssistantCore`; a test should fail for each change. |

`scripts/test.sh` insists on the summary at the end of every test run. Swift Package Manager takes a test process
that ends early for a success, and AppKit can end one by stopping the run loop.

GitHub Actions runs all of this and `make dry` for every pull request, on one machine with macOS 27. The actions are
pinned to commits, and Dependabot proposes updates.

Two more checks look at the code itself. `make dry` fails if two functions or computed properties are at least 80 %
alike, with [dryer](https://github.com/unclebob/dryer). It skips initializers and anything under four lines.
`make crap` lists functions that are complex and poorly tested, with [crapper](https://github.com/unclebob/crapper).
It only reports, and is not part of CI. Both belong to
[ub-mode](https://github.com/unclebob/ub-mode), a skill for coding agents in `.claude/skills/ub-mode`. It is a copy of
commit `3da62bf` with three changes: it names the commands of this project, it ends with a pull request, and it leaves
out the mutator tool, because Muter does that job here. `scripts/quality.sh` pins both tools and what they download,
and has crapper read the results of `make coverage`. On its own, crapper would run the tests outside the network
sandbox.

What still needs a person: a physical key press while another app is in front, the permission prompts for the local
network and for notifications, and a look at the menu bar icon. To see a notification, run `make dev` and press the
shortcut for the garage, which always fails. macOS refuses notifications from apps in a temporary folder.

## Possible next steps

- Sign with a Developer ID and notarize, so the app can be distributed as a download.
- Drag to reorder shortcuts.
- Find servers on the local network automatically.
