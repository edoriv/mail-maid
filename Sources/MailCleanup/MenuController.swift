import AppKit
import MailCleanupCore

/// Native status item. Rebuilds the menu from MenuStore on every change.
final class MenuController: NSObject {
    static let shared = MenuController()

    private var statusItem: NSStatusItem?
    private let store = MenuStore()
    private var refreshTimer: Timer?

    private override init() {
        super.init()
    }

    func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "envelope", accessibilityDescription: "Mail Cleanup")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeft
        }
        statusItem = item
        store.onChange = { [weak self] in
            self?.render()
        }
        render()
        store.refresh()

        let timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            self?.store.refreshIfIdle()
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func render() {
        guard let statusItem else { return }
        if let button = statusItem.button {
            if let counts = store.counts {
                button.title = counts.total == 0 ? "" : "\(counts.total)"
            } else {
                button.title = ""
            }
        }
        statusItem.menu = buildMenu()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(info(store.statusText))
        menu.addItem(accountsMenu())
        menu.addItem(.separator())
        menu.addItem(sendersMenu())
        menu.addItem(.separator())
        menu.addItem(action(
            "Clear Matched",
            symbol: "line.3.horizontal.decrease.circle",
            tip: "Move inbox messages that match your rules to the Trash.",
            #selector(clearMatched)
        ))
        menu.addItem(action(
            "Clear Junk",
            symbol: "xmark.bin",
            tip: "Move everything in Junk/Spam in every account to the Trash.",
            #selector(clearJunk)
        ))
        menu.addItem(action(
            "Clear Deleted",
            symbol: "trash",
            tip: "Permanently empty the Trash in every account. Needs Accessibility.",
            #selector(clearDeleted)
        ))
        menu.addItem(action(
            "Clear All",
            symbol: "trash.fill",
            tip: "Rules, then Junk, then Deleted, in one pass.",
            #selector(clearAll)
        ))
        menu.addItem(.separator())
        menu.addItem(rulesMenu())
        menu.addItem(.separator())
        menu.addItem(action("Refresh Counts", symbol: "arrow.clockwise", tip: nil, #selector(refreshNow)))
        menu.addItem(action("Open Log", symbol: "doc.text", tip: nil, #selector(openLog)))
        menu.addItem(.separator())
        menu.addItem(action("Quit", symbol: nil, tip: nil, #selector(quit)))
        return menu
    }

    private func accountsMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "By Account", action: nil, keyEquivalent: "")
        item.toolTip = "Junk, Deleted and Matched counts per account."
        item.image = symbol("at")
        let sub = NSMenu()
        var per: [String: (junk: Int, trash: Int, rules: Int)] = [:]
        for detail in store.details {
            var row = per[detail.account] ?? (0, 0, 0)
            switch detail.section {
            case "Junk": row.junk += detail.count
            case "Trash": row.trash += detail.count
            case "Rules": row.rules += detail.count
            default: break
            }
            per[detail.account] = row
        }
        if per.isEmpty {
            sub.addItem(info(store.counts == nil ? "Checking…" : "Nothing to clean"))
        } else {
            for account in per.keys.sorted() {
                let c = per[account]!
                sub.addItem(info("\(account): junk \(c.junk) · deleted \(c.trash) · matched \(c.rules)"))
            }
        }
        item.submenu = sub
        return item
    }

    private func sendersMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "Top Senders", action: nil, keyEquivalent: "")
        item.toolTip = "Most frequent senders in your inboxes. Click one to add a from: rule for it."
        item.image = symbol("person.2")
        let sub = NSMenu()
        if store.senders.isEmpty {
            sub.addItem(info(store.counts == nil ? "Checking…" : "No inbox mail found"))
        } else {
            let rules = Set(store.rules.load())
            for sender in store.senders {
                let rule = "from:\(sender.address)"
                let padded = String(format: "%5d  %@", sender.count, sender.address)
                if rules.contains(rule) {
                    let row = info("\(padded)  (rule exists)")
                    row.toolTip = "A from: rule for this address is already active."
                    sub.addItem(row)
                } else if rules.contains("keep:\(sender.address)") {
                    let row = info("\(padded)  (kept)")
                    row.toolTip = "This address is on your keep list."
                    sub.addItem(row)
                } else {
                    let row = action(
                        padded,
                        symbol: nil,
                        tip: "Add a rule to trash inbox mail from \(sender.address).",
                        #selector(addTopSender(_:))
                    )
                    row.representedObject = sender.address
                    sub.addItem(row)
                }
            }
        }
        item.submenu = sub
        return item
    }

    private func rulesMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "Rules", action: nil, keyEquivalent: "")
        item.image = symbol("list.bullet")
        let sub = NSMenu()
        sub.addItem(action(
            "Add Sender Rule…",
            symbol: "person.badge.plus",
            tip: "Trash inbox mail whose sender (name or address) contains the text.\nCase-insensitive, partial match. Add ' older:30d' to only trash mail older than 30 days.\nExamples: news@example.com, @marketing.example.net, Acme Sales older:14d",
            #selector(addSenderRule)
        ))
        sub.addItem(action(
            "Add Subject Rule…",
            symbol: "text.badge.plus",
            tip: "Trash inbox mail whose subject contains the text.\nCase-insensitive, partial match. Add ' older:30d' to only trash mail older than 30 days.\nExamples: Weekly Digest, your invoice, [Newsletter] older:7d",
            #selector(addSubjectRule)
        ))
        sub.addItem(action(
            "Add Keep Rule…",
            symbol: "checkmark.shield",
            tip: "Never trash mail whose sender contains the text, even if another rule matches.\nExamples: boss@work.com, @mycompany.com",
            #selector(addKeepRule)
        ))
        sub.addItem(action(
            "Edit Rules File",
            symbol: "pencil",
            tip: "Open \(store.rules.url.path) in your editor.\nOne rule per line: from:<text>, subject:<text> or keep:<text>, optionally followed by\n' older:30d'. Lines starting with # are comments.",
            #selector(openRules)
        ))
        let rules = store.rules.load()
        if !rules.isEmpty {
            sub.addItem(.separator())
            for rule in rules {
                let tip = rule.hasPrefix("keep:")
                    ? "Safelist: never trashed by a rule. Click to remove."
                    : "Click to remove this rule."
                let row = action(rule, symbol: nil, tip: tip, #selector(removeRule(_:)))
                row.representedObject = rule
                sub.addItem(row)
            }
        }
        item.submenu = sub
        return item
    }

    // MARK: - actions

    @objc private func clearMatched() { store.erase(mode: .rules, label: "Matched mail") }
    @objc private func clearJunk() { store.erase(mode: .junk, label: "Junk") }
    @objc private func clearDeleted() { store.erase(mode: .trash, label: "Deleted mail") }
    @objc private func clearAll() { store.erase(mode: .all, label: "Matched, junk and deleted mail") }
    @objc private func refreshNow() { store.refresh() }
    @objc private func openLog() { store.openLog() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func addSenderRule() {
        store.promptRule(
            kind: "from",
            title: "Trash inbox mail whose sender contains:",
            message: "Name or address, partial match, case-insensitive.\nAppend  older:30d  to limit it to older mail.",
            placeholder: "news@example.com"
        )
    }

    @objc private func addSubjectRule() {
        store.promptRule(
            kind: "subject",
            title: "Trash inbox mail whose subject contains:",
            message: "Partial match, case-insensitive.\nAppend  older:30d  to limit it to older mail.",
            placeholder: "Weekly Digest"
        )
    }

    @objc private func addKeepRule() {
        store.promptRule(
            kind: "keep",
            title: "Never trash mail whose sender contains:",
            message: "Overrides every other rule. Partial match, case-insensitive.",
            placeholder: "boss@work.com"
        )
    }

    @objc private func openRules() { store.openRules() }

    @objc private func addTopSender(_ sender: NSMenuItem) {
        guard let address = sender.representedObject as? String else { return }
        store.previewAndAdd(kind: "from", text: address)
    }

    @objc private func removeRule(_ sender: NSMenuItem) {
        guard let rule = sender.representedObject as? String else { return }
        store.removeRule(rule)
    }

    // MARK: - menu helpers

    private func symbol(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    private func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func action(_ title: String, symbol name: String?, tip: String?, _ sel: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        item.target = self
        item.toolTip = tip
        if let name {
            item.image = symbol(name)
        }
        return item
    }
}

final class MenuStore {
    var busy = false
    var counts: Counts?
    var details: [Detail] = []
    var senders: [SenderTally] = []
    var statusText = "Checking…"
    var onChange: (() -> Void)?

    let rules = RulesStore(url: RulesStore.defaultURL)

    func refreshIfIdle() {
        if !busy { refresh() }
    }

    func refresh() {
        guard !busy else { return }
        statusText = "Checking…"
        onChange?()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let report = Engine.run(args: ["--all", "--dry-run"])
            let dump = Engine.run(args: ["--senders"])
            DispatchQueue.main.async {
                self.apply(report: report, sendersDump: dump)
            }
        }
    }

    func erase(mode: Counts.Mode, label: String) {
        guard !busy else { return }
        busy = true
        statusText = "Erasing \(label.lowercased())…"
        onChange?()
        let cached = counts
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let beforeCounts: Counts
            if let cached {
                beforeCounts = cached
            } else if let text = Engine.run(args: ["--all", "--dry-run"]) {
                beforeCounts = Report.parseCounts(text)
            } else {
                beforeCounts = Counts(rules: 0, junk: 0, trash: 0)
            }
            let before = Counts.measure(
                mode: mode, rules: beforeCounts.rules, junk: beforeCounts.junk, trash: beforeCounts.trash
            )
            let result = Engine.run(args: [mode.rawValue, "--quiet"])
            let failed = result == nil
            let report = Engine.run(args: ["--all", "--dry-run"])
            let dump = Engine.run(args: ["--senders"])
            DispatchQueue.main.async {
                self.busy = false
                self.apply(report: report, sendersDump: dump)
                self.finishErase(mode: mode, label: label, before: before, failed: failed)
            }
        }
    }

    func promptRule(kind: String, title: String, message: String, placeholder: String) {
        guard let text = Alerts.prompt(title: title, message: message, placeholder: placeholder) else {
            return
        }
        previewAndAdd(kind: kind, text: text)
    }

    func previewAndAdd(kind: String, text: String) {
        let rule = "\(kind):\(text)"
        if kind == "keep" {
            confirmRule(rule, matchCount: nil)
            return
        }
        statusText = "Previewing rule…"
        onChange?()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let report = Engine.run(
                args: ["--rules", "--dry-run"],
                extraEnv: ["MAIL_CLEANUP_RULES_OVERRIDE": rule]
            )
            let n = report.map { Report.parseCounts($0).rules }
            DispatchQueue.main.async {
                self?.confirmRule(rule, matchCount: n)
            }
        }
    }

    func removeRule(_ rule: String) {
        guard Alerts.confirm(title: rule, body: "Remove this rule?", ok: "Remove") else { return }
        rules.remove(rule)
        refresh()
    }

    func openRules() {
        let dir = rules.url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: rules.url.path) {
            try? RulesStore.header.write(to: rules.url, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(rules.url)
    }

    func openLog() {
        let log = Engine.logURL
        try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: log.path) {
            FileManager.default.createFile(atPath: log.path, contents: nil)
        }
        NSWorkspace.shared.open(log)
    }

    private func apply(report: String?, sendersDump: String?) {
        if let report {
            counts = Report.parseCounts(report)
            details = Report.parseDetails(report)
            if let counts {
                statusText = "Junk: \(counts.junk) · Deleted: \(counts.trash) · Matched: \(counts.rules)"
            }
        } else {
            counts = nil
            details = []
            statusText = "Mail counts unavailable"
        }
        senders = sendersDump.map { Senders.top($0) } ?? []
        onChange?()
    }

    private func finishErase(mode: Counts.Mode, label: String, before: Int, failed: Bool) {
        if failed || counts == nil {
            Alerts.notify(subtitle: "\(label) failed", body: "See the log for details.")
            return
        }
        let after = Counts.measure(
            mode: mode, rules: counts?.rules, junk: counts?.junk, trash: counts?.trash
        )
        let removed = max(before - after, 0)
        if before > 0 && removed == 0 {
            Alerts.notify(
                subtitle: "\(label): nothing removed",
                body: "See the log. Emptying trash needs Accessibility for Mail Cleanup.app."
            )
            return
        }
        Alerts.notify(
            subtitle: "\(label) done",
            body: "Removed \(removed) message\(removed == 1 ? "" : "s")."
        )
    }

    private func confirmRule(_ rule: String, matchCount: Int?) {
        let body: String
        if rule.hasPrefix("keep:") {
            body = "Mail from this sender will never be trashed by a rule."
        } else if let matchCount {
            if matchCount == 0 {
                body = "Matches no inbox mail right now. It will apply to future mail."
            } else {
                body = "Matches \(matchCount) inbox message\(matchCount == 1 ? "" : "s") right now."
            }
        } else {
            body = "Could not count matches. Is Mail running?"
        }
        if Alerts.confirm(title: rule, body: body, ok: "Add Rule") {
            let parts = rule.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2 {
                rules.add(kind: String(parts[0]), text: String(parts[1]))
            }
        }
        refresh()
    }
}
