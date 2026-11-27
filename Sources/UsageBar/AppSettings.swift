import Foundation

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    static let diskUtilityPath = "/System/Applications/Utilities/Disk Utility.app"

    @Published var labels: [String: String] { didSet { d.set(labels, forKey: "labels") } }
    @Published var hiddenInMenuBar: Set<String> { didSet { d.set(Array(hiddenInMenuBar), forKey: "hiddenInMenuBar") } }
    @Published var quickOpenAppPath: String { didSet { d.set(quickOpenAppPath, forKey: "quickOpenAppPath") } }
    @Published var diskWarnPercent: Int { didSet { d.set(diskWarnPercent, forKey: "diskWarnPercent") } }
    @Published var limitWarnPercent: Int { didSet { d.set(limitWarnPercent, forKey: "limitWarnPercent") } }
    @Published var rotateSeconds: Int { didSet { d.set(rotateSeconds, forKey: "rotateSeconds") } }
    @Published var refreshMinutes: Int { didSet { d.set(refreshMinutes, forKey: "refreshMinutes") } }
    @Published var singleItem: Bool { didSet { d.set(singleItem, forKey: "singleItem") } }
    @Published var claudeDesktopEnabled: Bool { didSet { d.set(claudeDesktopEnabled, forKey: "claudeDesktopEnabled") } }

    private init() {
        labels = d.dictionary(forKey: "labels") as? [String: String] ?? [:]
        hiddenInMenuBar = Set(d.stringArray(forKey: "hiddenInMenuBar") ?? [])
        quickOpenAppPath = d.string(forKey: "quickOpenAppPath") ?? Self.diskUtilityPath
        diskWarnPercent = d.object(forKey: "diskWarnPercent") as? Int ?? 10
        limitWarnPercent = d.object(forKey: "limitWarnPercent") as? Int ?? 20
        rotateSeconds = d.object(forKey: "rotateSeconds") as? Int ?? 3
        refreshMinutes = d.object(forKey: "refreshMinutes") as? Int ?? 5
        singleItem = d.bool(forKey: "singleItem")
        claudeDesktopEnabled = d.bool(forKey: "claudeDesktopEnabled")
    }

    /// Not persisted; only set for demo screenshots.
    var demoLabels: [String: String]?

    func label(for accountId: String) -> String {
        if let l = demoLabels?[accountId] { return l }
        if let l = labels[accountId], !l.isEmpty { return l }
        return AccountSource(rawValue: accountId)?.defaultLabel ?? "ACCT"
    }

    func setLabel(_ label: String?, for accountId: String) {
        let clean = label.map { String($0.uppercased().filter { !$0.isWhitespace }.prefix(4)) } ?? ""
        if clean.isEmpty { labels.removeValue(forKey: accountId) } else { labels[accountId] = clean }
    }

    func isShownInMenuBar(_ accountId: String) -> Bool { !hiddenInMenuBar.contains(accountId) }

    func setShownInMenuBar(_ shown: Bool, for accountId: String) {
        if shown { hiddenInMenuBar.remove(accountId) } else { hiddenInMenuBar.insert(accountId) }
    }

    var quickOpenAppName: String {
        FileManager.default.displayName(atPath: quickOpenAppPath).replacingOccurrences(of: ".app", with: "")
    }
}
