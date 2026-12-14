import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: NotchController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Just installed by the copy before, which is quitting: wait up to 10 s for it.
        start(waits: CommandLine.arguments.contains(UpdateCheck.reopenedArgument) ? 40 : 0)
    }

    private func start(waits: Int) {
        // A second copy would draw a second cat on top of the first.
        let current = NSRunningApplication.current
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != current && !$0.isTerminated }) {
            if waits > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.start(waits: waits - 1) }
            } else {
                NSApp.terminate(nil)
            }
            return
        }
        BackgroundCursor.allow()
        controller = NotchController()
        controller?.start()
    }

    /// Opening the app again is another way to reach the settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controller?.showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { controller?.stop() }
}
