<img src="Resources/icon-1024.png" width="128" alt="UsageBar icon" align="right">

# UsageBar

A small macOS menu bar app that shows, next to your Wi-Fi icon:

- how much **disk space** is left, and
- how much of your **Claude**, **ChatGPT (Codex)** and **Gemini** usage limits is left, for every account signed in on the Mac.

Each provider gets its own menu bar item showing the 5-hour and weekly limits side by side (`MAIN 5h 66% 7d 39%`), colour-coded, rotating between accounts. Click any item for the full overview.

[Tiếng Việt](README.vi.md)

<p align="center">
  <img src="docs/images/overview.png" width="368" alt="Overview popover: disk card, Claude with two accounts, ChatGPT and Gemini cards">
  &nbsp;&nbsp;
  <img src="docs/images/settings.png" width="420" alt="Settings window">
</p>

<sub>Screenshots use sample data.</sub>

## Features

- **Rotating menu bar items.** One item each for Disk, Claude, ChatGPT and Gemini, in that order. Every number is what's **left**, not what's used.
  - Disk: `% free` → `GB free`
  - Claude / ChatGPT: `5h` session and `7d` weekly limit side by side, one account at a time
  - Each number is coloured by what's left: green (50%+) → yellow (25–50%) → orange (10–25%) → red (under 10%). When the weekly limit is red, the 5h number turns red too, since the session can't be used either.
  - Gemini: daily quota (`24h`)
  - Hover an item to pause it and see a tooltip with everything.
- **Several accounts per provider.** Each account gets a label of up to 4 characters (`MAIN`, `WORK`, `PRO`…) shown next to the icon. Rename it right in the popover or in Settings.
- **Warnings.** The popover shows a banner listing what's low when a limit drops below 20% left (configurable). The disk item turns orange when less than 10% is free.
- **Quick-open app.** The disk card has an **Open** button for an app of your choice, such as Disk Utility or a third-party cleaner.
- **Single-item layout** for notched MacBooks with a crowded menu bar: one item that cycles through everything.
- Light and dark mode, launch at login, and a refresh interval you can change.

## Requirements

- macOS 14 Sonoma or later
- Xcode or the Command Line Tools (Swift 5.10+) to build

## Build and run

```bash
git clone https://github.com/duclong2301/usage-bar.git
cd usage-bar
./scripts/build-app.sh
open build/UsageBar.app
```

To keep it, copy the app into Applications and turn on **Launch at login** in Settings:

```bash
cp -R build/UsageBar.app /Applications/
```

The build is signed ad hoc (no developer certificate). It is a menu-bar-only app, so it has no Dock icon. Quit it from the popover.

## Where the numbers come from

UsageBar reuses the sign-ins that the official apps and CLIs already keep on your Mac. You never type a password or API key into it.

| Item | Read from | Asked from |
|---|---|---|
| Disk | Capacity of the startup volume `/` | – (local) |
| Claude CLI | Keychain item `Claude Code-credentials`, written by the `claude` CLI | `api.anthropic.com/api/oauth/usage` |
| Claude Desktop *(opt-in)* | Encrypted token cache in `~/Library/Application Support/Claude/config.json`, decrypted with the `Claude Safe Storage` Keychain key | `api.anthropic.com/api/oauth/usage` |
| ChatGPT | `~/.codex/auth.json`, written by `codex login` (honours `CODEX_HOME`) | `chatgpt.com/backend-api/wham/usage` |
| Gemini | `~/.gemini/oauth_creds.json`, written by Gemini CLI | `cloudcode-pa.googleapis.com` (`loadCodeAssist`, `retrieveUserQuota`) |

How each source behaves:

- **Disk.** Shows the volume's available capacity. "Purgeable" is space macOS can free on demand.
- **Claude CLI.** The access token lives about an hour, and the CLI renews it whenever you use it. UsageBar never renews it itself, because that would rotate the CLI's refresh token behind its back. When the token has expired, the card says so and keeps the last numbers, tagged with their time. Run `claude` once to get fresh numbers.
- **Claude Desktop.** This source is **off by default**. Turn it on in *Settings → Accounts*. macOS then asks once whether UsageBar may use the `Claude Safe Storage` Keychain item. The key and tokens are kept in memory only.
- **ChatGPT.** Shows the Codex 5-hour and weekly limits that come with your ChatGPT plan.
- **Gemini.** Shows the tightest quota bucket. The item stays hidden if Gemini CLI isn't signed in. *This source has not been tested against a live account yet.*

> These usage endpoints are the ones the official clients use themselves. They are undocumented and may change without notice. UsageBar is not affiliated with Anthropic, OpenAI or Google.

## Privacy

- Tokens are only sent to the service that issued them (the hosts in the table above). There is no other network traffic, no analytics, and no server of its own.
- Nothing secret is written to disk. Settings (labels, thresholds, quick-open app) are kept in `UserDefaults` under `local.usagebar.app`.
- UsageBar never refreshes, rewrites or deletes any provider's credentials.

## Settings

| Section | Options |
|---|---|
| Disk | Quick-open app, warn when free space is below N % |
| Accounts | Read the Claude Desktop sign-in; for each account: label (max 4 characters), show/hide in the menu bar rotation |
| Menu bar | One item per provider or single item, rotate every N seconds, turn orange below N % left |
| General | Refresh every N minutes, launch at login |

## Troubleshooting

| Symptom | Fix |
|---|---|
| Claude CLI shows "Session expired" | Run `claude` in Terminal once, then press **Retry**. |
| Claude Desktop shows "Session expired" | Open Claude Desktop once, then press **Retry**. |
| macOS asks for the Keychain again after rebuilding | Ad hoc signatures change with every build. Choose **Always Allow** once per build. |
| ChatGPT says "Not connected" | Run `codex login`. |
| Items are hidden behind the notch | Switch to *Settings → Menu bar → Single item*. |

## Project layout

```
Sources/UsageBar/
  main.swift, AppDelegate.swift     app entry (accessory app, no Dock icon)
  AppSettings.swift                 UserDefaults-backed settings
  UsageStore.swift                  refresh loop, merges results, warnings
  StatusBarController.swift         NSStatusItems, rotation, hover pause, popover
  Models.swift                      providers, accounts, windows, formatting
  Providers/                        disk, Claude (CLI + Desktop), Codex, Gemini
  Views/                            popover (SwiftUI), settings window, components
scripts/build-app.sh                release build and .app bundle
scripts/make-icon.sh                redraws Resources/icon-1024.png and AppIcon.icns
Resources/                          app icon
```

## Development

```bash
swift build                        # debug build
./scripts/build-app.sh             # release .app in build/
build/UsageBar.app/Contents/MacOS/UsageBar --snapshot docs/images --demo
```

`--snapshot <dir>` renders the popover and Settings window to PNG files and quits. Add `--demo` to use sample data, which is how the screenshots above were made. Snapshot runs never touch the Claude Desktop Keychain item.

## License

[MIT](LICENSE)
