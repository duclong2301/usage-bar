import AppKit
import Combine
import SwiftUI

/// One menu bar item per provider (or one combined item), each rotating through its frames.
@MainActor
final class StatusBarController: NSObject {
    private struct Part: Equatable {
        let label: String?
        let text: String
        let color: NSColor?   // nil = normal menu bar text colour
    }

    private struct Frame: Equatable {
        let symbol: String
        let tag: String?
        let parts: [Part]
        let iconColor: NSColor?
    }

    /// Green → yellow → orange → red as the amount left shrinks.
    static func levelColor(remaining: Double) -> NSColor {
        switch remaining {
        case 50...: return .systemGreen
        case 25..<50: return .systemYellow
        case 10..<25: return .systemOrange
        default: return .systemRed
        }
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
        let warn: NSColor? = d.freePercent < Double(settings.diskWarnPercent) ? .systemOrange : nil
        let symbol = "gauge.with.dots.needle.33percent"
        return [Frame(symbol: symbol, tag: nil, parts: [Part(label: nil, text: Format.percent(d.freePercent), color: warn)], iconColor: warn),
                Frame(symbol: symbol, tag: nil, parts: [Part(label: nil, text: Format.bytes(d.available), color: warn)], iconColor: warn)]
    }

    private func frames(for provider: Provider) -> [Frame] {
        let all = store.accounts(for: provider)
        let multi = all.count > 1
        var out: [Frame] = []
        for acc in all where settings.isShownInMenuBar(acc.id) {
            let tag = multi ? settings.label(for: acc.id) : nil
            if acc.windows.isEmpty {
                if case .notConnected = acc.status { continue }
                out.append(Frame(symbol: provider.symbol, tag: tag, parts: [Part(label: nil, text: "—", color: .systemOrange)], iconColor: nil))
                continue
            }
            // A weekly limit in the red blocks the 5h session too, so it turns red as well.
            let weekRed = acc.windows.contains { $0.label.hasSuffix("d") && Self.levelColor(remaining: $0.remaining) == .systemRed }
            let parts = acc.windows.map { w in
                Part(label: w.label, text: Format.percent(w.remaining),
                     color: weekRed ? .systemRed : Self.levelColor(remaining: w.remaining))
            }
            out.append(Frame(symbol: provider.symbol, tag: tag, parts: parts, iconColor: nil))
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
            button.image = image(f.symbol, color: f.iconColor)
            button.imagePosition = .imageLeading
            // Build the text in the menu bar's own appearance so the dimmed colours resolve
            // against a dark or light bar correctly.
            button.effectiveAppearance.performAsCurrentDrawingAppearance {
                button.attributedTitle = title(f)
                item.length = width(for: frames)
            }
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

    private func image(_ symbol: String, color: NSColor?) -> NSImage? {
        let base = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        guard var img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(base) else { return nil }
        if let color {
            img = img.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color])) ?? img
            img.isTemplate = false
        } else {
            img.isTemplate = true
        }
        return img
    }

    private func title(_ f: Frame) -> NSAttributedString {
        let small: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9, weight: .bold),
            .foregroundColor: NSColor.labelColor.withAlphaComponent(0.65),
            .kern: 0.3,
            .baselineOffset: 1
        ]
        let s = NSMutableAttributedString(string: " ")
        if let tag = f.tag, !tag.isEmpty {
            s.append(NSAttributedString(string: tag + "  ", attributes: small))
        }
        for (i, p) in f.parts.enumerated() {
            if i > 0 { s.append(NSAttributedString(string: "  ", attributes: small)) }
            if let label = p.label { s.append(NSAttributedString(string: label + " ", attributes: small)) }
            s.append(NSAttributedString(string: p.text, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: p.color ?? NSColor.labelColor
            ]))
        }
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
