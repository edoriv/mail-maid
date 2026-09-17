import Foundation

public struct Counts: Equatable {
    public var rules: Int
    public var junk: Int
    public var trash: Int

    public init(rules: Int, junk: Int, trash: Int) {
        self.rules = rules
        self.junk = junk
        self.trash = trash
    }

    public var total: Int { rules + junk + trash }

    public enum Mode: String {
        case rules = "--rules"
        case junk = "--junk"
        case trash = "--trash"
        case all = "--all"
    }

    /// Count for the mailboxes a mode acts on. Compare like with like:
    /// clearing junk or matched mail moves messages into the trash, so
    /// measuring --junk/--rules against the combined total would under-report.
    public static func measure(mode: Mode, rules: Int?, junk: Int?, trash: Int?) -> Int {
        let r = rules ?? 0
        let j = junk ?? 0
        let t = trash ?? 0
        switch mode {
        case .rules: return r
        case .junk: return j
        case .trash: return t
        case .all: return r + j + t
        }
    }
}

public struct Detail: Equatable {
    public var section: String
    public var account: String
    public var mailbox: String
    public var count: Int

    public init(section: String, account: String, mailbox: String, count: Int) {
        self.section = section
        self.account = account
        self.mailbox = mailbox
        self.count = count
    }
}

public enum Report {
    private static let countPattern = try! NSRegularExpression(
        pattern: #"^(Rules|Junk|Trash): would erase (\d+) messages"#
    )
    private static let detailPattern = try! NSRegularExpression(
        pattern: #"^(.+?)/(.+?): (\d+)$"#
    )

    public static func parseCounts(_ text: String) -> Counts {
        var rules = 0, junk = 0, trash = 0
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let m = match(countPattern, in: line) else { continue }
            let n = Int(group(m, 2, in: line)) ?? 0
            switch group(m, 1, in: line) {
            case "Rules": rules = n
            case "Junk": junk = n
            case "Trash": trash = n
            default: break
            }
        }
        return Counts(rules: rules, junk: junk, trash: trash)
    }

    public static func parseDetails(_ text: String) -> [Detail] {
        var out: [Detail] = []
        var section: String?
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let original = String(raw)
            let line = original.trimmingCharacters(in: .whitespaces)
            if let m = match(countPattern, in: line) {
                section = group(m, 1, in: line)
                continue
            }
            guard let section, original.hasPrefix("  "), let m = match(detailPattern, in: line) else {
                continue
            }
            out.append(Detail(
                section: section,
                account: group(m, 1, in: line),
                mailbox: group(m, 2, in: line),
                count: Int(group(m, 3, in: line)) ?? 0
            ))
        }
        return out
    }

    private static func match(_ regex: NSRegularExpression, in line: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line))
    }

    private static func group(_ match: NSTextCheckingResult, _ i: Int, in line: String) -> String {
        guard let range = Range(match.range(at: i), in: line) else { return "" }
        return String(line[range])
    }
}

public struct RulesStore {
    public var url: URL

    public static let header = """
    # Mail cleanup rules: one per line, case-insensitive contains match on inbox mail.
    #   from:someone@example.com
    #   subject:Weekly Digest

    """

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/mail-cleanup/rules.txt")
    }

    public init(url: URL) {
        self.url = url
    }

    public func load() -> [String] {
        guard let body = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return body.split(separator: "\n", omittingEmptySubsequences: false).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            if line.hasPrefix("from:") || line.hasPrefix("subject:") || line.hasPrefix("keep:") {
                return line
            }
            return nil
        }
    }

    public func add(kind: String, text: String) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var body = ""
        if FileManager.default.fileExists(atPath: url.path) {
            body = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        } else {
            body = Self.header
        }
        if !body.isEmpty && !body.hasSuffix("\n") {
            body += "\n"
        }
        body += "\(kind):\(text)\n"
        try? body.write(to: url, atomically: true, encoding: .utf8)
    }

    public func remove(_ rule: String) {
        guard FileManager.default.fileExists(atPath: url.path),
              let body = try? String(contentsOf: url, encoding: .utf8) else { return }
        let kept = body.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { $0.trimmingCharacters(in: .whitespaces) != rule }
        let out = kept.isEmpty ? "" : kept.joined(separator: "\n") + "\n"
        try? out.write(to: url, atomically: true, encoding: .utf8)
    }
}

public struct SenderTally: Equatable {
    public var address: String
    public var count: Int

    public init(address: String, count: Int) {
        self.address = address
        self.count = count
    }
}

public enum Senders {
    public static func address(from sender: String) -> String {
        if let start = sender.firstIndex(of: "<"),
           let end = sender[start...].firstIndex(of: ">"),
           start < end {
            let inner = sender[sender.index(after: start)..<end]
            return inner.trimmingCharacters(in: .whitespaces).lowercased()
        }
        return sender.trimmingCharacters(in: .whitespaces).lowercased()
    }

    public static func top(_ text: String, limit: Int = 12) -> [SenderTally] {
        var tally: [String: Int] = [:]
        var order: [String] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let addr = address(from: line)
            if tally[addr] == nil {
                order.append(addr)
            }
            tally[addr, default: 0] += 1
        }
        return order
            .map { SenderTally(address: $0, count: tally[$0] ?? 0) }
            .sorted { $0.count == $1.count ? false : $0.count > $1.count }
            .prefix(limit)
            .map { $0 }
    }
}

public enum LaunchIntent: Equatable {
    case menubar
    case help
    case oneshot(args: [String])

    public static func parse(arguments: [String], envArgs: String?) -> LaunchIntent {
        let argv = arguments.filter { !$0.isEmpty }
        if argv.contains("-h") || argv.contains("--help") {
            return .help
        }
        if !argv.isEmpty {
            return .oneshot(args: argv)
        }
        let env = (envArgs ?? "")
            .split(separator: " ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if env.contains("-h") || env.contains("--help") {
            return .help
        }
        if !env.isEmpty {
            return .oneshot(args: env)
        }
        return .menubar
    }
}
