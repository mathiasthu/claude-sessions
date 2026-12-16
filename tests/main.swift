// Runs the real updateClaude() against the fake app. Started by tests/run.sh.
import AppKit

setvbuf(stdout, nil, _IONBF, 0)
precondition(claudeApp != "/Applications/Claude.app", "refusing to run against the real Claude")
Thread.detachNewThread {
    switch CommandLine.arguments[1] {
    case "waiting": print(waitingClaudeUpdate() ?? "none")
    case "open": openApp(Profile(rawValue: CommandLine.arguments[2])!); Thread.sleep(forTimeInterval: 2)
    case "update": print(updateClaude { print("step: \($0)") })
    case "running": print(Profile.allCases.filter { pid(of: $0) != nil }.map(\.rawValue).joined(separator: ","))
    case "quit": for p in Profile.allCases { if let n = pid(of: p) { kill(n, SIGTERM) } }
    default: exit(2)
    }
    exit(0)
}
RunLoop.main.run()
