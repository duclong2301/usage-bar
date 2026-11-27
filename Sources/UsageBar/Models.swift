import SwiftUI

enum Provider: String, CaseIterable, Identifiable {
    case claude, chatgpt, gemini

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .chatgpt: return "ChatGPT"
        case .gemini: return "Gemini"
        }
    }

    /// SF Symbol used in the menu bar and on cards.
    var symbol: String {
        switch self {
        case .claude: return "asterisk"
        case .chatgpt: return "hexagon"
        case .gemini: return "sparkle"
        }
    }

    var tint: Color {
        switch self {
        case .claude: return Color(red: 0.76, green: 0.33, blue: 0.18)
        case .chatgpt: return Color(red: 0.05, green: 0.49, blue: 0.42)
        case .gemini: return Color(red: 0.43, green: 0.29, blue: 0.78)
        }
    }
}

/// Every place an account can come from. The raw value is the account id.
enum AccountSource: String, CaseIterable {
    case claudeDesktop = "claude-desktop"
    case claudeCLI = "claude-cli"
    case codex = "codex"
    case gemini = "gemini"

    var provider: Provider {
        switch self {
        case .claudeDesktop, .claudeCLI: return .claude
        case .codex: return .chatgpt
        case .gemini: return .gemini
        }
    }

    var sourceName: String {
        switch self {
        case .claudeDesktop: return "Claude Desktop"
        case .claudeCLI: return "Claude CLI"
        case .codex: return "Codex CLI"
        case .gemini: return "Gemini CLI"
        }
    }

    var defaultLabel: String {
        switch self {
        case .claudeDesktop: return "DESK"
        case .claudeCLI: return "CLI"
        case .codex, .gemini: return "MAIN"
        }
    }
}

struct UsageWindow: Identifiable, Equatable {
    var id: String { label }
    /// Short label used in the menu bar: "5h", "7d", "24h".
    let label: String
    /// Percent LEFT, 0...100.
    let remaining: Double
    let resetsAt: Date?
}

enum AccountStatus: Equatable {
    case ok
    case expired(String)
    case notConnected(String)
    case error(String)

    var message: String? {
        switch self {
        case .ok: return nil
        case .expired(let m), .notConnected(let m), .error(let m): return m
        }
    }
}

struct AccountUsage: Identifiable, Equatable {
    let id: String
    let provider: Provider
    let source: String
    var plan: String?
    var windows: [UsageWindow]
    var status: AccountStatus
    var fetchedAt: Date?

    init(source: AccountSource, plan: String? = nil, windows: [UsageWindow] = [], status: AccountStatus = .ok, fetchedAt: Date? = nil) {
        self.id = source.rawValue
        self.provider = source.provider
        self.source = source.sourceName
        self.plan = plan
        self.windows = windows
        self.status = status
        self.fetchedAt = fetchedAt
    }
}

struct DiskSnapshot: Equatable {
    let name: String
    let total: Int64
    let available: Int64
    let importantAvailable: Int64

    var purgeable: Int64 { max(0, importantAvailable - available) }
    var used: Int64 { max(0, total - importantAvailable) }
    var freePercent: Double { total > 0 ? Double(available) / Double(total) * 100 : 0 }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
    var purgeableFraction: Double { total > 0 ? Double(purgeable) / Double(total) : 0 }
}

enum Format {
    static func bytes(_ b: Int64) -> String {
        let gb = Double(b) / 1_000_000_000
        if gb >= 1000 { return String(format: "%.1f TB", gb / 1000) }
        if gb >= 100 { return "\(Int(gb.rounded())) GB" }
        return String(format: "%.1f GB", gb)
    }

    static func percent(_ v: Double) -> String { "\(Int(v.rounded()))%" }

    static func reset(_ date: Date?) -> String? {
        guard let date else { return nil }
        let s = date.timeIntervalSinceNow
        if s <= 0 { return "resetting now" }
        if s < 86_400 {
            let h = Int(s) / 3600, m = (Int(s) % 3600) / 60
            return h > 0 ? "resets in \(h)h \(m)m" : "resets in \(max(1, m))m"
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE h:mm a"
        return "resets " + f.string(from: date)
    }

    static func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }
}
