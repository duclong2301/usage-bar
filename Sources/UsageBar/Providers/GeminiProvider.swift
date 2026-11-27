import Foundation

/// Gemini CLI quota (Code Assist). Hidden entirely when Gemini CLI isn't signed in.
/// Not tested yet: Gemini CLI isn't installed on the machine this was written on.
enum GeminiProvider {
    static let base = "https://cloudcode-pa.googleapis.com/v1internal"
    static let expiredMessage = "The Gemini CLI sign-in has expired. Run `gemini` once to refresh it, then retry."

    static func fetch() async -> AccountUsage? {
        let credURL = homeURL.appendingPathComponent(".gemini/oauth_creds.json")
        guard let data = try? Data(contentsOf: credURL),
              let creds = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = creds["access_token"] as? String
        else { return nil }

        var acc = AccountUsage(source: .gemini)
        if let exp = creds.double("expiry_date"), exp / 1000 < Date().timeIntervalSince1970 {
            acc.status = .expired(expiredMessage)
            return acc
        }
        let headers = ["Authorization": "Bearer \(token)", "Accept": "application/json", "User-Agent": "UsageBar/0.1"]
        do {
            let (c1, o1) = try await HTTP.json(URL(string: base + ":loadCodeAssist")!, method: "POST", headers: headers, body: [
                "metadata": ["ideType": "IDE_UNSPECIFIED", "platform": "PLATFORM_UNSPECIFIED", "pluginType": "GEMINI"]
            ])
            if c1 == 401 || c1 == 403 { acc.status = .expired(expiredMessage); return acc }
            guard c1 == 200, let load = o1 as? [String: Any] else {
                acc.status = .error("The quota service answered HTTP \(c1).")
                return acc
            }
            acc.plan = load.dict("currentTier")?["name"] as? String
            let project = (load["cloudaicompanionProject"] as? String) ?? (load.dict("cloudaicompanionProject")?["id"] as? String)
            var body: [String: Any] = [:]
            if let project { body["project"] = project }
            let (c2, o2) = try await HTTP.json(URL(string: base + ":retrieveUserQuota")!, method: "POST", headers: headers, body: body)
            guard c2 == 200, let q = o2 as? [String: Any], let buckets = q["buckets"] as? [[String: Any]], !buckets.isEmpty else {
                acc.status = .error("The quota service answered HTTP \(c2).")
                return acc
            }
            // Show the tightest bucket (the model closest to running out).
            let tightest = buckets.min { ($0.double("remainingFraction") ?? 1) < ($1.double("remainingFraction") ?? 1) }!
            let remaining = (tightest.double("remainingFraction") ?? 1) * 100
            acc.windows = [UsageWindow(label: "24h", remaining: max(0, min(100, remaining)), resetsAt: ISO.parse(tightest["resetTime"] as? String))]
            acc.fetchedAt = Date()
        } catch {
            acc.status = .error("Couldn't reach the quota service.")
        }
        return acc
    }
}
