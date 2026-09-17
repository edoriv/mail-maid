import Foundation

/// Runs mail-cleanup.applescript in-process so Automation and Accessibility
/// grants on Mail Cleanup.app apply. Serialised: AppleScript is not re-entrant.
enum Engine {
    private static let queue = DispatchQueue(label: "com.mail-cleanup.engine")

    static var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/mail-cleanup.log")
    }

    static func scriptURL() -> URL? {
        let bundle = Bundle.main
        if let url = bundle.url(forResource: "mail-cleanup", withExtension: "scpt") { return url }
        if let url = bundle.url(forResource: "mail-cleanup", withExtension: "applescript") { return url }

        let exeDir = URL(fileURLWithPath: CommandLine.arguments[0])
            .deletingLastPathComponent()
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let candidates = [
            exeDir.appendingPathComponent("mail-cleanup.applescript"),
            exeDir.appendingPathComponent("../mail-cleanup.applescript"),
            cwd.appendingPathComponent("mail-cleanup.applescript"),
        ]
        return candidates
            .map { $0.standardizedFileURL }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Execute the engine. Returns the script's return value (the collected
    /// report, sender dump, or help text), or nil if the script could not run.
    static func run(args: [String], extraEnv: [String: String] = [:]) -> String? {
        queue.sync {
            guard let url = scriptURL(), let script = load(url) else { return nil }

            let previousArgs = getenv("MAIL_CLEANUP_ARGS").map { String(cString: $0) }
            let previousCli = getenv("MAIL_CLEANUP_CLI").map { String(cString: $0) }
            var previousExtra: [String: String?] = [:]

            setenv("MAIL_CLEANUP_ARGS", args.joined(separator: " "), 1)
            unsetenv("MAIL_CLEANUP_CLI")
            for (key, value) in extraEnv {
                previousExtra[key] = getenv(key).map { String(cString: $0) }
                setenv(key, value, 1)
            }

            defer {
                if let previousArgs {
                    setenv("MAIL_CLEANUP_ARGS", previousArgs, 1)
                } else {
                    unsetenv("MAIL_CLEANUP_ARGS")
                }
                if let previousCli {
                    setenv("MAIL_CLEANUP_CLI", previousCli, 1)
                } else {
                    unsetenv("MAIL_CLEANUP_CLI")
                }
                for (key, value) in previousExtra {
                    if let value {
                        setenv(key, value, 1)
                    } else {
                        unsetenv(key)
                    }
                }
            }

            var error: NSDictionary?
            let result = script.executeAndReturnError(&error)
            if let error {
                let message = error[NSAppleScript.errorMessage] as? String ?? "\(error)"
                FileHandle.standardError.write(Data("mail-cleanup: \(message)\n".utf8))
                return nil
            }
            return result.stringValue ?? ""
        }
    }

    private static func load(_ url: URL) -> NSAppleScript? {
        if url.pathExtension == "applescript" {
            guard let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return NSAppleScript(source: source)
        }
        var error: NSDictionary?
        return NSAppleScript(contentsOf: url, error: &error)
    }
}
