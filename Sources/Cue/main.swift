import AppKit

let application = NSApplication.shared
let delegate = CueAppDelegate()
let usesRegularPreviewActivation = ProcessInfo.processInfo.arguments.contains(
    "--preview-regular-app"
)

application.delegate = delegate
application.setActivationPolicy(
    usesRegularPreviewActivation ? .regular : .accessory
)
application.run()
