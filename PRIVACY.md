# Cue privacy model

Cue is local-first software. It has no Cue account, analytics SDK, telemetry
endpoint, provider API integration, or Cue-operated server.

## Why Full Disk Access is requested

macOS protects Notification Center history and some user-owned application
state. Cue uses Full Disk Access to read those local files after the user adds a
source and grants permission in System Settings.

Full Disk Access is a broad macOS permission. Only grant it after reviewing the
source and installing the exact build you intend to use.

## Data Cue reads

- Codex thread metadata from the current user's `~/.codex` state database
- User-visible Codex task events from local thread event logs
- Delivered macOS notifications from Notification Center's local database
- Mattermost's local server configuration to resolve the active workspace
- Installed application names, bundle identifiers, paths, and icons for apps
  explicitly selected by the user

Cue does not read or store Codex agent reasoning, Mattermost cookies, provider
access tokens, passwords, or message history outside delivered notifications.

## Data Cue writes

- Source configuration, enabled state, display order, collapsed sections, and
  acknowledgement cursors in macOS `UserDefaults`
- For the optional Mattermost bridge:
  `~/Library/Application Support/Cue/mattermost-destinations.jsonl`

Mattermost bridge records contain only a SHA-256 notification fingerprint,
capture time, and a `mattermost://` destination. The file is created with
owner-only permissions. Message text, cookies, and tokens are not written to
that file.

## Network behavior

Cue does not contact OpenAI, Mattermost, or any Cue service. The optional
Mattermost bridge connects only to a debugging endpoint bound to
`127.0.0.1:49371`. The Mattermost application itself continues to use its own
normal network connection.

## Removing local data

Removing a source deletes its Cue configuration and acknowledgement cursor.
To remove all remaining Cue state, quit Cue and delete:

- Cue's preferences for its bundle identifier
- `~/Library/Application Support/Cue`

You can revoke Full Disk Access at any time in System Settings.
