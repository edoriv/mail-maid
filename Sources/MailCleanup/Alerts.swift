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

    static func prompt(title: String, message: String, placeholder: String) -> String? {
        withKeyboardFocus {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            alert.icon = mailIcon()
            alert.addButton(withTitle: "Add")
            alert.addButton(withTitle: "Cancel")

            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 24))
            field.placeholderString = placeholder
            field.stringValue = ""
            alert.accessoryView = field
            alert.window.initialFirstResponder = field

            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
    }

    static func notify(subtitle: String, body: String) {
        let note = NSUserNotification()
        note.title = "Mail Cleanup"
        note.subtitle = subtitle
        note.informativeText = body
        NSUserNotificationCenter.default.deliver(note)
    }
}
