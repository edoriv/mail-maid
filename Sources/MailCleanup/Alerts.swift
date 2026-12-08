import AppKit

enum Alerts {
    private static func mailIcon() -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(named: NSImage.applicationIconName) ?? NSImage()
    }

    /// Run a modal while the accessory app can accept keystrokes.
    @discardableResult
    private static func withKeyboardFocus<T>(_ body: () -> T) -> T {
        let previous = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        defer { NSApp.setActivationPolicy(previous) }
        return body()
    }

    static func confirm(title: String, body: String, ok: String = "OK") -> Bool {
        withKeyboardFocus {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = body
            alert.icon = mailIcon()
            alert.addButton(withTitle: ok)
            alert.addButton(withTitle: "Cancel")
            return alert.runModal() == .alertFirstButtonReturn
        }
    }

}
