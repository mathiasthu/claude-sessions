// Stand-in for ShipIt: waits until every copy of the fake app is gone, then swaps in the update.
// Arguments: <app> <staged app> <install|fail>
import AppKit

let app = CommandLine.arguments[1], staged = CommandLine.arguments[2], mode = CommandLine.arguments[3]
func appRunning() -> Bool {
    NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.resolvingSymlinksInPath().path == URL(fileURLWithPath: app).resolvingSymlinksInPath().path }
}
while appRunning() {
    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
}
Thread.sleep(forTimeInterval: 2)
if mode == "install" {
    try! FileManager.default.moveItem(atPath: app, toPath: app + ".old")
    try! FileManager.default.moveItem(atPath: staged, toPath: app)
}
