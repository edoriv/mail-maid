import AppKit
import Foundation

enum EngineError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case .message(let value) = self { return value }
        return nil
    }
}

/// A single, serial AppleScript bridge, no Accessibility or GUI automation.
enum Engine {
    static let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Mail Maid.log")

    static func run(mode: String, rule: String = "", days: String = "", destination: String = "") throws -> NSAppleEventDescriptor {
        precondition(Thread.isMainThread, "AppleScript execution must be on the main thread")
        do {
            guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == "com.apple.mail" }) else {
                throw EngineError.message("Mail is closed; no action taken.")
            }
            guard let url = Bundle.main.url(forResource: "mail-maid", withExtension: "scpt") else {
                throw EngineError.message("Mail Maid's bundled script is missing.")
            }
            var loadError: NSDictionary?
            guard let script = NSAppleScript(contentsOf: url, error: &loadError) else {
                throw EngineError.message(loadError?.description ?? "Cannot load script.")
            }
            let inputs = ["MAIL_MAID_MODE": mode, "MAIL_MAID_RULE": rule,
                          "MAIL_MAID_DAYS": days, "MAIL_MAID_DESTINATION": destination]
            var prior: [String: String] = [:]
            for (key, value) in inputs {
                if let old = getenv(key) { prior[key] = String(cString: old) }
                setenv(key, value, 1)
            }
            defer {
                for key in inputs.keys {
                    if let old = prior[key] { setenv(key, old, 1) } else { unsetenv(key) }
                }
            }
            var error: NSDictionary?
            let result = script.executeAndReturnError(&error)
            if let error {
                throw EngineError.message(error[NSAppleScript.errorMessage] as? String ?? error.description)
            }
            return result
        }
    }

    static func log(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        do {
            try FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: logURL.path) {
                try Data().write(to: logURL)
            }
            let handle = try FileHandle(forWritingTo: logURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
        } catch { NSLog("Mail Maid: log unavailable: %@", error.localizedDescription) }
    }
}

extension NSAppleEventDescriptor {
    func text(_ position: Int) -> String { atIndex(position)?.stringValue ?? "" }
    var strings: [String] {
        guard numberOfItems > 0 else { return [] }
        return (1...numberOfItems).compactMap { atIndex($0)?.stringValue }
    }
}
