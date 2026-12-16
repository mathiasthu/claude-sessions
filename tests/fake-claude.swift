// Stand-in for Claude.app: a Cocoa app that does nothing and quits when asked.
// With FAKE_REFUSES_QUIT in its bundle it ignores the request, like an open dialog.
import AppKit

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let refuses = Bundle.main.path(forResource: "FAKE_REFUSES_QUIT", ofType: nil) != nil
            && CommandLine.arguments.contains { $0.hasPrefix("--user-data-dir=") }
        return refuses ? .terminateCancel : .terminateNow
    }
}
let delegate = Delegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
