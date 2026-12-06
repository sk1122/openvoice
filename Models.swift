import AppKit
import Carbon.HIToolbox
import Foundation

// MARK: - Transcript storage

struct Transcript: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    var date: Date
    var app: String?

    var words: Int { text.split { $0.isWhitespace || $0.isNewline }.count }
}

/// Persists every dictation to ~/Library/Application Support/OpenVoice/transcripts.json
final class TranscriptStore: ObservableObject {
    @Published private(set) var items: [Transcript] = []
    private let url: URL
    private let maxItems = 5000

    var folder: URL { url.deletingLastPathComponent() }
    var fileURL: URL { url }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("OpenVoice", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("transcripts.json")
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([Transcript].self, from: data) {
            items = decoded.sorted { $0.date > $1.date }
        } else {
            // Never silently overwrite a file we could not read.
            let backup = url.deletingLastPathComponent().appendingPathComponent("transcripts.corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: backup)
            NSLog("OpenVoice could not read transcripts.json; moved to %@", backup.lastPathComponent)
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(items) else { return }
        do { try data.write(to: url, options: .atomic) } catch { NSLog("OpenVoice save failed: %@", error.localizedDescription) }
    }

    func add(_ transcript: Transcript) {
        items.insert(transcript, at: 0)
        if items.count > maxItems { items.removeLast(items.count - maxItems) }
        save()
    }

    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func clear() {
        items = []
        save()
    }

    func markdown() -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return "# OpenVoice transcripts\n\n" + items.map { item in
            let source = item.app.map { " · \($0)" } ?? ""
            return "## \(formatter.string(from: item.date))\(source)\n\n\(item.text)\n"
        }.joined(separator: "\n")
    }
}

// MARK: - Shortcuts

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32 // Carbon modifier mask
    var label: String

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + label
    }

    static let toggleDefault = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), label: "Space")
    static let openDefault = Shortcut(keyCode: UInt32(kVK_ANSI_O), modifiers: UInt32(optionKey | shiftKey), label: "O")
}

extension Shortcut {
    private static let special: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// Builds a shortcut from a key event. Requires at least one modifier.
    init?(event: NSEvent) {
        var mods: UInt32 = 0
        let flags = event.modifierFlags
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        guard mods != 0 else { return nil }
        keyCode = UInt32(event.keyCode)
        modifiers = mods
        label = Shortcut.special[Int(event.keyCode)] ?? (event.charactersIgnoringModifiers ?? "?").uppercased()
    }
}

// MARK: - Settings

final class Settings: ObservableObject {
    private let defaults = UserDefaults.standard
    var onShortcutsChanged: (() -> Void)?

    @Published var toggleShortcut: Shortcut {
        didSet { Settings.write(toggleShortcut, key: "toggleShortcut"); onShortcutsChanged?() }
    }
    @Published var openShortcut: Shortcut {
        didSet { Settings.write(openShortcut, key: "openShortcut"); onShortcutsChanged?() }
    }
    /// True while a shortcut is being recorded, so global hotkeys do not swallow the keypress.
    @Published var recordingShortcut = false {
        didSet { onShortcutsChanged?() }
    }
    @Published var toggleOK = true
    @Published var openOK = true

    @Published var autoPaste: Bool {
        didSet { defaults.set(autoPaste, forKey: "autoPaste") }
    }
    @Published var showHUD: Bool {
        didSet { defaults.set(showHUD, forKey: "showHUD") }
    }
    @Published var language: String {
        didSet { defaults.set(language, forKey: "language") }
    }

    static let languages: [(code: String, name: String)] = [
        ("en", "English"), ("es", "Spanish"), ("fr", "French"), ("de", "German"),
        ("pt", "Portuguese"), ("it", "Italian"), ("ja", "Japanese"), ("hi", "Hindi"),
    ]

    init() {
        toggleShortcut = Settings.read(key: "toggleShortcut") ?? .toggleDefault
        openShortcut = Settings.read(key: "openShortcut") ?? .openDefault
        autoPaste = defaults.object(forKey: "autoPaste") as? Bool ?? true
        showHUD = defaults.object(forKey: "showHUD") as? Bool ?? true
        language = defaults.string(forKey: "language") ?? "en"
    }

    private static func read(key: String) -> Shortcut? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Shortcut.self, from: data)
    }

    private static func write(_ shortcut: Shortcut, key: String) {
        if let data = try? JSONEncoder().encode(shortcut) { UserDefaults.standard.set(data, forKey: key) }
    }
}

let appSettings = Settings()
let appStore = TranscriptStore()
