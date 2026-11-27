import AppKit
import Combine
import SwiftUI

/// One menu bar item per provider (or one combined item), each rotating through its frames.
@MainActor
final class StatusBarController: NSObject {
    private struct Frame: Equatable {
        let symbol: String
        let tag: String?
        let text: String
        let warn: Bool
    }

    private let store: UsageStore
    private let settings: AppSettings
    private var items: [String: NSStatusItem] = [:]
    private var trackers: [String: HoverTracker] = [:]
    private var paused: [String: Int] = [:]
    private var tick = 0
    private var rotateTimer: Timer?
    private var lastRotate = 0
    private var lastRefresh = 0
    private var bag = Set<AnyCancellable>()
    private let popover = NSPopover()
    private lazy var settingsWindow = SettingsWindowController(store: store, settings: settings)

    /// Right-to-left creation order so the bar reads Disk, Claude, ChatGPT, Gemini.
    private static let order = ["gemini", "chatgpt", "claude", "disk"]

    init(store: UsageStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
        super.init()

        let host = NSHostingController(rootView: OverviewView(store: store, settings: settings, openSettings: { [weak self] in
            self?.popover.performClose(nil)
            self?.settingsWindow.show()
        }))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .transient

        store.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.render() }
        }.store(in: &bag)
        settings.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.settingsChanged() }
        }.store(in: &bag)

        lastRotate = settings.rotateSeconds
        lastRefresh = settings.refreshMinutes
        startRotation()
        render()
    }

    private func settingsChanged() {
        if settings.rotateSeconds != lastRotate { lastRotate = settings.rotateSeconds; startRotation() }
        if settings.refreshMinutes != lastRefresh { lastRefresh = settings.refreshMinutes; store.scheduleTimers() }
        render()
    }

    private func startRotation() {
        rotateTimer?.invalidate()
        rotateTimer = Timer.scheduledTimer(withTimeInterval: Double(max(1, settings.rotateSeconds)), repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.tick += 1
                self.render()
            }
        }
    }

    // MARK: Frames

    private func diskFrames() -> [Frame] {
        guard let d = store.disk else { return [] }
        let warn = d.freePercent < Double(settings.diskWarnPercent)
        let symbol = "gauge.with.dots.needle.33percent"
        return [Frame(symbol: symbol, tag: nil, text: Format.percent(d.freePercent), warn: warn),
                Frame(symbol: symbol, tag: nil, text: Format.bytes(d.available), warn: warn)]
    }

    private func frames(for provider: Provider) -> [Frame] {
        let all = store.accounts(for: provider)
        let multi = all.count > 1
        var out: [Frame] = []
        for acc in all where settings.isShownInMenuBar(acc.id) {
            let tag = multi ? settings.label(for: acc.id) : nil
            if acc.windows.isEmpty {
                if case .notConnected = acc.status { continue }
                out.append(Frame(symbol: provider.symbol, tag: tag, text: "—", warn: true))
                continue
            }
            for w in acc.windows {
                out.append(Frame(symbol: provider.symbol, tag: tag, text: "\(w.label) \(Format.percent(w.remaining))",
                                 warn: w.remaining < Double(settings.limitWarnPercent)))
            }
        }
        return out
    }

    private func allFrames() -> [String: [Frame]] {
        var f: [String: [Frame]] = ["disk": diskFrames()]
        for p in Provider.allCases { f[p.rawValue] = frames(for: p) }
        return f
    }

    // MARK: Rendering

    private func render() {
        let byKey = allFrames()
        var wanted: [String: [Frame]] = [:]
        if settings.singleItem {
            let merged = ["disk", "claude", "chatgpt", "gemini"].flatMap { byKey[$0] ?? [] }
            if !merged.isEmpty { wanted["all"] = merged }
        } else {
            for (k, v) in byKey where !v.isEmpty { wanted[k] = v }
        }

        // macOS places each new item to the left of the existing ones, so whenever the set of
        // items changes, rebuild them all right-to-left to keep Disk, Claude, ChatGPT, Gemini.
        if Set(items.keys) != Set(wanted.keys) {
            for key in Array(items.keys) { removeItem(key) }
            for key in (Self.order + ["all"]) where wanted[key] != nil { addItem(key) }
        }

        for (key, frames) in wanted {
            guard let item = items[key], let button = item.button else { continue }
            let index = paused[key] ?? tick
            let f = frames[index % frames.count]
            button.image = image(f.symbol, warn: f.warn)
            button.imagePosition = .imageLeading
            button.attributedTitle = title(f)
            item.length = width(for: frames)
            button.toolTip = tooltip(for: key)
        }
    }

    private func addItem(_ key: String) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.setAccessibilityLabel(key == "disk" ? "Disk" : key == "all" ? "Disk & AI Usage" : Provider(rawValue: key)?.displayName)
            let tracker = HoverTracker { [weak self] inside in
                guard let self else { return }
                if inside { self.paused[key] = self.tick } else { self.paused[key] = nil }
            }
            button.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: tracker, userInfo: nil))
            trackers[key] = tracker
        }
        items[key] = item
    }

    private func removeItem(_ key: String) {
        if let item = items[key] { NSStatusBar.system.removeStatusItem(item) }
        items[key] = nil
        trackers[key] = nil
        paused[key] = nil
    }

    private func image(_ symbol: String, warn: Bool) -> NSImage? {
        let base = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        guard var img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(base) else { return nil }
        if warn {
            img = img.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.systemOrange])) ?? img
            img.isTemplate = false
        } else {
            img.isTemplate = true
        }
        return img
    }

    private func title(_ f: Frame) -> NSAttributedString {
        let color: NSColor = f.warn ? .systemOrange : .labelColor
        let s = NSMutableAttributedString(string: " ")
        if let tag = f.tag, !tag.isEmpty {
            s.append(NSAttributedString(string: tag + " ", attributes: [
                .font: NSFont.systemFont(ofSize: 9, weight: .bold),
                .foregroundColor: color.withAlphaComponent(0.8),
                .kern: 0.3,
                .baselineOffset: 1
            ]))
        }
        s.append(NSAttributedString(string: f.text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
            .foregroundColor: color
        ]))
        return s
    }

    /// Fixed width per item (widest frame) so neighbours don't shift while rotating.
    private func width(for frames: [Frame]) -> CGFloat {
        let widest = frames.map { title($0).size().width }.max() ?? 0
        return ceil(widest + 16 + 12)
    }

    private func tooltip(for key: String) -> String {
        var lines: [String] = []
        if key == "disk" || key == "all", let d = store.disk {
            lines.append("\(d.name): \(Format.bytes(d.available)) free of \(Format.bytes(d.total)) (\(Format.percent(d.freePercent)))")
        }
        let providers = key == "all" ? Provider.allCases : Provider(rawValue: key).map { [$0] } ?? []
        for p in providers {
            for a in store.accounts(for: p) {
                let name = "\(p.displayName) \(settings.label(for: a.id))"
                if a.windows.isEmpty {
                    lines.append("\(name): \(a.status.message ?? "no data")")
                } else {
                    lines.append("\(name): " + a.windows.map { "\($0.label) \(Format.percent($0.remaining)) left" }.joined(separator: " · "))
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Popover

    @objc private func clicked(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        if let last = store.lastUpdated, Date().timeIntervalSince(last) < 60 { return }
        Task { await store.refresh() }
    }
}

final class HoverTracker: NSResponder {
    private let onChange: (Bool) -> Void
    init(_ onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init()
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func mouseEntered(with event: NSEvent) { onChange(true) }
    override func mouseExited(with event: NSEvent) { onChange(false) }
}
