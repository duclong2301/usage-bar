import Foundation
import CommonCrypto

/// Shared call to Anthropic's OAuth usage endpoint (the same numbers claude.ai shows).
enum ClaudeUsageAPI {
    static let url = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    static func fetch(token: String) async throws -> (status: Int, windows: [UsageWindow]) {
        let (code, obj) = try await HTTP.json(url, headers: [
            "Authorization": "Bearer \(token)",
            "anthropic-beta": "oauth-2025-04-20",
            "Accept": "application/json",
            "User-Agent": "UsageBar/0.1"
        ])
        guard code == 200, let d = obj as? [String: Any] else { return (code, []) }
        var w: [UsageWindow] = []
        if let x = window(d.dict("five_hour"), label: "5h") { w.append(x) }
        if let x = window(d.dict("seven_day"), label: "7d") { w.append(x) }
        return (code, w)
    }

    private static func window(_ o: [String: Any]?, label: String) -> UsageWindow? {
        guard let o else { return nil }
        let used = o.double("utilization") ?? 0
        return UsageWindow(label: label, remaining: max(0, min(100, 100 - used)), resetsAt: ISO.parse(o["resets_at"] as? String))
    }
}

/// Claude CLI (`claude` in Terminal). Its OAuth token lives in the login Keychain item
/// "Claude Code-credentials", which the CLI writes through /usr/bin/security, so reading it
/// the same way needs no extra prompt. The token is never refreshed here: that would rotate
/// the CLI's refresh token behind its back.
enum ClaudeCLIProvider {
    static let expiredMessage = "The Claude CLI sign-in has expired. Run `claude` in Terminal once to refresh it, then retry."

    static func fetch() async -> AccountUsage? {
        let (code, out) = await Shell.run("/usr/bin/security", ["find-generic-password", "-s", "Claude Code-credentials", "-w"])
        guard code == 0,
              let data = out.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = root.dict("claudeAiOauth"),
              let token = oauth["accessToken"] as? String
        else { return nil }

        var acc = AccountUsage(source: .claudeCLI, plan: plan(oauth))
        if let exp = oauth.double("expiresAt"), exp / 1000 < Date().timeIntervalSince1970 {
            acc.status = .expired(expiredMessage)
            return acc
        }
        do {
            let r = try await ClaudeUsageAPI.fetch(token: token)
            switch r.status {
            case 200: acc.windows = r.windows; acc.fetchedAt = Date()
            case 401, 403: acc.status = .expired(expiredMessage)
            default: acc.status = .error("The usage service answered HTTP \(r.status).")
            }
        } catch {
            acc.status = .error("Couldn't reach the usage service.")
        }
        return acc
    }

    static func plan(_ o: [String: Any]) -> String? {
        var parts: [String] = []
        if let s = o["subscriptionType"] as? String, !s.isEmpty { parts.append(s.capitalized) }
        if let tier = o["rateLimitTier"] as? String {
            if tier.contains("max_20x") { parts.append("Max 20x") } else if tier.contains("max_5x") { parts.append("Max 5x") }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Claude Desktop. Off by default; the user turns it on in Settings.
/// Its sign-in is an OAuth token cache in config.json, encrypted with Electron safeStorage,
/// whose key is the "Claude Safe Storage" Keychain item. macOS asks the user before handing
/// that key over. The key and tokens stay in memory only.
enum ClaudeDesktopProvider {
    nonisolated(unsafe) private static var cachedKey: Data?

    static let expiredMessage = "The Claude Desktop sign-in has expired. Open Claude Desktop once to refresh it, then retry."

    static func fetch(enabled: Bool) async -> AccountUsage? {
        guard enabled else { return nil }
        let cfgURL = homeURL.appendingPathComponent("Library/Application Support/Claude/config.json")
        guard let data = try? Data(contentsOf: cfgURL),
              let cfg = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        var acc = AccountUsage(source: .claudeDesktop)
        let blobs = ["oauth:tokenCacheV2", "oauth:tokenCache"].compactMap { cfg[$0] as? String }
        guard !blobs.isEmpty else {
            acc.status = .notConnected("Claude Desktop is not signed in on this Mac.")
            return acc
        }
        guard let key = await key() else {
            acc.status = .error("Access to the “Claude Safe Storage” Keychain item was not allowed.")
            return acc
        }
        var tokens: [String] = []
        for b in blobs {
            if let plain = decrypt(b, key: key) {
                for t in extractTokens(plain) where !tokens.contains(t) { tokens.append(t) }
            }
        }
        guard !tokens.isEmpty else {
            acc.status = .error("Couldn't read the Claude Desktop sign-in.")
            return acc
        }
        var sawAuthError = false
        for t in tokens {
            guard let r = try? await ClaudeUsageAPI.fetch(token: t) else { continue }
            if r.status == 200 {
                acc.windows = r.windows
                acc.fetchedAt = Date()
                return acc
            }
            if r.status == 401 || r.status == 403 { sawAuthError = true }
        }
        acc.status = sawAuthError ? .expired(expiredMessage) : .error("Couldn't reach the usage service.")
        return acc
    }

    private static func key() async -> Data? {
        if let k = cachedKey { return k }
        let pw = await Task.detached { Keychain.password(service: "Claude Safe Storage") }.value
        guard let pw else { return nil }
        let k = pbkdf2(pw)
        cachedKey = k
        return k
    }

    private static func pbkdf2(_ password: String) -> Data {
        var key = [UInt8](repeating: 0, count: 16)
        let salt = Array("saltysalt".utf8)
        let pw = Array(password.utf8)
        _ = pw.withUnsafeBufferPointer { p in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                 UnsafeRawPointer(p.baseAddress!).assumingMemoryBound(to: Int8.self), pw.count,
                                 salt, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003,
                                 &key, key.count)
        }
        return Data(key)
    }

    private static func decrypt(_ blob: String, key: Data) -> String? {
        var raw = Data(base64Encoded: blob) ?? Data(blob.utf8)
        if raw.prefix(3) == Data("v10".utf8) || raw.prefix(3) == Data("v11".utf8) { raw = raw.dropFirst(3) }
        let iv = [UInt8](repeating: 0x20, count: 16)
        var out = [UInt8](repeating: 0, count: raw.count + kCCBlockSizeAES128)
        var moved = 0
        let status = key.withUnsafeBytes { k in
            raw.withUnsafeBytes { c in
                CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES128), CCOptions(kCCOptionPKCS7Padding),
                        k.baseAddress, key.count, iv, c.baseAddress, raw.count, &out, out.count, &moved)
            }
        }
        guard status == kCCSuccess else { return nil }
        return String(decoding: out.prefix(moved), as: UTF8.self)
    }

    private static func extractTokens(_ text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: #"sk-ant-oat01-[A-Za-z0-9_\-]+"#) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }
}
