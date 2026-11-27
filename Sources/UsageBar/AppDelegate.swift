import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let settings = AppSettings.shared
        let store = UsageStore(settings: settings)

        // Dev aid: `UsageBar --snapshot <dir>` renders the popover and Settings to PNG and quits.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let dir = URL(fileURLWithPath: args[i + 1])
            store.allowDesktop = false
            let demo = args.contains("--demo")
            Task {
                if demo { store.loadDemo() } else { await store.refresh() }
                Snapshot.write(OverviewView(store: store, settings: settings, openSettings: {}), size: nil, to: dir.appendingPathComponent("overview.png"))
                Snapshot.write(SettingsView(store: store, settings: settings), size: NSSize(width: 540, height: 900), to: dir.appendingPathComponent("settings.png"))
                NSApp.terminate(nil)
            }
            return
        }

        controller = StatusBarController(store: store, settings: settings)
        Task { await store.refresh() }
    }
}

@MainActor
enum Snapshot {
    static func write<V: View>(_ view: V, size: NSSize?, to url: URL) {
        let host = NSHostingView(rootView: view)
        let fitting = size ?? host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: fitting), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: fitting)
        host.layoutSubtreeIfNeeded()
        host.display()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
