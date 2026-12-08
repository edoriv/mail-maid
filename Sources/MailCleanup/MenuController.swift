import AppKit
import MailCleanupCore

final class MenuController: NSObject {
    static let shared = MenuController()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private var ruleNames: [String] = []
    private var selected: String?
    private var preview: (days: String, destination: String, count: Int, samples: [String])?
    private var schedule: ScheduledMove?
    private var busy = false
    private var status = "Choose Load Mail Rules to begin"
    private let key = "scheduledMoveV1"

    func start() {
        item.button?.image = NSImage(systemSymbolName: "envelope", accessibilityDescription: "Mail Maid")
        item.button?.image?.isTemplate = true
        if item.button?.image == nil { item.button?.title = "Mail Maid" }
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(ScheduledMove.self, from: data), saved.valid {
            schedule = saved
            armTimer()
        }
        render()
    }

    private func render() {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Mail Maid · Move only", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: status, action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        add(menu, "Load Mail Rules", #selector(loadRules), enabled: !busy)
        if !ruleNames.isEmpty {
            let parent = NSMenuItem(title: "Select Native Rule", action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            for name in ruleNames {
                let child = NSMenuItem(title: name, action: #selector(selectRule(_:)), keyEquivalent: "")
                child.target = self
                child.representedObject = name
                child.state = selected == name ? .on : .off
                child.isEnabled = !busy
                    submenu.autoenablesItems = false
                submenu.addItem(child)
            }
            parent.submenu = submenu
            menu.addItem(parent)
        }
        if let selected {
            menu.addItem(NSMenuItem(title: "Selected: \(selected)", action: nil, keyEquivalent: ""))
            add(menu, "Preview Selected Rule", #selector(previewNow), enabled: !busy)
        }
        if let p = preview {
            menu.addItem(NSMenuItem(title: "\(p.count) match · older than \(p.days) days → \(p.destination)", action: nil, keyEquivalent: ""))
            add(menu, "Move Matching Messages Now…", #selector(moveNow), enabled: !busy && p.count > 0 && p.count <= 100)
            if schedule == nil {
                let parent = NSMenuItem(title: "Schedule Selected Rule…", action: nil, keyEquivalent: "")
                let submenu = NSMenu()
                for (title, seconds) in [("Hourly", 3600), ("Every 6 hours", 21600), ("Daily", 86400), ("Weekly", 604800)] {
                    let child = NSMenuItem(title: title, action: #selector(enableSchedule(_:)), keyEquivalent: "")
                    child.target = self
                    child.representedObject = seconds
                    child.isEnabled = !busy && p.count <= 100
                        submenu.autoenablesItems = false
                submenu.addItem(child)
                }
                parent.submenu = submenu
                menu.addItem(parent)
            }
        }
        menu.addItem(.separator())
        if let schedule {
            menu.addItem(NSMenuItem(title: "Scheduled: \(schedule.rule)", action: nil, keyEquivalent: ""))
            menu.addItem(NSMenuItem(title: "Next: \(schedule.nextDue.formatted(date: .abbreviated, time: .shortened))", action: nil, keyEquivalent: ""))
            add(menu, "Pause Schedule", #selector(pause), enabled: !busy)
        } else {
            menu.addItem(NSMenuItem(title: "No active schedule", action: nil, keyEquivalent: ""))
        }
        add(menu, "Open Activity Log", #selector(openLog), enabled: true)
        add(menu, "Quit Mail Maid", #selector(quit), enabled: !busy)
        menu.autoenablesItems = false
        item.menu = menu
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, enabled: Bool) {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        entry.isEnabled = enabled
        menu.addItem(entry)
    }

    // NSAppleScript is main-thread-only. Defer until the menu has closed.
    // This never activates Mail, and scheduled jobs never display alerts.
    private func perform(_ work: @escaping () throws -> NSAppleEventDescriptor,
                         completion: @escaping (NSAppleEventDescriptor) -> Void,
                         onFailure: (() -> Void)? = nil) {
        guard !busy else { return }
        busy = true
        render()
        DispatchQueue.main.async {
            let result = Result { try work() }
            do {
                self.busy = false
                switch result {
                case .success(let value): completion(value)
                case .failure(let error):
                    self.status = error.localizedDescription
                    Engine.log("Operation stopped: \(error.localizedDescription)")
                    onFailure?()
                }
                self.render()
            }
        }
    }

    @objc private func loadRules() {
        preview = nil
        selected = nil
        status = "Loading native rules…"
        perform({ try Engine.run(mode: "list") }) { result in
            self.ruleNames = result.atIndex(2)?.strings ?? []
            self.status = "\(self.ruleNames.count) native rules available"
        }
    }

    @objc private func selectRule(_ sender: NSMenuItem) {
        guard !busy else { return }
        selected = sender.representedObject as? String
        preview = nil
        status = "Preview required"
        render()
    }

    @objc private func previewNow() {
        guard let rule = selected else { return }
        preview = nil
        status = "Previewing…"
        perform({ try Engine.run(mode: "preview", rule: rule) }) { result in
            guard result.text(1) == "ok", let count = Int(result.text(4)), count >= 0 else {
                self.status = "Unexpected preview result"; return
            }
            let samples = result.atIndex(5)?.strings ?? []
            self.preview = (result.text(2), result.text(3), count, samples)
            self.status = "Preview complete: \(count) matches"
            let details = samples.isEmpty ? "" : "\n\nSample subjects:\n" + samples.joined(separator: "\n")
            _ = self.confirm(title: "Rule preview", body: "\(count) messages older than \(result.text(2)) days would move to \(result.text(3)). No changes made." + details, ok: "Done")
        }
    }

    private func confirm(title: String, body: String, ok: String) -> Bool {
        busy = true
        defer { busy = false; render() }
        return Alerts.confirm(title: title, body: body, ok: ok)
    }

    @objc private func moveNow() {
        guard let rule = selected, let p = preview, p.count > 0, p.count <= 100 else { return }
        guard confirm(title: "Move matching messages?", body: "Recheck the rule and move up to 100 current matches into \(p.destination). Mail Maid will never delete a message.", ok: "Move") else { return }
        preview = nil
        execute(rule: rule, days: p.days, destination: p.destination, scheduled: false)
    }

    @objc private func enableSchedule(_ sender: NSMenuItem) {
        guard !busy, schedule == nil, let rule = selected, let p = preview,
              let seconds = sender.representedObject as? Int, p.count <= 100 else { return }
        let interval = TimeInterval(seconds)
        guard confirm(title: "Enable scheduled moves?", body: "While Mail Maid is running, \(rule) will be evaluated \(sender.title.lowercased()). It may move up to 100 messages per run into \(p.destination). Closed Mail is skipped. Changes to the rule stop the schedule. No deletion.", ok: "Enable Schedule") else { return }
        let saved = ScheduledMove(rule: rule, days: p.days, destination: p.destination, interval: interval, nextDue: Date().addingTimeInterval(interval))
        guard saved.valid else { return }
        schedule = saved
        save()
        armTimer()
        status = "Schedule enabled"
        render()
    }

    private func execute(rule: String, days: String, destination: String, scheduled: Bool) {
        status = "Checking rule and moving…"
        perform({ try Engine.run(mode: "move", rule: rule, days: days, destination: destination) }) { result in
            self.status = "Moved \(result.text(2)) of \(result.text(3)) matches"
            if result.text(1) != "ok" {
                self.status = "Partial move: \(result.text(2)) of \(result.text(3)); stopped"
                if scheduled { self.stopSchedule() }
            }
            Engine.log(self.status)
        } onFailure: {
            if scheduled { self.stopSchedule() }
        }
    }

    private func save() {
        if let schedule, let data = try? JSONEncoder().encode(schedule) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func armTimer() {
        timer?.invalidate()
        guard let schedule else { return }
        timer = Timer(fire: max(schedule.nextDue, Date().addingTimeInterval(1)), interval: 0, repeats: false) { [weak self] _ in
            self?.scheduledRun()
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    private func scheduledRun() {
        guard var current = schedule else { return }
        current.advance(after: Date())
        schedule = current
        save()
        armTimer()
        guard !busy else { Engine.log("Scheduled run skipped: busy"); return }
        guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == "com.apple.mail" }) else {
            status = "Scheduled run skipped: Mail is closed"
            Engine.log(status)
            render()
            return
        }
        execute(rule: current.rule, days: current.days, destination: current.destination, scheduled: true)
    }

    private func stopSchedule() {
        timer?.invalidate()
        timer = nil
        schedule = nil
        save()
    }

    @objc private func pause() {
        stopSchedule()
        status = "Schedule paused"
        render()
    }

    @objc private func openLog() {
        if !FileManager.default.fileExists(atPath: Engine.logURL.path) { Engine.log("Activity log opened") }
        NSWorkspace.shared.open(Engine.logURL)
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
