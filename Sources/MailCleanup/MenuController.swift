import AppKit
import SwiftUI
import MailCleanupCore

final class MenuController: NSObject, ObservableObject {
    static let shared = MenuController()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private let popover = NSPopover()
    @Published fileprivate var ruleNames: [String] = []
    @Published fileprivate var selected: String?
    @Published fileprivate var preview: (days: String, destination: String, count: Int, samples: [String])?
    @Published fileprivate var schedule: ScheduledMove?
    @Published fileprivate var busy = false
    @Published fileprivate var status = "Choose a Mail rule"
    @Published fileprivate var interval = 86400
    @Published fileprivate var showSamples = false
    private var hasLoaded = false
    private let key = "scheduledMoveV1"

    func start() {
        item.button?.image = NSImage(systemSymbolName: "envelope", accessibilityDescription: "Mail Maid")
        item.button?.image?.isTemplate = true
        if item.button?.image == nil { item.button?.title = "Mail Maid" }
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(ScheduledMove.self, from: data), saved.valid {
            schedule = saved
            interval = Int(saved.interval)
            armTimer()
        }
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: MaidPanel(controller: self))
        render()
    }

    private func render() {
        item.button?.toolTip = schedule == nil ? "Mail Maid · Paused" : "Mail Maid · Scheduled"
    }

    @objc private func togglePanel() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = item.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if !hasLoaded && !busy { loadRules() }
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

    fileprivate func loadRules() {
        guard !busy else { return }
        let previous = selected
        showSamples = false
        preview = nil
        selected = nil
        status = "Loading native rules…"
        perform({ try Engine.run(mode: "list") }) { result in
            self.ruleNames = result.atIndex(2)?.strings ?? []
            self.hasLoaded = true
            self.status = self.ruleNames.isEmpty ? "No Mail rules found" : "Choose a Mail rule"
            if let previous, self.ruleNames.contains(previous) {
                self.selectRule(previous)
            }
        }
    }

    fileprivate func selectRule(_ name: String?) {
        guard !busy else { return }
        selected = name
        showSamples = false
        preview = nil
        status = "Choose a Mail rule"
        if name != nil { previewNow() }
    }

    fileprivate func previewNow() {
        guard !busy, let rule = selected else { return }
        preview = nil
        status = "Previewing…"
        perform({ try Engine.run(mode: "preview", rule: rule) }) { result in
            guard result.text(1) == "ok", let count = Int(result.text(4)), count >= 0 else {
                self.status = "Unexpected preview result"; return
            }
            let samples = result.atIndex(5)?.strings ?? []
            self.preview = (result.text(2), result.text(3), count, samples)
            self.status = "Preview complete: \(count) matches"
        }
    }

    private func confirm(title: String, body: String, ok: String) -> Bool {
        busy = true
        // Keep the existing confirmation and show the panel again when dismissed.
        popover.performClose(nil)
        defer {
            busy = false
            render()
            if let button = item.button {
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            }
        }
        return Alerts.confirm(title: title, body: body, ok: ok)
    }

    fileprivate func moveNow() {
        guard !busy, let rule = selected, let p = preview, p.count > 0, p.count <= 100 else { return }
        guard confirm(title: "Move matching messages?", body: "Move current matches (up to 100) to \(p.destination)?", ok: "Move") else { return }
        preview = nil
        execute(rule: rule, days: p.days, destination: p.destination, scheduled: false)
    }

    fileprivate func enableSchedule() {
        guard !busy, schedule == nil, let rule = selected, let p = preview,
              p.count <= 100 else { return }
        let interval = TimeInterval(self.interval)
        let frequency = MaidPanel.frequencies.first { $0.1 == self.interval }?.0 ?? "Daily"
        guard confirm(title: "Enable scheduled moves?", body: "\(frequency): move up to 100 matching messages to \(p.destination). Mail must be open; changed rules pause the schedule.", ok: "Enable Schedule") else { return }
        let saved = ScheduledMove(rule: rule, days: p.days, destination: p.destination, interval: interval, nextDue: Date().addingTimeInterval(interval))
        guard saved.valid else { return }
        schedule = saved
        save()
        armTimer()
        status = "Schedule enabled"
        render()
    }

    private func execute(rule: String, days: String, destination: String, scheduled: Bool) {
        preview = nil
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

    fileprivate func pause() {
        stopSchedule()
        status = "Schedule paused"
        render()
    }

    fileprivate func openLog() {
        if !FileManager.default.fileExists(atPath: Engine.logURL.path) { Engine.log("Activity log opened") }
        NSWorkspace.shared.open(Engine.logURL)
    }
    fileprivate func quit() { NSApp.terminate(nil) }
}

private struct MaidPanel: View {
    @ObservedObject var controller: MenuController
    static let frequencies: [(String, Int)] = [
        ("Hourly", 3600), ("Every 6 hours", 21600), ("Daily", 86400), ("Weekly", 604800)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "envelope")
                    .font(.title2)
                Text("Mail Maid").font(.headline)
                Spacer()
                Label(controller.schedule == nil ? "Paused" : "Active",
                      systemImage: controller.schedule == nil ? "pause.circle" : "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundColor(controller.schedule == nil ? Color.secondary : Color.green)
            }

            Divider()

            HStack(spacing: 8) {
                Image(systemName: "tray.2").frame(width: 20)
                Picker("Rule", selection: Binding(
                    get: { controller.selected },
                    set: { controller.selectRule($0) }
                )) {
                    Text("Choose a Mail rule…").tag(String?.none)
                    ForEach(controller.ruleNames.indices, id: \.self) { index in
                        let name = controller.ruleNames[index]
                        Text(name).tag(Optional(name))
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .disabled(controller.busy || controller.ruleNames.isEmpty)
                Button(action: controller.loadRules) {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Reload Mail rules")
                .accessibilityLabel("Reload Mail rules")
                .disabled(controller.busy)
            }

            if let p = controller.preview {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .top) {
                        Label("\(p.count) matching", systemImage: "eye")
                            .font(.headline)
                        Spacer()
                        Button(action: controller.previewNow) {
                            Image(systemName: "arrow.clockwise")
                        }
                        .help("Refresh preview")
                        .accessibilityLabel("Refresh preview")
                        .disabled(controller.busy)
                    }
                    Label("Older than \(p.days) days", systemImage: "clock")
                    Label("To: \(p.destination)", systemImage: "folder")
                    Text("No messages moved yet").font(.caption).foregroundColor(.secondary)
                    if !p.samples.isEmpty {
                        DisclosureGroup("Sample messages", isExpanded: $controller.showSamples) {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 5) {
                                    ForEach(p.samples.indices, id: \.self) { index in
                                        Text(p.samples[index]).lineLimit(2)
                                            .font(.caption)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                            .frame(maxHeight: 100)
                        }
                    }
                    if p.count > 100 {
                        Label("Over 100 matches — move blocked", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundColor(.orange)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.10)))

                if controller.schedule == nil {
                    HStack {
                        Image(systemName: "calendar.badge.clock").frame(width: 20)
                        Picker("Frequency", selection: $controller.interval) {
                            ForEach(Self.frequencies.indices, id: \.self) { index in
                                let frequency = Self.frequencies[index]
                                Text(frequency.0).tag(frequency.1)
                            }
                        }
                        .labelsHidden()
                        .disabled(controller.busy)
                        Button("Schedule", action: controller.enableSchedule)
                            .buttonStyle(.borderedProminent)
                            .disabled(controller.busy || p.count > 100)
                    }
                }
                Button(action: controller.moveNow) {
                    Label("Move now…", systemImage: "arrow.right")
                        .frame(maxWidth: .infinity)
                }
                .disabled(controller.busy || p.count <= 0 || p.count > 100)
            } else {
                HStack(spacing: 8) {
                    if controller.busy { ProgressView().controlSize(.small) }
                    else { Image(systemName: "info.circle").foregroundColor(.secondary) }
                    Text(controller.status).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if controller.selected != nil, !controller.busy {
                    Button("Preview again", action: controller.previewNow)
                }
            }

            if let schedule = controller.schedule {
                Divider()
                HStack(alignment: .top) {
                    Image(systemName: "clock.badge.checkmark")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(schedule.rule).font(.subheadline).lineLimit(2)
                        Text(Self.frequencies.first { $0.1 == Int(schedule.interval) }?.0 ?? "Scheduled")
                            .font(.caption).foregroundColor(.secondary)
                        Text("Next: \(schedule.nextDue.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Pause", action: controller.pause)
                        .disabled(controller.busy)
                }
            }

            if controller.preview != nil && !controller.status.hasPrefix("Preview complete") {
                Text(controller.status).font(.caption).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            HStack {
                Label("Move only", systemImage: "shield.checkered")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Button(action: controller.openLog) { Image(systemName: "list.bullet.rectangle") }
                    .help("Activity log").accessibilityLabel("Activity log")
                Button(action: controller.quit) { Image(systemName: "power") }
                    .help("Quit").accessibilityLabel("Quit Mail Maid")
                    .disabled(controller.busy)
            }
        }
        .padding(16)
        .frame(width: 360)
    }
}
