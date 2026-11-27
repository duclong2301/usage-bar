import Foundation

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var disk: DiskSnapshot?
    @Published private(set) var accounts: [AccountUsage] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isRefreshing = false

    let settings: AppSettings
    /// Off for --snapshot runs so they never trigger a Keychain prompt.
    var allowDesktop = true
    private var usageTimer: Timer?
    private var diskTimer: Timer?

    init(settings: AppSettings) {
        self.settings = settings
        disk = DiskProvider.snapshot()
        scheduleTimers()
    }

    func scheduleTimers() {
        usageTimer?.invalidate()
        usageTimer = Timer.scheduledTimer(withTimeInterval: Double(max(1, settings.refreshMinutes)) * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        diskTimer?.invalidate()
        diskTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.disk = DiskProvider.snapshot() }
        }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        disk = DiskProvider.snapshot()

        let desktopOn = settings.claudeDesktopEnabled && allowDesktop
        // Apply each source as soon as it answers, so one slow source (e.g. waiting on a
        // Keychain prompt) doesn't hold back the others.
        await withTaskGroup(of: (AccountSource, AccountUsage?).self) { group in
            group.addTask { (.claudeDesktop, await ClaudeDesktopProvider.fetch(enabled: desktopOn)) }
            group.addTask { (.claudeCLI, await ClaudeCLIProvider.fetch()) }
            group.addTask { (.codex, await CodexProvider.fetch()) }
            group.addTask { (.gemini, await GeminiProvider.fetch()) }
            for await (source, result) in group {
                apply(source: source, result: result)
            }
        }
        lastUpdated = Date()
        isRefreshing = false
    }

    private func apply(source: AccountSource, result: AccountUsage?) {
        var list = accounts
        let old = list.first { $0.id == source.rawValue }
        list.removeAll { $0.id == source.rawValue }
        if let result { list.append(Self.merge(result, old)) }
        let order = AccountSource.allCases.map(\.rawValue)
        list.sort { (order.firstIndex(of: $0.id) ?? 99) < (order.firstIndex(of: $1.id) ?? 99) }
        accounts = list
    }

    /// Sample numbers for documentation screenshots (`--snapshot <dir> --demo`).
    func loadDemo() {
        let now = Date()
        func w(_ label: String, _ left: Double, _ inSeconds: Double?) -> UsageWindow {
            UsageWindow(label: label, remaining: left, resetsAt: inSeconds.map { now.addingTimeInterval($0) })
        }
        disk = DiskSnapshot(name: "Macintosh HD", total: 994_000_000_000, available: 218_000_000_000, importantAvailable: 276_000_000_000)
        accounts = [
            AccountUsage(source: .claudeDesktop, plan: "Pro", windows: [w("5h", 66, 8040), w("7d", 39, 302_400)], fetchedAt: now),
            AccountUsage(source: .claudeCLI, plan: "Max 5x", windows: [w("5h", 12, 2280), w("7d", 52, 410_000)], fetchedAt: now),
            AccountUsage(source: .codex, plan: "Plus", windows: [w("5h", 88, 13_200), w("7d", 73, 500_000)], fetchedAt: now),
            AccountUsage(source: .gemini, plan: "Gemini Code Assist", windows: [w("24h", 92, 60_000)], fetchedAt: now)
        ]
        settings.demoLabels = ["claude-desktop": "MAIN", "claude-cli": "WORK"]
        lastUpdated = now
    }

    /// When a fetch fails, keep showing the last good numbers (marked with their time).
    private static func merge(_ new: AccountUsage, _ old: AccountUsage?) -> AccountUsage {
        guard new.status != .ok, new.windows.isEmpty, let old, !old.windows.isEmpty else { return new }
        var m = new
        m.windows = old.windows
        m.fetchedAt = old.fetchedAt
        m.plan = new.plan ?? old.plan
        return m
    }

    func accounts(for provider: Provider) -> [AccountUsage] {
        accounts.filter { $0.provider == provider }
    }

    /// Plain-language warnings for the popover banner.
    var warnings: [String] {
        var w: [String] = []
        if let disk, disk.freePercent < Double(settings.diskWarnPercent) {
            w.append("only \(Format.percent(disk.freePercent)) disk space free")
        }
        for a in accounts where a.status == .ok {
            let multi = accounts(for: a.provider).count > 1
            let name = a.provider.displayName + (multi ? " " + settings.label(for: a.id) : "")
            for win in a.windows where win.remaining < Double(settings.limitWarnPercent) {
                w.append("\(name) has \(Format.percent(win.remaining)) of its \(win.label) limit left")
            }
        }
        return w
    }
}
