# Cue team distribution

Cue's connectors are local by design. Codex reads the user's local Codex state,
Mattermost uses local macOS notifications plus a loopback-only bridge, and any
additional app is read from the Mac's local Notification Center history. Cue
does not require provider API keys or a Cue server.

The current default `dist/Cue.app` is signed with `Cue Local Signing`. That
identity exists only on the development Mac, so this bundle is not a team
distribution artifact.

## One-time release setup

1. Register one permanent bundle identifier for Cue, for example
   `com.example.cue`. Do not change it between versions.
2. Install the team's **Developer ID Application** certificate in the release
   Mac's login keychain.
3. Store Apple notarization credentials in Keychain:

   ```sh
   xcrun notarytool store-credentials "cue-notary"
   ```

4. Build, sign, notarize, staple, and package:

   ```sh
   CUE_CODESIGN_IDENTITY="Developer ID Application: Example, Inc. (TEAMID)" \
   CUE_BUNDLE_IDENTIFIER="com.example.cue" \
   CUE_NOTARY_PROFILE="cue-notary" \
   ./Scripts/build-distribution.sh
   ```

The output is `dist/Cue-<version>-macos.zip`. The script refuses a local
self-signed identity or a `local.*` bundle identifier, enables the hardened
runtime for Developer ID builds, waits for notarization, staples the result,
and verifies it before creating the final archive.

## Teammate onboarding

1. Move `Cue.app` to `/Applications` before opening it.
2. Open Cue once.
3. In **System Settings → Privacy & Security → Full Disk Access**, add and
   enable `/Applications/Cue.app`.
4. Allow one relaunch if macOS requests it.
5. Right-click Cue, choose **앱 추가**, and select installed apps from Cue's
   own control screen.

Full Disk Access belongs to Cue itself. After the first grant, selecting Figma,
KakaoTalk, Mail, or another notification source does not create a separate
system permission prompt. App icons and bundle identifiers are read from the
selected installed `.app`; users do not need to prepare icons.

Keep the same Developer ID signature, bundle identifier, and installation
location for every update. Changing identity or shipping an ad-hoc/self-signed
replacement can make macOS treat Cue as a different app and request access
again.

## Managed Macs

On organization-managed Macs, IT can deploy a Privacy Preferences Policy
Control profile for Cue's stable bundle identifier and designated code
requirement. That is the only supported route to centrally preconfigure the
privacy decision. Cue itself must not attempt to click System Settings or
bypass macOS privacy controls.

## Connector scope

Generic apps expose delivered notification count, title, body, time, installed
icon, and a destination URL only when macOS stored one. A generic connector
cannot infer an app-specific `작업 중` state or guarantee an exact in-app
destination. Richer behavior needs a dedicated local adapter, like Cue's Codex
reader or Mattermost loopback bridge, while keeping the same no-provider-API
principle.
