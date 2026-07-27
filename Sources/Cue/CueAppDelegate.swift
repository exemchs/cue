import AppKit

@MainActor
final class CueAppDelegate: NSObject, NSApplicationDelegate {
    private var panelController: NotchPanelController?
    private var model: CueModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        CueFontRegistry.registerBundledFonts()

        let model = CueModel()
        let controller = NotchPanelController(model: model)
        self.model = model
        panelController = controller
        controller.show()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
