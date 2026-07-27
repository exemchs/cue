# Contributing to Cue

Thank you for helping improve Cue.

## Before opening a pull request

1. Open an issue for substantial behavior or architecture changes.
2. Keep all adapters local-first. Do not add provider credentials, telemetry,
   remote analytics, or a Cue backend without prior discussion.
3. Preserve user choice: sources must be explicitly added and removable.
4. Never bypass macOS privacy controls or automate consent in System Settings.
5. Do not commit local databases, event logs, notifications, screenshots with
   private content, certificates, or build artifacts.

## Build and validate

```sh
swift build
./Scripts/build-app.sh
```

For UI changes, verify a regular preview and the hardware-notch presentation:

```sh
swift run Cue --preview-regular-app --preview-many-platforms \
  --preview-session-overflow --preview-short-content
```

Check compact and overflow layouts, hover exit, source toggles, deletion
confirmation, drag ordering, Reduce Motion, and multi-display placement when
the change touches those surfaces.

## Pull requests

- Keep the change focused.
- Explain the user impact and local-data implications.
- Include the checks you ran.
- Use generic demo names and messages.
- Do not attach screenshots containing real work or personal notifications.

By contributing, you agree that your contribution is licensed under the MIT
License.
