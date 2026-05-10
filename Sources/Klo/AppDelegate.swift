import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var caffeinateManager: CaffeinateManager!
    private var menuBarController: MenuBarController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        caffeinateManager = CaffeinateManager()
        menuBarController = MenuBarController(caffeinateManager: caffeinateManager)
        menuBarController.setup()
    }

    func applicationWillTerminate(_ notification: Notification) {
        caffeinateManager.stop()
    }
}
