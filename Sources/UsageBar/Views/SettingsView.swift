import SwiftUI
import AppKit
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let store: UsageStore
    private let settings: AppSettings

    init(store: UsageStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 680),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(store: store, settings: settings))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?

    private var isBundled: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    var body: some View {
        Form {
            Section("Disk") {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Quick-open app")
                        Text("Opened from the Disk card, e.g. Disk Utility or a third-party cleaner")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(nsImage: NSWorkspace.shared.icon(forFile: settings.quickOpenAppPath))
                        .resizable().frame(width: 24, height: 24)
                    Text(settings.quickOpenAppName).fontWeight(.medium)
                    Button("Choose…", action: chooseApp)
                }
                Stepper(value: $settings.diskWarnPercent, in: 1...50) {
                    HStack { Text("Warn when free space is below"); Spacer(); Text("\(settings.diskWarnPercent)%").monospacedDigit() }
                }
            }

            Section {
                Toggle(isOn: $settings.claudeDesktopEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Read the Claude Desktop sign-in")
                        Text("macOS asks once for access to the “Claude Safe Storage” Keychain item. Nothing is saved to disk.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onChange(of: settings.claudeDesktopEnabled) { _, _ in Task { await store.refresh() } }

                if store.accounts.isEmpty {
                    Text("No accounts found yet.").foregroundStyle(.secondary)
                }
                ForEach(store.accounts) { acc in
                    AccountSettingsRow(account: acc, settings: settings)
                }
            } header: {
                Text("Accounts")
            } footer: {
                Text("Found automatically from Claude Desktop, Claude CLI, Codex CLI and Gemini CLI sign-ins. The label (max 4 characters) shows next to the icon when a provider has more than one account.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Menu bar") {
                Picker("Layout", selection: $settings.singleItem) {
                    Text("One item per provider").tag(false)
                    Text("Single item").tag(true)
                }
                .pickerStyle(.segmented)
                Stepper(value: $settings.rotateSeconds, in: 1...10) {
                    HStack { Text("Rotate every"); Spacer(); Text("\(settings.rotateSeconds) s").monospacedDigit() }
                }
                Stepper(value: $settings.limitWarnPercent, in: 5...50, step: 5) {
                    HStack { Text("Turn orange when a limit has less than"); Spacer(); Text("\(settings.limitWarnPercent)% left").monospacedDigit() }
                }
            }

            Section("General") {
                Stepper(value: $settings.refreshMinutes, in: 1...60) {
                    HStack { Text("Refresh usage every"); Spacer(); Text("\(settings.refreshMinutes) min").monospacedDigit() }
                }
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .disabled(!isBundled)
                    .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                if !isBundled {
                    Text("Available when running the built UsageBar.app.").font(.caption).foregroundStyle(.secondary)
                }
                if let launchError {
                    Text(launchError).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 500, minHeight: 600)
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            settings.quickOpenAppPath = url.path
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchError = nil
        } catch {
            launchError = "Couldn't change this: \(error.localizedDescription)"
        }
    }
}

struct AccountSettingsRow: View {
    let account: AccountUsage
    @ObservedObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 10) {
            ProviderBadge(provider: account.provider, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(account.provider.displayName)
                Text([account.source, account.plan].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            TextField("", text: Binding(
                get: { settings.label(for: account.id) },
                set: { settings.setLabel($0, for: account.id) }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12, weight: .bold).monospaced())
            .multilineTextAlignment(.center)
            .frame(width: 64)
            .accessibilityLabel("Label for \(account.provider.displayName) (\(account.source))")
            Toggle("", isOn: Binding(
                get: { settings.isShownInMenuBar(account.id) },
                set: { settings.setShownInMenuBar($0, for: account.id) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .help("Show in the menu bar rotation")
            .accessibilityLabel("Show \(account.provider.displayName) \(settings.label(for: account.id)) in the menu bar")
        }
    }
}
