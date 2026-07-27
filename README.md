# Cue

Cue is a local-first macOS notch companion for the apps that need your
attention. It keeps the collapsed state quiet, then reveals active Codex tasks
and unread notifications when you hover the hardware notch.

> [!IMPORTANT]
> Cue is an experimental community project. It reads local, undocumented macOS
> and application data that may change without notice. Review the
> [privacy model](PRIVACY.md) before granting Full Disk Access.

## Highlights

- Minimal notch status: blue for active work, red for attention, nothing when
  quiet.
- Exact Codex task navigation through local `codex://` deep links.
- Mattermost notification grouping with best-effort links back to the original
  conversation.
- Generic notification sources for user-selected macOS apps.
- Collapsible, reorderable platform sections and reorderable source management.
- No Cue account, provider API key, analytics, or Cue server.
- Pretendard typography and native SwiftUI/AppKit implementation.

## Requirements

- A Mac with a hardware notch
- macOS 14 or later
- Xcode Command Line Tools with Swift 6
- ChatGPT/Codex, Mattermost, or other source apps installed as needed
- Optional: Homebrew Node.js for exact Mattermost destination capture

Cue can run on a display without a notch for development, but its primary
interface is designed around the built-in MacBook notch. Cue bundles the
Light, Regular, and Medium weights of Pretendard 1.3.9, so teammates do not
need to install a system font.

## Install from source

There is not yet a Developer ID-notarized binary release. Each contributor or
teammate currently builds and signs Cue locally:

```sh
git clone https://github.com/exemchs/cue.git
cd cue
./Scripts/setup-signing-identity.sh
./Scripts/allow-local-signing.sh
./Scripts/build-app.sh
ditto dist/Cue.app /Applications/Cue.app
open /Applications/Cue.app
```

`allow-local-signing.sh` must be run in an interactive Terminal because it asks
for the macOS login-keychain password without displaying or storing it. The
local signing identity is created independently on each Mac and is never
committed to the repository.

After launching:

1. Right-click Cue and choose **앱 추가**.
2. Select ChatGPT, Mattermost, or another installed app.
3. If Cue shows a local-access row, open **System Settings → Privacy & Security
   → Full Disk Access** and enable `/Applications/Cue.app`.
4. Allow a one-time relaunch if macOS requests it.

Keep Cue in `/Applications` and keep the same local signing identity across
rebuilds so macOS can retain its privacy approval.

## How sources work

### Codex

Cue recognizes `/Applications/ChatGPT.app` with bundle identifier
`com.openai.codex`. It reads the current user's local Codex thread catalog and
event logs, excludes ChatGPT Classic, CLI runs, and sub-agent threads, and shows
only user-visible task status. Clicking a row opens that exact Codex task.

### Mattermost

Cue reads local macOS Notification Center history. For notifications delivered
after its local bridge is attached, Cue also captures the destination permalink
from Mattermost's local notification dispatcher. The bridge is bound to
`127.0.0.1` and stores only a fingerprint, capture time, and destination URL.

Enabling the Mattermost source may relaunch Mattermost once with a loopback-only
debugging endpoint. If Homebrew Node.js is unavailable, unread notifications
still work but exact destination links may fall back to opening Mattermost.

### Other applications

Choose any installed `.app` from **앱 추가**. Cue stores its display name,
bundle identifier, local path, enabled state, and acknowledgement cursor. It
shows delivered notification titles and bodies when macOS has stored them.
Generic sources do not claim to know an app's internal “working” state.

## Local development

```sh
swift build
```

Useful preview arguments include:

```sh
swift run Cue --preview-regular-app --preview-many-platforms \
  --preview-session-overflow --preview-short-content
```

The signed app bundle is built with:

```sh
./Scripts/build-app.sh
```

See [team distribution](Docs/TEAM_DISTRIBUTION.md) for Developer ID signing and
Apple notarization, and [distribution strategy](Docs/DISTRIBUTION_STRATEGY.md)
for the direct-download versus Mac App Store trade-off.

## Architecture

- `CueModel`: local source configuration, state aggregation, and persistence
- `LocalActivityMonitor`: Codex and Notification Center readers
- `MattermostBridgeSupervisor`: loopback-only Mattermost destination bridge
- `CueNotchView`: notch, activity list, source management, and drag ordering
- `NotchPanelController`: multi-display notch geometry and AppKit panel behavior

All runtime data stays on the current Mac. See [PRIVACY.md](PRIVACY.md) for the
exact files Cue reads and writes.

## Contributing

Issues and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md)
before submitting a change. Security reports should follow
[SECURITY.md](SECURITY.md).

## License

Cue source code is available under the [MIT License](LICENSE).

Bundled Pretendard font files are distributed under the SIL Open Font License
1.1. The original license is included in
`Sources/Cue/Resources/Licenses/Pretendard-OFL-1.1.txt`.

ChatGPT, OpenAI, Mattermost, macOS, and other product names and installed
application icons belong to their respective owners. Cue is not affiliated
with or endorsed by those companies.
