<p align="center"><img src="Assets/logo.svg" width="128" alt=""></p>

# HA assistant

[![CI](https://github.com/wlk/ha-assistant/actions/workflows/ci.yml/badge.svg)](https://github.com/wlk/ha-assistant/actions/workflows/ci.yml)

A small macOS menu bar app that runs [Home Assistant](https://www.home-assistant.io) actions with global
keyboard shortcuts. Press ⌃⌥L in any app, and the desk lamp goes on.

- Native: Swift and AppKit, no dependencies, about 1 MB on disk.
- Talks directly to your server. No other Home Assistant software is needed on the Mac.
- Needs neither the Accessibility nor the Input Monitoring permission.
- Everything it remembers is in one JSON file.

## Install

You need macOS 27 and Apple's command line tools (`xcode-select --install`). Xcode is not needed. The app may also
work on older versions, down to macOS 14, but nobody tests that.

```sh
git clone https://github.com/wlk/ha-assistant.git
cd ha-assistant
make install      # builds the app and copies it to /Applications
```

Open **HA assistant** and fill in the settings window:

1. **Server address**, for example `http://homeassistant.local:8123`.
2. **Access token**. *Create Token…* opens the right page of your Home Assistant. Create a long-lived access
   token there and paste it.
3. **Test Connection**. macOS may ask for permission to find devices on your local network. The app needs it to
   reach a server at home.
4. In **Shortcuts**, add a shortcut, record its keys, and choose an action and an entity.

The icon in the menu bar shows how the last action went: ✓ done, ! failed, … no answer, so it may or may not
have run. The menu says what happened.

Only one copy of the app runs at a time. Opening it again brings up the settings of the one that is running. That
also helps if the icon does not fit into your menu bar.

If an action fails, you also hear the alert sound, and a notification says why. Click it to open the settings.
Under **Notifications** in the settings you choose what happens when an action fails and when it succeeds: a
notification, a sound, both or nothing. macOS asks for your permission before the first notification. You can change
your mind later in System Settings under Notifications. Sounds need no permission.

## Configuration

The settings window edits `~/Library/Application Support/HA assistant/config.json`. You can edit the file
yourself, too. Changes apply as soon as you save, even while the settings window is open. If the file has a
mistake, the app says where and leaves the file alone. Until you quit the app, it keeps working with the last good
version.

```json
{
  "version": 1,
  "server": {
    "url": "http://homeassistant.local:8123",
    "token": "your long-lived access token",
    "timeout_seconds": 10
  },
  "launch_at_login": false,
  "notifications": {
    "failure": { "popup": true, "sound": "alert" },
    "success": { "popup": false, "sound": "Glass" }
  },
  "shortcuts": [
    {
      "name": "Desk lamp",
      "keys": "ctrl+opt+l",
      "action": "light.toggle",
      "entity_id": "light.desk"
    },
    {
      "name": "Evening",
      "keys": "ctrl+opt+e",
      "action": "light.turn_on",
      "entity_id": ["light.kitchen", "light.living_room"],
      "data": { "brightness_pct": 40, "transition": 2 }
    },
    {
      "name": "Good night",
      "keys": "ctrl+opt+cmd+f12",
      "action": "script.good_night",
      "enabled": false
    }
  ]
}
```

| Setting | Meaning |
| --- | --- |
| `server.url` | Address of Home Assistant, starting with `http://` or `https://`. |
| `server.token` | Long-lived access token. |
| `server.timeout_seconds` | How long to wait for an answer, up to 300. Default: 10. |
| `launch_at_login` | Open the app at login. Works once the app is in an Applications folder. |
| `notifications.failure.popup` | Show a notification when an action fails or gets no answer. Default: `true`. |
| `notifications.failure.sound` | Sound to play then, see below. Default: `alert`. |
| `notifications.success.popup` | Show a notification when an action succeeds. Default: `false`. |
| `notifications.success.sound` | Sound to play then, see below. Default: `none`. |
| `shortcuts[].name` | Shown in the menu. Optional. |
| `shortcuts[].keys` | Modifiers and one key, joined with `+`. |
| `shortcuts[].action` | Any Home Assistant action, as `domain.action`. |
| `shortcuts[].entity_id` | One entity or a list. Leave it out for actions that need none. |
| `shortcuts[].data` | Further fields for the action, such as `area_id`. Optional. |
| `shortcuts[].enabled` | `false` switches the shortcut off. |

**Modifiers:** `ctrl`, `opt`, `shift`, `cmd`. A shortcut needs `ctrl` or `cmd`, except on function keys.

**Keys:** `a`–`z`, `0`–`9`, `f1`–`f20`, `space`, `tab`, `return`, `escape`, `delete`, `forward_delete`, `left`,
`right`, `up`, `down`, `home`, `end`, `page_up`, `page_down`, `minus`, `equal`, `left_bracket`, `right_bracket`,
`backslash`, `semicolon`, `quote`, `comma`, `period`, `slash`, `grave`, `section`, `keypad_0`–`keypad_9`,
`keypad_decimal`, `keypad_plus`, `keypad_minus`, `keypad_multiply`, `keypad_divide`, `keypad_equals`,
`keypad_enter`, `keypad_clear`. Names stand for positions on a US keyboard. The app shows them as they are
labeled on your layout.

**Sounds:** `none`, `alert` for the alert sound chosen in System Settings, or the name of a sound on your Mac, for
example `Glass`, `Hero` or `Basso`. To add your own, put an audio file into `~/Library/Sounds` and use its name without
the extension. If there is no sound of that name, you hear the alert sound.

`--config <file>` on the command line uses another file.

## Security

- The access token is stored in the config file as plain text. The app closes the file to other user accounts on
  the Mac, but every program you run can read it. Keep the file out of shared folders and public dotfiles. You can
  revoke the token on your Home Assistant profile page.
- With an `http` address, the token crosses the network unencrypted. That is common at home. Use `https` for
  connections over the internet.
- The token is sent to the configured address only. The app does not follow redirects.

## Development

```sh
make dev          # debug build against a mock server that prints every action it receives
make test         # unit, integration and end-to-end tests
make coverage     # tests plus line coverage, at least 80 %
make mutation     # changes the code in many small ways and checks that the tests notice
make crap         # lists functions that are complex and poorly tested
make dry          # checks that no two functions look alike
make smoke        # starts the finished app in a throwaway setup
make lint
```

**Development never touches a real home.** Debug builds and tests refuse every address except a mock server on
the same Mac, named in `HA_ASSISTANT_MOCK_SERVER`. When that variable is set, release builds do the same. On top
of that, all commands above that run the app or its tests do so in a sandbox. Its network ends at this Mac and
leaves out port 8123, where a real Home Assistant would listen.

`make crap` and `make dry` need Python 3.11 or later.

[docs/DESIGN.md](docs/DESIGN.md) explains how the app is built and why.

## License

[MIT](LICENSE). This project is not affiliated with Home Assistant.
