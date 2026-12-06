import AppKit
import AVFoundation
import Carbon.HIToolbox
import ApplicationServices
import CoreGraphics
import SwiftUI

private let keychainService = "Claude Code-credentials"
private let clientID = "9d1c250a-e61b-44d9-88ed-5944d1962f5e"
private let streamBase = ProcessInfo.processInfo.environment["VOICE_STREAM_BASE_URL"] ?? "wss://api.anthropic.com"
private let hotKeySignature: OSType = 0x4F50564F

final class LevelBars: NSView {
    var level: CGFloat = 0
    var phase: CGFloat = 0
    private var timer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.phase += 0.22
            self?.needsDisplay = true
        }
    }
    func stop() { timer?.invalidate(); timer = nil }

    override func draw(_ dirtyRect: NSRect) {
        let count = 21
        let gap: CGFloat = 5
        let barWidth = max(3, (bounds.width - gap * CGFloat(count - 1)) / CGFloat(count))
        for i in 0..<count {
            let wave = 0.45 + 0.55 * abs(sin(phase + CGFloat(i) * 1.37))
            let h = max(3, bounds.height * (0.12 + level * wave))
            let x = CGFloat(i) * (barWidth + gap)
            let y = (bounds.height - h) / 2
            let rect = NSRect(x: x, y: y, width: barWidth, height: h)
            let path = NSBezierPath(roundedRect: rect, xRadius: barWidth / 2, yRadius: barWidth / 2)
            NSColor(calibratedRed: 1.0, green: 0.36 + 0.25 * (1 - level), blue: 0.42, alpha: 0.55 + 0.45 * level).setFill()
            path.fill()
        }
    }
}

final class HUDView: NSView {
    let dot = NSView()
    let title = NSTextField(labelWithString: "Connecting")
    let timerLabel = NSTextField(labelWithString: "0:00")
    let transcript = NSTextField(labelWithString: "Waiting for audio…")
    let bars = LevelBars()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 18
        layer?.backgroundColor = NSColor(calibratedWhite: 0.06, alpha: 0.86).cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(calibratedWhite: 1, alpha: 0.14).cgColor
        layer?.masksToBounds = true

        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.backgroundColor = NSColor.systemOrange.cgColor

        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = .white
        timerLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        timerLabel.textColor = NSColor(calibratedWhite: 1, alpha: 0.6)
        transcript.font = .systemFont(ofSize: 12.5)
        transcript.textColor = NSColor(calibratedWhite: 1, alpha: 0.78)
        transcript.lineBreakMode = .byTruncatingTail
        transcript.maximumNumberOfLines = 2
        transcript.cell?.wraps = true

        for v in [dot, title, timerLabel, transcript, bars] { addSubview(v) }
        dot.frame = NSRect(x: 18, y: 100, width: 8, height: 8)
        title.frame = NSRect(x: 34, y: 94, width: 240, height: 20)
        timerLabel.frame = NSRect(x: 300, y: 95, width: 58, height: 18)
        timerLabel.alignment = .right
        bars.frame = NSRect(x: 18, y: 40, width: 344, height: 44)
        transcript.frame = NSRect(x: 18, y: 14, width: 344, height: 22)
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class HUDWindow: NSPanel {
    let view = HUDView(frame: NSRect(x: 0, y: 0, width: 380, height: 132))
    private var timer: Timer?
    private var startedAt = Date()

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 380, height: 132), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        ignoresMouseEvents = true
        contentView = view
    }

    func present() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = screen.visibleFrame
        setFrameOrigin(NSPoint(x: frame.midX - self.frame.width / 2, y: frame.minY + 110))
        orderFrontRegardless()
    }

    func setPhase(_ phase: String, active: Bool) {
        view.title.stringValue = phase
        view.dot.layer?.backgroundColor = (active ? NSColor.systemRed : NSColor.systemOrange).cgColor
    }

    func beginTimer() {
        startedAt = Date()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let seconds = Int(Date().timeIntervalSince(self.startedAt))
            self.view.timerLabel.stringValue = String(format: "%d:%02d", seconds / 60, seconds % 60)
        }
        view.timerLabel.stringValue = "0:00"
        view.bars.start()
    }

    func endTimer() {
        timer?.invalidate(); timer = nil
        view.bars.stop()
        view.bars.level = 0
        view.bars.needsDisplay = true
    }

    func showLevel(_ level: CGFloat) {
        view.bars.level = max(0.02, min(1, level))
    }

    func showTranscript(_ text: String) {
        view.transcript.stringValue = text.isEmpty ? "Listening…" : text
    }

    func dismiss(after delay: TimeInterval = 0.9) {
        endTimer()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.timer == nil else { return }
            self.orderOut(nil)
        }
    }
}

final class VoiceClient: NSObject, ObservableObject {
    enum State { case idle, connecting, recording, stopping }

    private let statusItem: NSStatusItem
    private let hud = HUDWindow()
    private var lastHudUpdate = Date.distantPast
    private let session = URLSession(configuration: .default)
    private var socket: URLSessionWebSocketTask?
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var keepAlive: Timer?
    private var savedClipboard: String?
    private var targetApp: NSRunningApplication?
    private var currentLine = ""
    @Published private(set) var state: State = .idle
    @Published var liveText = ""
    @Published var accessibilityTrusted = AXIsProcessTrusted()
    @Published var micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    private var sessionPastes = true
    private var pastedThisSession = false
    private var clipboardSaved = false
    private var pasteGeneration = 0
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var activationObserver: NSObjectProtocol?
    private var lastExternalApp: NSRunningApplication?

    init(statusItem: NSStatusItem) {
        self.statusItem = statusItem
        super.init()
        let me = NSRunningApplication.current.processIdentifier
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != me else { return }
            self?.lastExternalApp = app
        }
    }

    deinit {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    var isBusy: Bool { state != .idle }

    var statusText: String {
        switch state {
        case .idle: return "Ready"
        case .connecting: return "Connecting…"
        case .recording: return "Listening"
        case .stopping: return "Finishing…"
        }
    }

    func refreshPermissions() {
        let trusted = AXIsProcessTrusted()
        if trusted != accessibilityTrusted { accessibilityTrusted = trusted }
        let mic = AVCaptureDevice.authorizationStatus(for: .audio)
        if mic != micStatus { micStatus = mic }
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func requestMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in DispatchQueue.main.async { self?.refreshPermissions() } }
        } else {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        }
    }

    func toggle() {
        state == .idle ? start() : stop()
    }

    private func setState(_ newState: State, title: String? = nil) {
        state = newState
        let symbol: String
        switch newState {
        case .idle: symbol = "mic"
        case .connecting: symbol = "waveform"
        case .recording: symbol = "mic.fill"
        case .stopping: symbol = "ellipsis"
        }
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        statusItem.button?.toolTip = title ?? "OpenVoice"
        switch newState {
        case .idle:
            hud.setPhase("Done", active: false)
            hud.dismiss()
        case .connecting:
            if appSettings.showHUD { hud.present() }
            hud.setPhase("Connecting…", active: false)
            hud.showTranscript("")
        case .recording:
            if appSettings.showHUD { hud.present() }
            hud.setPhase("Recording", active: true)
            hud.beginTimer()
        case .stopping:
            hud.setPhase("Finishing…", active: true)
            hud.endTimer()
        }
    }

    // MARK: - Dictation lifecycle

    /// `paste: false` is used for dictation started from inside the OpenVoice window:
    /// the text is saved and copied, but not pasted into another app.
    func start(paste: Bool = true) {
        guard state == .idle else { return }
        currentLine = ""
        liveText = ""
        sessionPastes = paste
        pastedThisSession = false
        let front = NSWorkspace.shared.frontmostApplication
        targetApp = front?.processIdentifier == NSRunningApplication.current.processIdentifier ? lastExternalApp : front
        NSLog("OpenVoice target: %@", targetApp?.localizedName ?? "nil")
        setState(.connecting, title: "Connecting…")

        Task { @MainActor in
            do {
                let token = try await freshToken()
                try await openSocket(token: token)
                guard state == .connecting else { return }
                try startCapture()
                guard state == .connecting else {
                    engine?.stop()
                    if let input = engine?.inputNode { input.removeTap(onBus: 0) }
                    engine = nil; converter = nil
                    return
                }
                setState(.recording, title: "Listening — press ⌥Space to stop")
            } catch {
                socket?.cancel(with: .normalClosure, reason: nil)
                socket = nil
                setState(.idle, title: "OpenVoice")
                showError(friendly(error))
            }
        }
    }

    func stop() {
        guard state == .recording || state == .connecting else { return }
        setState(.stopping, title: "Finishing…")
        engine?.stop()
        if let input = engine?.inputNode { input.removeTap(onBus: 0) }
        engine = nil
        converter = nil
        keepAlive?.invalidate()
        keepAlive = nil
        guard socket != nil else { return finish() }
        // Ask the server to flush, then keep the socket open so the final transcript can arrive.
        // finish() runs when the server closes the stream (receiveLoop) or after this timeout.
        Task {
            try? await sendWhenReady(.string(#"{"type":"CloseStream"}"#), timeout: 2)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.state == .stopping else { return }
            NSLog("OpenVoice stop timeout; finishing")
            self.finish()
        }
    }

    private func finish() {
        guard state != .idle else { return }
        // Paste whatever the server transcribed that never got a TranscriptEndpoint.
        let pending = currentLine.trimmingCharacters(in: .whitespacesAndNewlines)
        currentLine = ""
        if !pending.isEmpty { insert(pending) }
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        setState(.idle, title: "OpenVoice")
    }

    // MARK: - Websocket

    private func openSocket(token: String) async throws {
        var components = URLComponents(string: "\(streamBase)/api/ws/speech_to_text/voice_stream")!
        components.queryItems = [
            .init(name: "encoding", value: "linear16"),
            .init(name: "sample_rate", value: "16000"),
            .init(name: "channels", value: "1"),
            .init(name: "endpointing_ms", value: "300"),
            .init(name: "utterance_end_ms", value: "1000"),
            .init(name: "language", value: appSettings.language),
            .init(name: "use_conversation_engine", value: "true"),
            .init(name: "forward_interims", value: "typed"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("OpenVoice/0.1 (macOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("cli", forHTTPHeaderField: "x-app")
        request.setValue("cli", forHTTPHeaderField: "anthropic-client-platform")

        NSLog("OpenVoice opening socket")
        let task = session.webSocketTask(with: request)
        socket = task
        task.resume()
        defer { NSLog("OpenVoice sendWhenReady returned") }
        try await sendWhenReady(.string(#"{"type":"KeepAlive"}"#))

        keepAlive = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            self?.socket?.send(.string(#"{"type":"KeepAlive"}"#)) { _ in }
        }
        receiveLoop()
    }

    private func sendWhenReady(_ message: URLSessionWebSocketTask.Message, timeout: TimeInterval = 6) async throws {
        guard let expected = socket else {
            throw NSError(domain: "OpenVoice", code: 7, userInfo: [NSLocalizedDescriptionKey: "Could not connect to the transcription service."])
        }
        let deadline = Date().addingTimeInterval(timeout)
        var lastError: Error?
        while Date() < deadline {
            if socket !== expected {
                throw NSError(domain: "OpenVoice", code: 8, userInfo: [NSLocalizedDescriptionKey: "The connection closed while starting."])
            }
            do {
                try await expected.send(message)
                return
            } catch {
                lastError = error
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
        }
        throw lastError ?? NSError(domain: "OpenVoice", code: 9, userInfo: [NSLocalizedDescriptionKey: "Could not connect to the transcription service."])
    }

    private func friendly(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorNotConnectedToInternet {
            return "No internet connection."
        }
        if ns.domain == NSURLErrorDomain || ns.code == NSURLErrorNetworkConnectionLost || ns.code == NSURLErrorNotConnectedToInternet {
            return "Could not reach the transcription service. Check your connection and try again."
        }
        return error.localizedDescription
    }

    private func receiveLoop() {
        guard let task = socket else { return }
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                DispatchQueue.main.async {
                    // Ignore failures from a socket we already replaced or cancelled.
                    guard task === self.socket else { return }
                    switch self.state {
                    case .stopping:
                        // Expected: the server closes the stream after CloseStream.
                        NSLog("OpenVoice stream closed by server")
                        self.finish()
                    case .idle:
                        break
                    case .connecting, .recording:
                        self.stop()
                        self.showError(self.friendly(error))
                    }
                }
            case .success(let message):
                if case .string(let text) = message { self.handle(frame: text) }
                self.receiveLoop()
            }
        }
    }

    private func handle(frame: String) {
        guard let data = frame.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else { return }
        if type != "TranscriptInterim" { NSLog("OpenVoice frame: %@", type) }
        DispatchQueue.main.async {
            switch type {
            case "TranscriptText":
                if let text = json["data"] as? String { self.currentLine = text; self.liveText = text; self.hud.showTranscript(text) }
            case "TranscriptInterim":
                if let text = json["data"] as? String { self.currentLine = text; self.liveText = text; self.hud.showTranscript(text) }
            case "TranscriptEndpoint":
                let line = self.currentLine
                self.currentLine = ""
                self.liveText = ""
                if !line.isEmpty { self.insert(line) }
                self.hud.showTranscript("")
            case "TranscriptError":
                self.showError(json["description"] as? String ?? json["error_code"] as? String ?? "Transcription error")
            default:
                break
            }
        }
    }

    // MARK: - Audio

    private func startCapture() throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.inputFormat(forBus: 0)
        guard let outputFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            throw NSError(domain: "OpenVoice", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not configure audio conversion."])
        }
        self.converter = converter
        self.engine = engine

        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            guard let self, let converter = self.converter else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * 16_000.0 / inputFormat.sampleRate)
            guard capacity > 0, let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }
            var supplied = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                if supplied { status.pointee = .noDataNow; return nil }
                supplied = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, output.frameLength > 0, let samples = output.int16ChannelData?[0] else { return }
            let frames = Int(output.frameLength)
            var sum = 0.0
            for i in 0..<frames {
                let sample = Double(samples[i]) / 32768.0
                sum += sample * sample
            }
            let db = 20 * log10(max(sqrt(sum / Double(frames)), 0.00001))
            let level = CGFloat(max(0, min(1, (db + 55) / 45)))
            let now = Date()
            if now.timeIntervalSince(self.lastHudUpdate) > 0.033 {
                self.lastHudUpdate = now
                DispatchQueue.main.async { self.hud.showLevel(level) }
            }
            let chunk = Data(bytes: samples, count: frames * MemoryLayout<Int16>.size)
            if self.socket != nil {
                self.socket?.send(.data(chunk)) { _ in }
            }
        }
        NSLog("OpenVoice starting audio engine")
        try engine.start()
        NSLog("OpenVoice audio engine started")
    }

    // MARK: - Text insertion

    private func saveClipboard() -> String? { NSPasteboard.general.string(forType: .string) }
    private func restoreClipboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let saved = savedClipboard { pasteboard.setString(saved, forType: .string) }
    }

    private func insert(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        appStore.add(Transcript(text: clean, date: Date(), app: sessionPastes ? targetApp?.localizedName : nil))
        let shouldPaste = sessionPastes && appSettings.autoPaste && AXIsProcessTrusted()
        NSLog("OpenVoice final (paste=%d target=%@): %@", shouldPaste ? 1 : 0, targetApp?.localizedName ?? "nil", clean)

        let pasteboard = NSPasteboard.general
        if shouldPaste && !clipboardSaved {
            savedClipboard = saveClipboard()
            clipboardSaved = true
        }
        // Utterances after the first in one session need a separating space.
        let out = shouldPaste && pastedThisSession ? " " + clean : clean
        pastedThisSession = true
        pasteboard.clearContents()
        pasteboard.setString(out, forType: .string)
        guard shouldPaste else {
            statusItem.button?.toolTip = AXIsProcessTrusted() ? "Copied to clipboard" : "Copied to clipboard — grant Accessibility to paste"
            return
        }
        pasteWhenTargetFrontmost(attempt: 0)
    }

    private func pasteWhenTargetFrontmost(attempt: Int) {
        guard let target = targetApp else { return postPaste() }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != target.processIdentifier {
            if attempt >= 20 { return postPaste() }
            let ok = target.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
            if attempt == 0 || attempt == 5 {
                NSLog("OpenVoice activate %@ -> %d", target.localizedName ?? "nil", ok ? 1 : 0)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                self.pasteWhenTargetFrontmost(attempt: attempt + 1)
            }
            return
        }
        postPaste()
    }

    private func postPaste() {
        NSLog("OpenVoice paste frontmost: %@", NSWorkspace.shared.frontmostApplication?.localizedName ?? "nil")
        let source = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
        down?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        up?.flags = .maskCommand
        up?.post(tap: .cghidEventTap)

        pasteGeneration += 1
        let generation = pasteGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            // A newer paste owns the clipboard now; let it do the restore.
            guard generation == self.pasteGeneration else { return }
            self.restoreClipboard()
            self.savedClipboard = nil
            self.clipboardSaved = false
        }
    }

    // MARK: - Token

    private func readCredentials() throws -> [String: Any] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", keychainService, "-w"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var auth = json["claudeAiOauth"] as? [String: Any] else {
            throw NSError(domain: "OpenVoice", code: 2, userInfo: [NSLocalizedDescriptionKey: "No Claude Code login found. Run `claude auth login` first."])
        }
        auth["__root"] = json
        return auth
    }

    private func writeCredentials(_ root: [String: Any]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["add-generic-password", "-U", "-s", keychainService, "-a", NSUserName(), "-w"]
        let data = try JSONSerialization.data(withJSONObject: root)
        process.arguments?.append(String(data: data, encoding: .utf8)!)
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "OpenVoice", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not update stored login."])
        }
    }

    private func freshToken() async throws -> String {
        var auth = try readCredentials()
        guard let root = auth.removeValue(forKey: "__root") as? [String: Any] else {
            throw NSError(domain: "OpenVoice", code: 4, userInfo: [NSLocalizedDescriptionKey: "Stored login is unreadable."])
        }
        let expiresAt = auth["expiresAt"] as? Double ?? 0
        if expiresAt > Date().timeIntervalSince1970 * 1000 + 60_000, let token = auth["accessToken"] as? String {
            return token
        }
        guard let refresh = auth["refreshToken"] as? String else {
            throw NSError(domain: "OpenVoice", code: 5, userInfo: [NSLocalizedDescriptionKey: "Login expired. Run `claude auth login`."])
        }

        var request = URLRequest(url: URL(string: "https://platform.claude.com/v1/oauth/token")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("OpenVoice/0.1 (macOS)", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "grant_type": "refresh_token", "refresh_token": refresh, "client_id": clientID,
        ])
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String else {
            throw NSError(domain: "OpenVoice", code: 6, userInfo: [NSLocalizedDescriptionKey: "Login refresh failed. Run `claude auth login`."])
        }
        auth["accessToken"] = access
        if let rotated = json["refresh_token"] as? String { auth["refreshToken"] = rotated }
        let now = Date().timeIntervalSince1970 * 1000
        if let lifetime = json["expires_in"] as? Double { auth["expiresAt"] = now + lifetime * 1000 }
        if let lifetime = json["refresh_token_expires_in"] as? Double { auth["refreshTokenExpiresAt"] = now + lifetime * 1000 }
        if let scope = json["scope"] as? String { auth["scopes"] = scope.split(separator: " ").map(String.init) }
        var merged = root
        merged["claudeAiOauth"] = auth
        try writeCredentials(merged)
        return access
    }

    // MARK: - UI helpers

    func requestPermissions() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in DispatchQueue.main.async { self?.refreshPermissions() } }
        }
        if !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
    }

    private func showError(_ message: String) {
        statusItem.button?.toolTip = message
        let alert = NSAlert()
        alert.messageText = "OpenVoice"
        alert.informativeText = message
        alert.runModal()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var client: VoiceClient!
    private var window: NSWindow?
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?
    private var toggleItem: NSMenuItem!
    private var openItem: NSMenuItem!
    private var copyLastItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "mic", accessibilityDescription: "OpenVoice")
        client = VoiceClient(statusItem: statusItem)

        buildMainMenu()
        buildStatusMenu()

        installHotKeyHandler()
        appSettings.onShortcutsChanged = { [weak self] in self?.registerHotKeys() }
        registerHotKeys()

        client.requestPermissions()
        showWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            switch url.host {
            case "start": if !client.isBusy { client.start() }
            case "stop": client.stop()
            case "open": showWindow()
            default: client.toggle()
            }
        }
    }

    // MARK: Window

    func showWindow() {
        if window == nil {
            let host = NSHostingController(rootView: RootView(client: client, store: appStore, settings: appSettings))
            host.sizingOptions = []
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 780, height: 540)
            w.setContentSize(NSSize(width: 960, height: 660))
            w.center()
            w.setFrameAutosaveName("OpenVoiceMainWindow")
            w.delegate = self
            window = w
        }
        // A regular app gets a Dock icon, menu bar and working ⌘C/⌘V while the window is open.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: Menus

    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        appMenu.addItem(withTitle: "About OpenVoice", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide OpenVoice", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit OpenVoice", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit"); editItem.submenu = edit
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let windowItem = NSMenuItem(); main.addItem(windowItem)
        let win = NSMenu(title: "Window"); windowItem.submenu = win
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        NSApp.mainMenu = main
    }

    private func buildStatusMenu() {
        let menu = NSMenu()
        menu.delegate = self
        openItem = NSMenuItem(title: "Open OpenVoice", action: #selector(openWindow), keyEquivalent: "")
        toggleItem = NSMenuItem(title: "Start Dictation", action: #selector(toggle), keyEquivalent: "")
        copyLastItem = NSMenuItem(title: "Copy Last Transcript", action: #selector(copyLast), keyEquivalent: "")
        let quit = NSMenuItem(title: "Quit OpenVoice", action: #selector(quit), keyEquivalent: "q")
        for item in [openItem!, toggleItem!, copyLastItem!, quit] { item.target = self }
        menu.addItem(openItem)
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        menu.addItem(copyLastItem)
        menu.addItem(.separator())
        menu.addItem(quit)
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        toggleItem.title = (client.isBusy ? "Stop Dictation" : "Start Dictation") + "    " + appSettings.toggleShortcut.display
        openItem.title = "Open OpenVoice    " + appSettings.openShortcut.display
        copyLastItem.isEnabled = !appStore.items.isEmpty
    }

    @objc private func openWindow() { showWindow() }
    @objc private func toggle() { client.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func copyLast() {
        guard let last = appStore.items.first else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(last.text, forType: .string)
    }

    // MARK: Hotkeys

    private func installHotKeyHandler() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, userData in
            guard let userData, let event else { return noErr }
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let id = hotKeyID.id
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                if id == 2 { delegate.showWindow() } else { delegate.client.toggle() }
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
    }

    private func registerHotKeys() {
        for ref in hotKeyRefs { UnregisterEventHotKey(ref) }
        hotKeyRefs = []
        // While the user is recording a new shortcut, global hotkeys must not swallow the keypress.
        guard !appSettings.recordingShortcut else { return }

        func register(_ shortcut: Shortcut, id: UInt32) -> Bool {
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: hotKeySignature, id: id),
                                             GetApplicationEventTarget(), 0, &ref)
            guard status == noErr, let ref else {
                NSLog("OpenVoice failed to register %@ (status %d)", shortcut.display, status)
                return false
            }
            hotKeyRefs.append(ref)
            return true
        }
        let toggleOK = register(appSettings.toggleShortcut, id: 1)
        let openOK = register(appSettings.openShortcut, id: 2)
        if appSettings.toggleOK != toggleOK { appSettings.toggleOK = toggleOK }
        if appSettings.openOK != openOK { appSettings.openOK = openOK }
    }
}

if CommandLine.arguments.contains("--trustcheck") { print(AXIsProcessTrusted()); exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
