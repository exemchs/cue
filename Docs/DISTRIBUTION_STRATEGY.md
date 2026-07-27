# Cue distribution strategy

## Recommended first release

Ship Cue directly as a Developer ID-signed and notarized download. A GitHub
repository can be public or private; that choice is independent of whether the
binary is safe and convenient to install. Publish the notarized ZIP from
`Scripts/build-distribution.sh` as a GitHub Release or on a small product site.

This is the shortest route because Cue's current value depends on local access:

- reading the user's local Codex state and event logs;
- reading macOS Notification Center's local database;
- requesting user-granted Full Disk Access;
- running a loopback-only Mattermost bridge and reconnecting Mattermost
  locally.

## Why not the Mac App Store first

Mac App Store apps must use App Sandbox and public APIs. Cue currently needs
cross-application local data that is outside its sandbox, and the Notification
Center database is an implementation detail rather than a public provider API.
An App Store version would therefore be a separate architecture project, not a
packaging task. It would likely need supported provider integrations, explicit
user-selected file access, or companion extensions and would lose parts of the
current zero-API experience.

## Open source decision

Open sourcing can be useful for trust, community-built local adapters, and
auditing a tool with Full Disk Access. It does not replace Developer ID signing
or notarization for normal users downloading a ready-made app.

A pragmatic sequence is:

1. Create a clean repository and choose a license.
2. Keep credentials, certificates, local paths, QA captures, and user data out
   of the repository.
3. Publish signed and notarized GitHub Releases.
4. Open the source when the connector interface and contribution rules are
   stable.
5. Revisit an App Store edition only if supported sandbox-friendly data sources
   can provide the core experience.
