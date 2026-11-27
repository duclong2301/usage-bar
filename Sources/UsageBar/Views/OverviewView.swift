import SwiftUI
import AppKit

struct OverviewView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            let warnings = store.warnings
            if !warnings.isEmpty { banner(warnings) }
            if let disk = store.disk { DiskCard(disk: disk, settings: settings) }
            ForEach(Provider.allCases) { p in
                let accs = store.accounts(for: p)
                if !accs.isEmpty { ProviderCard(provider: p, accounts: accs, store: store, settings: settings) }
            }
            if store.accounts.isEmpty && !store.isRefreshing {
                Text("No Claude, ChatGPT or Gemini sign-ins found on this Mac yet.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 6)
            }
            footer
        }
        .padding(.horizontal, 10)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .frame(width: 368)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Overview").font(.system(size: 15, weight: .semibold))
                Group {
                    if let t = store.lastUpdated {
                        Text("Updated \(Format.time(t)) · refreshes every \(settings.refreshMinutes) min")
                    } else {
                        Text("Loading…")
                    }
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Button { Task { await store.refresh() } } label: {
                if store.isRefreshing {
                    ProgressView().controlSize(.small).frame(width: 28, height: 28)
                } else {
                    Image(systemName: "arrow.clockwise").frame(width: 28, height: 28)
                }
            }
            .buttonStyle(.plain)
            .help("Refresh")
            .accessibilityLabel("Refresh")
            Button(action: openSettings) {
                Image(systemName: "gearshape").frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 6)
    }

    private func banner(_ warnings: [String]) -> some View {
        let text = (warnings.count == 1 ? "1 warning: " : "\(warnings.count) warnings: ") + warnings.joined(separator: "; ") + "."
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.15)))
    }

    private var footer: some View {
        HStack {
            Text("Click a label to rename it (max 4 characters)")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
    }
}

struct DiskCard: View {
    let disk: DiskSnapshot
    @ObservedObject var settings: AppSettings

    private var low: Bool { disk.freePercent < Double(settings.diskWarnPercent) }
    private var usedColor: Color { low ? .red : .blue }

    var body: some View {
        Card {
            HStack {
                Image(systemName: "internaldrive").foregroundStyle(.blue)
                Text(disk.name).font(.system(size: 13, weight: .semibold))
                Spacer()
                (Text(Format.bytes(disk.available)).fontWeight(.semibold).foregroundColor(low ? .red : .primary)
                 + Text(" free of \(Format.bytes(disk.total))").foregroundColor(.secondary))
                    .font(.system(size: 13))
            }
            GeometryReader { g in
                HStack(spacing: 0) {
                    Rectangle().fill(usedColor).frame(width: g.size.width * disk.usedFraction)
                    Rectangle().fill(usedColor.opacity(0.4)).frame(width: g.size.width * disk.purgeableFraction)
                    Spacer(minLength: 0)
                }
                .background(Color.primary.opacity(0.1))
                .clipShape(Capsule())
            }
            .frame(height: 8)
            .accessibilityLabel("Used \(Format.bytes(disk.used)), purgeable \(Format.bytes(disk.purgeable)), free \(Format.bytes(disk.available))")
            HStack(spacing: 14) {
                legend(usedColor, "Used \(Format.bytes(disk.used))")
                legend(usedColor.opacity(0.4), "Purgeable \(Format.bytes(disk.purgeable))")
                legend(Color.primary.opacity(0.1), "Free \(Format.percent(disk.freePercent))")
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
            Divider()
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: settings.quickOpenAppPath))
                    .resizable().frame(width: 30, height: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(settings.quickOpenAppName).font(.system(size: 12, weight: .semibold))
                    Text("Quick-open app · change in Settings").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Open") { openQuickApp() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
    }

    private func legend(_ c: Color, _ s: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 8, height: 8)
            Text(s)
        }
    }

    private func openQuickApp() {
        let url = URL(fileURLWithPath: settings.quickOpenAppPath)
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

struct ProviderCard: View {
    let provider: Provider
    let accounts: [AccountUsage]
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings

    private var allDisconnected: Bool {
        accounts.allSatisfy { if case .notConnected = $0.status { return true } else { return false } }
    }

    var body: some View {
        Card(dashed: allDisconnected) {
            HStack(spacing: 8) {
                ProviderBadge(provider: provider, muted: allDisconnected)
                Text(provider.displayName).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(allDisconnected ? .secondary : .primary)
                Spacer()
                Text(allDisconnected ? "Not connected" : accounts.count == 1 ? "1 account" : "\(accounts.count) accounts")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ForEach(Array(accounts.enumerated()), id: \.element.id) { i, acc in
                if i > 0 { Divider() }
                AccountRow(account: acc, store: store, settings: settings)
            }
        }
    }
}

struct AccountRow: View {
    let account: AccountUsage
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if case .notConnected = account.status {} else {
                    LabelTag(accountId: account.id, settings: settings)
                }
                Text([account.plan, account.source].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                if case .expired = account.status {
                    Text("Session expired").font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange)
                }
            }
            if !account.windows.isEmpty {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(account.windows) { w in
                        WindowGauge(window: w, color: account.provider.tint, warnBelow: settings.limitWarnPercent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .opacity(account.status == .ok ? 1 : 0.55)
            }
            if let msg = account.status.message {
                Text(markdown(msg)).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                if account.status != .ok, !account.windows.isEmpty, let t = account.fetchedAt {
                    Text("Showing numbers from \(Format.time(t)).").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Button("Retry") { Task { await store.refresh() } }.controlSize(.small)
                    if case .expired = account.status {
                        Button("Open Terminal") {
                            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                                                               configuration: NSWorkspace.OpenConfiguration())
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s)) ?? AttributedString(s)
    }
}
