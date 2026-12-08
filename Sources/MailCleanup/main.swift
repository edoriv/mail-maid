import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MenuController.shared.start()
    }
}

// No inherited command-line cleanup modes. An argument is not consent to move mail.
if CommandLine.arguments.count > 1 {
    fputs("Mail Maid is a menu bar application. Open the app to preview or schedule a rule.\n", stderr)
    exit(1)
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
