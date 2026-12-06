import AppKit
import AVFoundation
import Carbon.HIToolbox
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Theme

enum Theme {
    static let accent = Color(red: 1.0, green: 0.36, blue: 0.42)
    static let accent2 = Color(red: 1.0, green: 0.56, blue: 0.36)
    static var gradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static let cardFill = Color.primary.opacity(0.04)
    static let cardStroke = Color.primary.opacity(0.08)
}

enum Page: String, CaseIterable, Identifiable {
    case history = "History"
    case settings = "Settings"
    var id: String { rawValue }
    var icon: String { self == .history ? "text.bubble" : "gearshape" }
}

// MARK: - Root

struct RootView: View {
    @ObservedObject var client: VoiceClient
    @ObservedObject var store: TranscriptStore
    @ObservedObject var settings: Settings
    @State private var page: Page = .history

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(client: client, store: store, settings: settings, page: $page)
                .frame(width: 224)
            Divider().ignoresSafeArea()
            Group {
                switch page {
                case .history:
                    HistoryView(client: client, store: store, settings: settings, openSettings: { page = .settings })
                case .settings:
                    SettingsView(client: client, store: store, settings: settings)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 780, minHeight: 540)
        .background { Color(nsColor: .windowBackgroundColor).ignoresSafeArea() }
    }
}

// MARK: - Logo

/// The app icon: coral gradient tile with seven waveform bars (same geometry as assets/logo.svg).
struct LogoMark: View {
    private let heights: [CGFloat] = [190, 390, 590, 750, 590, 390, 190]

    var body: some View {
        GeometryReader { geo in
            let u = geo.size.width / 1024
            ZStack {
                RoundedRectangle(cornerRadius: 229 * u, style: .continuous).fill(Theme.gradient)
                HStack(spacing: 38 * u) {
                    ForEach(heights.indices, id: \.self) { i in
                        Capsule().fill(Color.white.opacity(0.97)).frame(width: 66 * u, height: heights[i] * u)
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @ObservedObject var client: VoiceClient
    @ObservedObject var store: TranscriptStore
    @ObservedObject var settings: Settings
    @Binding var page: Page

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                LogoMark()
                    .frame(width: 34, height: 34)
                    .shadow(color: Theme.accent.opacity(0.35), radius: 8, y: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text("OpenVoice").font(.system(size: 15, weight: .semibold))
                    Text("Dictate anywhere").font(.caption).foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 3) {
                ForEach(Page.allCases) { p in
                    NavRow(page: p, selected: page == p, badge: p == .history ? store.items.count : nil) { page = p }
                }
            }

            Spacer()
            RecorderCard(client: client, settings: settings)
        }
        .padding(16)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { Rectangle().fill(.regularMaterial).ignoresSafeArea() }
    }
}

struct NavRow: View {
    let page: Page
    let selected: Bool
    let badge: Int?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: page.icon).frame(width: 18)
                Text(page.rawValue)
                Spacer()
                if let badge, badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.1)))
                }
            }
            .font(.system(size: 13, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.primary.opacity(0.09) : (hover ? Color.primary.opacity(0.05) : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct RecorderCard: View {
    @ObservedObject var client: VoiceClient
    @ObservedObject var settings: Settings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                StatusDot(state: client.state)
                Text(client.statusText).font(.system(size: 12, weight: .medium))
                Spacer()
            }
            Button {
                if client.isBusy { client.stop() } else { client.start(paste: false) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: client.isBusy ? "stop.fill" : "mic.fill")
                    Text(client.isBusy ? "Stop" : "Dictate here")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(client.isBusy ? AnyShapeStyle(Color.red) : AnyShapeStyle(Theme.gradient))
                }
            }
            .buttonStyle(.plain)
            .disabled(client.state == .stopping)

            HStack(spacing: 6) {
                Text("Anywhere:")
                ShortcutChip(settings.toggleShortcut.display)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.cardStroke))
    }
}

struct StatusDot: View {
    let state: VoiceClient.State
    @State private var pulse = false

    private var color: Color {
        switch state {
        case .idle: return .green
        case .connecting, .stopping: return .orange
        case .recording: return .red
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .overlay(
                Circle()
                    .stroke(color.opacity(0.6), lineWidth: 2)
                    .scaleEffect(pulse ? 2.4 : 1)
                    .opacity(pulse ? 0 : 1)
                    .opacity(state == .recording ? 1 : 0)
            )
            .onAppear {
                withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { pulse = true }
            }
    }
}

struct ShortcutChip: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(.primary)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
    }
}

// MARK: - History

struct HistoryView: View {
    @ObservedObject var client: VoiceClient
    @ObservedObject var store: TranscriptStore
    @ObservedObject var settings: Settings
    let openSettings: () -> Void
    @State private var query = ""

    private var filtered: [Transcript] {
        guard !query.isEmpty else { return store.items }
        return store.items.filter {
            $0.text.localizedCaseInsensitiveContains(query) || ($0.app ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    private var groups: [(title: String, items: [Transcript])] {
        let cal = Calendar.current
        let byDay = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.date) }
        return byDay.keys.sorted(by: >).map { day in
            (HistoryView.dayTitle(day), (byDay[day] ?? []).sorted { $0.date > $1.date })
        }
    }

    private static func dayTitle(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate(cal.isDate(day, equalTo: Date(), toGranularity: .year) ? "EEEE d MMMM" : "d MMMM yyyy")
        return f.string(from: day)
    }

    private var totalWords: Int { store.items.reduce(0) { $0 + $1.words } }
    private var todayWords: Int { store.items.filter { Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.words } }
    private var timeSaved: String {
        // Typing at ~40 wpm versus speaking at ~150 wpm.
        let minutes = Double(totalWords) * (1.0 / 40.0 - 1.0 / 150.0)
        if minutes < 1 { return "0m" }
        if minutes < 60 { return "\(Int(minutes))m" }
        return "\(Int(minutes) / 60)h \(Int(minutes) % 60)m"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("History").font(.system(size: 26, weight: .bold, design: .rounded))
                    Text("Everything you dictate is saved on this Mac.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                SearchField(text: $query).frame(width: 220)
            }

            HStack(spacing: 12) {
                StatTile(value: "\(store.items.count)", label: "Dictations", icon: "text.bubble")
                StatTile(value: "\(totalWords)", label: "Words", icon: "textformat")
                StatTile(value: "\(todayWords)", label: "Words today", icon: "sun.max")
                StatTile(value: timeSaved, label: "Time saved (est.)", icon: "bolt")
            }

            if !client.accessibilityTrusted && settings.autoPaste {
                PermissionBanner(action: openSettings)
            }
            if client.isBusy { LiveCard(client: client) }

            if store.items.isEmpty {
                EmptyState(shortcut: settings.toggleShortcut.display)
            } else if filtered.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 26)).foregroundStyle(.tertiary)
                    Text("No matches for “\(query)”").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10, pinnedViews: []) {
                        ForEach(groups, id: \.title) { group in
                            Text(group.title.uppercased())
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .tracking(0.8)
                                .padding(.top, 8)
                            ForEach(group.items) { item in
                                TranscriptRow(item: item) { store.delete(item.id) }
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 14)
    }
}

struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search", text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

struct StatTile: View {
    let value: String
    let label: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold))
                Text(label).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.secondary)
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.cardStroke))
    }
}

struct LiveCard: View {
    @ObservedObject var client: VoiceClient

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StatusDot(state: client.state).padding(.top, 5)
            VStack(alignment: .leading, spacing: 4) {
                Text(client.statusText).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                Text(client.liveText.isEmpty ? "Start speaking…" : client.liveText)
                    .font(.system(size: 14))
                    .foregroundStyle(client.liveText.isEmpty ? .tertiary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent.opacity(0.35)))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

struct PermissionBanner: View {
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("Accessibility access needed to paste").font(.system(size: 13, weight: .semibold))
                Text("Until it’s granted, transcripts are copied to your clipboard instead.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Fix in Settings", action: action).controlSize(.small)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orange.opacity(0.3)))
    }
}

struct EmptyState: View {
    let shortcut: String

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.12)).frame(width: 84, height: 84)
                Image(systemName: "mic.fill").font(.system(size: 32)).foregroundStyle(Theme.gradient)
            }
            Text("No dictations yet").font(.system(size: 17, weight: .semibold))
            HStack(spacing: 6) {
                Text("Click into any text box, press")
                ShortcutChip(shortcut)
                Text("and start talking.")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 40)
    }
}

struct IconButton: View {
    let icon: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    init(_ icon: String, help: String, action: @escaping () -> Void) {
        self.icon = icon; self.help = help; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(hover ? 0.1 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct TranscriptRow: View {
    let item: Transcript
    let onDelete: () -> Void
    @State private var hover = false
    @State private var copied = false

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        return f
    }()

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.text, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { copied = false }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.text)
                .font(.system(size: 14))
                .lineSpacing(3)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                Image(systemName: "clock").font(.system(size: 10))
                Text(TranscriptRow.timeFormatter.string(from: item.date))
                if let app = item.app {
                    Text("·")
                    Text(app)
                }
                Text("·")
                Text(item.words == 1 ? "1 word" : "\(item.words) words")
                Spacer()
                HStack(spacing: 2) {
                    IconButton(copied ? "checkmark" : "doc.on.doc", help: "Copy", action: copy)
                    IconButton("trash", help: "Delete", action: onDelete)
                }
                .opacity(hover || copied ? 1 : 0)
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(hover ? 0.065 : 0.04)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.cardStroke))
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .contextMenu {
            Button("Copy", action: copy)
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}

// MARK: - Settings

struct SettingsCard<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    init(_ title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title; self.icon = icon; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(title.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.8)
            }
            .foregroundStyle(.secondary)
            .padding(.bottom, 6)
            VStack(spacing: 0) { content }
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.cardStroke))
        }
    }
}

struct SettingRow<Trailing: View>: View {
    let title: String
    let subtitle: String?
    let trailing: Trailing

    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title; self.subtitle = subtitle; self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

struct RowDivider: View {
    var body: some View { Divider().padding(.leading, 16).opacity(0.6) }
}

struct StatusPill: View {
    let ok: Bool
    let okText: String
    let badText: String

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(ok ? Color.green : Color.orange).frame(width: 6, height: 6)
            Text(ok ? okText : badText).font(.system(size: 11.5, weight: .medium))
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Capsule().fill((ok ? Color.green : Color.orange).opacity(0.14)))
    }
}

struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut
    let other: Shortcut
    let registered: Bool
    @ObservedObject var settings: Settings
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Button { recording ? stop() : begin() } label: {
                    Text(recording ? "Press shortcut…" : shortcut.display)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .frame(minWidth: 116)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(recording ? Theme.accent.opacity(0.16) : Color.primary.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(recording ? Theme.accent : Color.primary.opacity(0.12), lineWidth: recording ? 1.5 : 1))
                }
                .buttonStyle(.plain)
                if recording {
                    Button("Cancel") { stop() }.controlSize(.small)
                }
            }
            if !registered && !recording {
                Text("Couldn’t register — try another combination")
                    .font(.caption2).foregroundStyle(.red)
            } else if recording {
                Text("Hold a modifier (⌃ ⌥ ⇧ ⌘) and press a key · Esc cancels")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .onDisappear { stop() }
    }

    private func begin() {
        recording = true
        settings.recordingShortcut = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape { stop(); return nil }
            guard let candidate = Shortcut(event: event), candidate != other else {
                NSSound.beep()
                return nil
            }
            shortcut = candidate
            stop()
            return nil
        }
    }

    private func stop() {
        if recording { recording = false }
        if settings.recordingShortcut { settings.recordingShortcut = false }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

struct SettingsView: View {
    @ObservedObject var client: VoiceClient
    @ObservedObject var store: TranscriptStore
    @ObservedObject var settings: Settings
    @State private var confirmClear = false
    private let poll = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    private var storagePath: String {
        store.fileURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "OpenVoice transcripts.md"
        if panel.runModal() == .OK, let url = panel.url {
            try? store.markdown().write(to: url, atomically: true, encoding: .utf8)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Settings").font(.system(size: 26, weight: .bold, design: .rounded))
                    Text("Shortcuts, dictation behavior and permissions.").font(.callout).foregroundStyle(.secondary)
                }

                SettingsCard("Shortcuts", icon: "command") {
                    SettingRow("Start / stop dictation", subtitle: "Works in any app. Press once to start, again to stop.") {
                        ShortcutRecorder(shortcut: $settings.toggleShortcut, other: settings.openShortcut,
                                         registered: settings.toggleOK, settings: settings)
                    }
                    RowDivider()
                    SettingRow("Open OpenVoice", subtitle: "Bring this window to the front.") {
                        ShortcutRecorder(shortcut: $settings.openShortcut, other: settings.toggleShortcut,
                                         registered: settings.openOK, settings: settings)
                    }
                    RowDivider()
                    SettingRow("Reset to defaults") {
                        Button("Reset") {
                            settings.toggleShortcut = .toggleDefault
                            settings.openShortcut = .openDefault
                        }
                        .controlSize(.small)
                        .disabled(settings.toggleShortcut == .toggleDefault && settings.openShortcut == .openDefault)
                    }
                }

                SettingsCard("Dictation", icon: "mic") {
                    SettingRow("Paste into the active app", subtitle: "Off keeps text on the clipboard and only saves it here.") {
                        Toggle("", isOn: $settings.autoPaste).labelsHidden().toggleStyle(.switch).tint(Theme.accent)
                    }
                    RowDivider()
                    SettingRow("Floating indicator", subtitle: "Show the recording bar while you dictate.") {
                        Toggle("", isOn: $settings.showHUD).labelsHidden().toggleStyle(.switch).tint(Theme.accent)
                    }
                    RowDivider()
                    SettingRow("Language") {
                        Picker("", selection: $settings.language) {
                            ForEach(Settings.languages, id: \.code) { Text($0.name).tag($0.code) }
                        }
                        .labelsHidden()
                        .frame(width: 140)
                    }
                }

                SettingsCard("Permissions", icon: "lock.shield") {
                    SettingRow("Accessibility", subtitle: "Lets OpenVoice press ⌘V to paste for you.") {
                        HStack(spacing: 10) {
                            StatusPill(ok: client.accessibilityTrusted, okText: "Granted", badText: "Not granted")
                            if !client.accessibilityTrusted {
                                Button("Grant") { client.requestAccessibility() }.controlSize(.small)
                            }
                        }
                    }
                    RowDivider()
                    SettingRow("Microphone", subtitle: "Needed to hear you. Audio is sent to Anthropic for transcription.") {
                        HStack(spacing: 10) {
                            StatusPill(ok: client.micStatus == .authorized, okText: "Granted",
                                       badText: client.micStatus == .notDetermined ? "Not asked" : "Denied")
                            if client.micStatus != .authorized {
                                Button("Grant") { client.requestMicrophone() }.controlSize(.small)
                            }
                        }
                    }
                }

                SettingsCard("Data", icon: "internaldrive") {
                    SettingRow("Saved on this Mac", subtitle: "\(store.items.count) transcripts · \(storagePath)") {
                        HStack(spacing: 8) {
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.fileURL]) }
                            Button("Export…", action: export).disabled(store.items.isEmpty)
                        }
                        .controlSize(.small)
                    }
                    RowDivider()
                    SettingRow("Clear history", subtitle: "Permanently deletes every saved transcript.") {
                        Button("Clear…", role: .destructive) { confirmClear = true }
                            .controlSize(.small)
                            .disabled(store.items.isEmpty)
                    }
                }

                Text("OpenVoice 0.2")
                    .font(.caption).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 20)
            }
            .padding(.horizontal, 28)
            .padding(.top, 14)
        }
        .scrollIndicators(.hidden)
        .onReceive(poll) { _ in client.refreshPermissions() }
        .onAppear { client.refreshPermissions() }
        .confirmationDialog("Delete all \(store.items.count) transcripts?", isPresented: $confirmClear) {
            Button("Delete All", role: .destructive) { store.clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can’t be undone.")
        }
    }
}
