import AppKit
import SwiftUI
import MailCleanupCore

final class MenuController: NSObject, ObservableObject {
    static let shared = MenuController()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private var window: NSWindow?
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
        item.menu = nil
        item.button?.target = self
        item.button?.action = #selector(showWindow)
        render()
        showWindow()
    }

    private func render() {
        item.button?.toolTip = schedule == nil ? "Mail Maid · Paused" : "Mail Maid · Scheduled"
    }

    @objc private func showWindow() {
        if window == nil {
            let newWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 780, height: 540),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false
            )
            newWindow.title = "Mail Maid — Rule Scheduler"
            newWindow.isReleasedWhenClosed = false
            newWindow.contentViewController = NSHostingController(rootView: MaidPanel(controller: self))
            newWindow.setContentSize(NSSize(width: 780, height: 540))
            newWindow.contentMinSize = NSSize(width: 680, height: 460)
            newWindow.center()
            window = newWindow
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if !hasLoaded && !busy { loadRules() }
    }

    // NSAppleScript is main-thread-only. Defer to the next run-loop turn.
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
        defer {
            busy = false
            render()
            window?.makeKeyAndOrderFront(nil)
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

    private var ruleList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Mail rules", systemImage: "tray.2")
                    .font(.headline)
                Spacer()
                Button(action: controller.loadRules) {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Reload Mail rules")
                .accessibilityLabel("Reload Mail rules")
                .disabled(controller.busy)
            }
            if controller.ruleNames.isEmpty {
                Text(controller.busy ? "Loading…" : "No rules loaded")
                    .font(.callout).foregroundColor(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(controller.ruleNames.indices, id: \.self) { index in
                            let name = controller.ruleNames[index]
                            let isSelected = controller.selected == name
                            Button(action: { controller.selectRule(name) }) {
                                HStack(spacing: 8) {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "doc.text")
                                        .foregroundColor(isSelected ? .accentColor : .secondary)
                                        .frame(width: 16)
                                    Text(name).lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if controller.schedule?.rule == name {
                                        Image(systemName: "clock.badge.checkmark")
                                            .foregroundColor(.green)
                                            .help("Scheduled")
                                    }
                                }
                                .padding(8)
                                .contentShape(Rectangle())
                                .background(RoundedRectangle(cornerRadius: 6)
                                    .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear))
                            }
                            .buttonStyle(.plain)
                            .disabled(controller.busy)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 260)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color.secondary.opacity(0.06))
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(controller.selected ?? "Select a rule")
                .font(.title2.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)

            if let p = controller.preview {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(p.count)").font(.largeTitle.weight(.semibold))
                            Text("Matching messages").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button(action: controller.previewNow) {
                            Image(systemName: "arrow.clockwise")
                        }
                        .help("Refresh preview")
                        .accessibilityLabel("Refresh preview")
                        .disabled(controller.busy)
                    }
                    Divider()
                    Label("Older than \(p.days) days", systemImage: "clock")
                    Label("Move to \(p.destination)", systemImage: "folder")
                    if !p.samples.isEmpty {
                        DisclosureGroup("Sample messages", isExpanded: $controller.showSamples) {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(p.samples.indices, id: \.self) { index in
                                    Text(p.samples[index])
                                        .font(.caption)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(.top, 5)
                        }
                    }
                    if p.count > 100 {
                        Label("Over 100 matches — move blocked", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundColor(.orange)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.09)))

                if controller.schedule == nil {
                    Label("Run automatically", systemImage: "calendar.badge.clock")
                        .font(.headline)
                    Picker("Frequency", selection: $controller.interval) {
                        Text("Hourly").tag(3600)
                        Text("6 hours").tag(21600)
                        Text("Daily").tag(86400)
                        Text("Weekly").tag(604800)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .disabled(controller.busy)
                    Button(action: controller.enableSchedule) {
                        Label("Enable schedule", systemImage: "clock.badge.checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(controller.busy || p.count > 100)
                }

                Button(action: controller.moveNow) {
                    Label("Move now…", systemImage: "arrow.right")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .disabled(controller.busy || p.count <= 0 || p.count > 100)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    if controller.busy { ProgressView().controlSize(.small) }
                    else { Image(systemName: "info.circle").foregroundColor(.secondary) }
                    Text(controller.status).font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if controller.selected != nil && !controller.busy {
                    Button("Preview again", action: controller.previewNow)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "envelope").font(.title)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mail Maid").font(.title2.weight(.semibold))
                    Text("Rule Scheduler").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Label(controller.schedule == nil ? "Paused" : "Scheduled",
                      systemImage: controller.schedule == nil ? "pause.circle" : "checkmark.circle.fill")
                    .foregroundColor(controller.schedule == nil ? .secondary : .green)
            }
            .padding(16)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                ruleList
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        detail
                        if let schedule = controller.schedule {
                            Divider()
                            HStack(alignment: .top) {
                                Image(systemName: "clock.badge.checkmark")
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(schedule.rule).font(.headline)
                                    Text(Self.frequencies.first { $0.1 == Int(schedule.interval) }?.0 ?? "Scheduled")
                                        .font(.caption).foregroundColor(.secondary)
                                    Text("Next: \(schedule.nextDue.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                Button("Pause", action: controller.pause).disabled(controller.busy)
                            }
                        }
                    }
                    .padding(20)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                Label("Move only", systemImage: "shield.checkered")
                    .foregroundColor(.secondary)
                Spacer()
                Button(action: controller.openLog) {
                    Label("Activity", systemImage: "list.bullet.rectangle")
                }
                Button(action: controller.quit) {
                    Label("Quit", systemImage: "power")
                }
                .disabled(controller.busy)
            }
            .font(.caption)
            .padding(12)
        }
        .frame(minWidth: 680, minHeight: 460)
    }
}
