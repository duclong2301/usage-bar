import SwiftUI

struct Card<Content: View>: View {
    var dashed = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.primary.opacity(dashed ? 0.25 : 0.07), style: StrokeStyle(lineWidth: 1, dash: dashed ? [4, 3] : []))
            )
    }
}

struct ProviderBadge: View {
    let provider: Provider
    var size: CGFloat = 18
    var muted = false

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28)
            .fill(muted ? Color.secondary.opacity(0.3) : provider.tint)
            .frame(width: size, height: size)
            .overlay(Image(systemName: provider.symbol).font(.system(size: size * 0.55, weight: .bold)).foregroundStyle(.white))
            .accessibilityHidden(true)
    }
}

struct Bar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(color).frame(width: max(0, min(1, fraction)) * g.size.width)
            }
        }
        .frame(height: height)
    }
}

struct WindowGauge: View {
    let window: UsageWindow
    let color: Color
    let warnBelow: Int

    private var warn: Bool { window.remaining < Double(warnBelow) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(window.label) left").foregroundStyle(.secondary)
                Spacer()
                Text(Format.percent(window.remaining))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(warn ? Color.orange : Color.primary)
            }
            .font(.system(size: 11))
            Bar(fraction: window.remaining / 100, color: warn ? .orange : color)
            // Always one line here so side-by-side gauges keep their bars level.
            Text(Format.reset(window.resetsAt) ?? "not started yet")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The 4-character account label. Click to rename in place.
struct LabelTag: View {
    let accountId: String
    @ObservedObject var settings: AppSettings
    @State private var editing = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        if editing {
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 10, weight: .bold))
                .frame(width: 40)
                .padding(.horizontal, 6)
                .frame(height: 20)
                .background(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: 1.5))
                .focused($focused)
                .onAppear { focused = true }
                .onChange(of: text) { _, v in
                    let c = String(v.uppercased().filter { !$0.isWhitespace }.prefix(4))
                    if c != v { text = c }
                }
                .onSubmit(commit)
                .onChange(of: focused) { _, f in if !f { commit() } }
                .accessibilityLabel("Account label")
        } else {
            Button {
                text = settings.label(for: accountId)
                editing = true
            } label: {
                HStack(spacing: 4) {
                    Text(settings.label(for: accountId)).font(.system(size: 10, weight: .bold)).kerning(0.4)
                    Image(systemName: "pencil").font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 6)
                .frame(height: 20)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.18)))
            }
            .buttonStyle(.plain)
            .help("Rename label (max 4 characters)")
            .accessibilityLabel("Rename label \(settings.label(for: accountId))")
        }
    }

    private func commit() {
        guard editing else { return }
        settings.setLabel(text, for: accountId)
        editing = false
    }
}
