import AppKit
import MailCleanupCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MenuController.shared.start()
    }
}

let intent = LaunchIntent.parse(
    arguments: Array(CommandLine.arguments.dropFirst()),
    envArgs: ProcessInfo.processInfo.environment["MAIL_CLEANUP_ARGS"]
)
switch intent {
case .help:
    if let text = Engine.run(args: ["--help"]), !text.isEmpty {
        print(text)
    } else {
        print("Apple Mail cleanup across all accounts.")
        print("Usage: MailCleanup [--rules|--junk|--trash|--all|--senders] [--dry-run] [--quiet]")
    }
case .oneshot(let args):
    let result = Engine.run(args: args)
    if result == nil {
        fputs("mail-cleanup: engine failed\n", stderr)
        exit(1)
    }
    if !args.contains("--quiet"), let result, !result.isEmpty {
        print(result)
    }
case .menubar:
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
