import Foundation

/// ChatGPT limits as Codex CLI sees them: ~/.codex/auth.json + the same usage endpoint
/// Codex's /status uses. The token is never refreshed here; Codex does that itself.
enum CodexProvider {
    static let url = URL(string: "https://chatgpt.com/backend-api/wham/usage")!

    static func fetch() async -> AccountUsage? {
        let base = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? homeURL.appendingPathComponent(".codex")
        let authURL = base.appendingPathComponent("auth.json")

        var acc = AccountUsage(source: .codex)
        guard let data = try? Data(contentsOf: authURL),
              let auth = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tokens = auth.dict("tokens"),
              let token = tokens["access_token"] as? String
        else {
            acc.status = .notConnected("No Codex sign-in found on this Mac. Run `codex login`, then retry.")
            return acc
        }

        var headers = [
            "Authorization": "Bearer \(token)",
            "Accept": "application/json",
            "User-Agent": "codex_cli_rs/0.0.0 (UsageBar)"
        ]
        if let account = tokens["account_id"] as? String { headers["ChatGPT-Account-Id"] = account }

        do {
            let (code, obj) = try await HTTP.json(url, headers: headers)
            guard code == 200, let d = obj as? [String: Any] else {
                acc.status = (code == 401 || code == 403)
                    ? .expired("The Codex sign-in has expired. Run `codex` once to refresh it, then retry.")
                    : .error("The usage service answered HTTP \(code).")
                return acc
            }
            if let p = d["plan_type"] as? String { acc.plan = p.capitalized }
            let rl = d.dict("rate_limit")
            acc.windows = [rl?.dict("primary_window"), rl?.dict("secondary_window")].compactMap { window($0) }
            acc.fetchedAt = Date()
        } catch {
            acc.status = .error("Couldn't reach the usage service.")
        }
        return acc
    }

    private static func window(_ o: [String: Any]?) -> UsageWindow? {
        guard let o, let used = o.double("used_percent") else { return nil }
        let secs = o.double("limit_window_seconds") ?? 0
        let label: String
        if secs >= 86_400 * 2 { label = "\(Int((secs / 86_400).rounded()))d" } else { label = "\(max(1, Int((secs / 3600).rounded())))h" }
        let reset = o.double("reset_at").map { Date(timeIntervalSince1970: $0) }
        return UsageWindow(label: label, remaining: max(0, min(100, 100 - used)), resetsAt: reset)
    }
}
