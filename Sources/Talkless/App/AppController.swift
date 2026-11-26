import AppKit
import Foundation
import UniformTypeIdentifiers

enum HistoryExportFormat: String, CaseIterable, Identifiable {
    case markdown = "Markdown (.md)"
    case csv = "CSV (.csv)"
    case json = "JSON (.json)"

    var id: String { rawValue }
    var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .csv: return "csv"
        case .json: return "json"
        }
    }
}

@MainActor
final class AppController: ObservableObject {
    @Published var state: DictationState = .idle
    @Published var audioLevel: Float = 0
    @Published var waveformSamples: [Float] = Array(repeating: 0.0, count: 30)
    @Published var elapsedSeconds: TimeInterval = 0
    @Published var lastTranscript: String = ""
    @Published var history: [TranscriptionRecord] = [] {
        didSet {
            recomputeAnalytics()
        }
    }
    @Published var rachaMonthOffset: Int = 0 {
        didSet {
            dashboardStats = DashboardStats.compute(from: history, monthOffset: rachaMonthOffset)
        }
    }
    @Published private(set) var dashboardStats: DashboardStats = DashboardStats.compute(from: [])
    @Published private(set) var speakingHabits: SpeakingHabitsStats = SpeakingHabitsStats.compute(from: [])
    @Published var availableMicrophones: [AudioInputDevice] = []
    @Published var targetAppDisplayName: String = "Talkless"
    @Published var targetAppIcon: NSImage?
    @Published var settings: AppSettings {
        didSet {
            storage.saveSettings(settings)
            if settings.hotkey != oldValue.hotkey {
                hotkeyService.update(binding: settings.hotkey)
            }
            if settings.keyboardStatsEnabled != oldValue.keyboardStatsEnabled {
                activityTracker.setKeyboardTracking(enabled: settings.keyboardStatsEnabled)
            }
            if settings.launchAtLogin != oldValue.launchAtLogin {
                LaunchAtLoginService.setEnabled(settings.launchAtLogin)
            }
        }
    }

    let permissions = PermissionManager()
    let activityTracker = ActivityTrackerService()
    let soundService = SoundFeedbackService()

    private let audioService = AudioCaptureService()
    private let hotkeyService = GlobalHotkeyService()
    private let insertionService = TextInsertionService()
    private let mediaControl = MediaControlService()
    private let storage = StorageService()
    private var hudController: FloatingHUDController?
    private var recordingTimer: Timer?
    private var recordingStartedAt: Date?
    private var activeTargetApp: NSRunningApplication?
    private var activeTargetAppName: String?
    private var activeTargetAppBundleID: String?

    // Estado para detección automática de silencio (auto-stop)
    private var hasDetectedSpeechInSession: Bool = false
    private var lastSpeechTimestamp: Date?

    init() {
        var loadedSettings = storage.loadSettings()
        loadedSettings.launchAtLogin = LaunchAtLoginService.isEnabled
        let loadedHistory = storage.loadHistory()
        self.settings = loadedSettings
        self.history = loadedHistory
        self.dashboardStats = DashboardStats.compute(from: loadedHistory, monthOffset: 0)
        self.speakingHabits = SpeakingHabitsStats.compute(from: loadedHistory)
        self.availableMicrophones = AudioDeviceService.listInputDevices()
        self.hudController = FloatingHUDController(controller: self)
        self.activityTracker.setKeyboardTracking(enabled: loadedSettings.keyboardStatsEnabled)

        hotkeyService.start(
            binding: loadedSettings.hotkey,
            onPress: { [weak self] in
                self?.handleHotkeyPress()
            },
            onRelease: { [weak self] in
                self?.handleHotkeyRelease()
            }
        )
    }

    func refreshMicrophones() {
        availableMicrophones = AudioDeviceService.listInputDevices()
    }

    func shiftRachaMonths(by delta: Int) {
        let next = min(0, rachaMonthOffset + delta)
        rachaMonthOffset = next
    }

    func setHotkeyRecordingActive(_ active: Bool) {
        hotkeyService.setPaused(active)
    }

    private func handleHotkeyPress() {
        switch settings.triggerMode {
        case .toggle:
            // Para combinaciones normales (⌥+Espacio), activar al presionar;
            // para modificador solo (⌘ Derecha, Fn), activar al soltar para no chocar con ⌘C/⌘V.
            if settings.hotkey.kind == .keyCombo {
                toggleDictation(viaHotkey: true)
            }
        case .pushToTalk:
            if state == .idle || state.isErrorState {
                activityTracker.recordHotkeyInvocation()
                startDictation()
            }
        }
    }

    private func handleHotkeyRelease() {
        switch settings.triggerMode {
        case .toggle:
            if settings.hotkey.kind == .singleModifier {
                toggleDictation(viaHotkey: true)
            }
        case .pushToTalk:
            if state == .recording {
                stopDictationAndProcess()
            }
        }
    }

    func toggleDictation(viaHotkey: Bool = false) {
        switch state {
        case .idle, .error:
            if viaHotkey {
                activityTracker.recordHotkeyInvocation()
            } else {
                activityTracker.recordButtonInvocation()
            }
            startDictation()
        case .recording:
            stopDictationAndProcess()
        case .transcribing, .postProcessing:
            break
        }
    }

    func startDictation() {
        if let frontApp = NSWorkspace.shared.frontmostApplication {
            activeTargetApp = frontApp
            activeTargetAppName = frontApp.localizedName
            activeTargetAppBundleID = frontApp.bundleIdentifier
            targetAppDisplayName = frontApp.localizedName ?? "Talkless"
            targetAppIcon = frontApp.icon
        } else {
            activeTargetApp = nil
            activeTargetAppName = nil
            activeTargetAppBundleID = nil
            targetAppDisplayName = "Talkless"
            targetAppIcon = nil
        }

        waveformSamples = Array(repeating: 0.0, count: 30)
        hasDetectedSpeechInSession = false
        lastSpeechTimestamp = nil

        permissions.refresh()
        guard permissions.microphoneGranted else {
            Task {
                await permissions.requestMicrophone()
                if permissions.microphoneGranted {
                    startDictation()
                } else {
                    state = .error("Activa el permiso de Micrófono en Ajustes del Sistema.")
                }
            }
            return
        }

        if settings.pauseMediaWhileDictating {
            mediaControl.pauseIfPlaying()
        }

        do {
            try audioService.startRecording(inputDeviceUID: settings.selectedMicrophoneUID) { [weak self] level in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.audioLevel = level
                    self.waveformSamples.removeFirst()
                    self.waveformSamples.append(level)

                    if level > 0.10 {
                        self.hasDetectedSpeechInSession = true
                        self.lastSpeechTimestamp = Date()
                    }
                }
            }

            state = .recording
            recordingStartedAt = Date()
            elapsedSeconds = 0
            startElapsedTimer()

            hotkeyService.startEscapeCancelMonitor { [weak self] in
                self?.cancelDictation()
            }

            if settings.soundFeedbackEnabled {
                soundService.play(named: settings.startSoundName, volume: 0.40)
            }

            if settings.showFloatingHUD {
                hudController?.show()
            }
        } catch {
            mediaControl.resumeIfPaused()
            state = .error(error.localizedDescription)
        }
    }

    /// Cancela la grabación actual con Esc sin transcribir ni pegar nada.
    func cancelDictation() {
        guard state == .recording else { return }
        hotkeyService.stopEscapeCancelMonitor()
        stopElapsedTimer()
        audioLevel = 0

        if let capture = try? audioService.stopRecording() {
            try? FileManager.default.removeItem(at: capture.url)
        }

        if settings.pauseMediaWhileDictating {
            mediaControl.resumeIfPaused()
        }

        if settings.soundFeedbackEnabled {
            soundService.play(named: "Basso", volume: 0.25)
        }

        state = .idle
        hudController?.hide(after: 0)
    }

    func stopDictationAndProcess() {
        hotkeyService.stopEscapeCancelMonitor()
        stopElapsedTimer()
        audioLevel = 0

        if settings.soundFeedbackEnabled {
            soundService.play(named: settings.stopSoundName, volume: 0.45)
        }

        let capture: (url: URL, duration: TimeInterval)
        do {
            capture = try audioService.stopRecording()
        } catch {
            if settings.pauseMediaWhileDictating {
                mediaControl.resumeIfPaused()
            }
            state = .error(error.localizedDescription)
            hudController?.hide(after: 1.5)
            return
        }

        if settings.pauseMediaWhileDictating {
            mediaControl.resumeIfPaused()
        }

        Task {
            await processAudioFile(url: capture.url, duration: capture.duration, sourceName: "Micrófono", deleteAfter: true)
        }
    }

    func transcribeImportedFile(url: URL) {
        guard !state.isBusy else { return }
        if settings.showFloatingHUD {
            hudController?.show()
        }
        Task {
            await processAudioFile(url: url, duration: 0, sourceName: url.lastPathComponent, deleteAfter: false)
        }
    }

    private func processAudioFile(url: URL, duration: TimeInterval, sourceName: String, deleteAfter: Bool) async {
        defer {
            if deleteAfter {
                try? FileManager.default.removeItem(at: url)
            }
        }

        state = .transcribing
        let engine = TranscriptionEngineFactory.make(for: settings)

        do {
            let rawText = try await engine.transcribe(
                audioFileURL: url,
                localeIdentifier: settings.localeIdentifier
            )

            // 1. Aplicar diccionario personal de reemplazos
            var finalText = DictionaryReplacer.apply(settings.dictionaryReplacements, to: rawText)

            // 2. Aplicar post-procesamiento con IA si el usuario activó un proveedor
            if settings.aiProvider != .disabled {
                state = .postProcessing
                let processor = AIPostProcessorFactory.make(for: settings.aiProvider)
                if let improved = try? await processor.process(text: finalText, settings: settings),
                   !improved.isEmpty {
                    finalText = improved
                }
            }

            let record = TranscriptionRecord(
                rawText: rawText,
                finalText: finalText,
                durationSeconds: duration,
                engine: settings.selectedEngine,
                sourceName: sourceName,
                targetAppName: sourceName == "Micrófono" ? activeTargetAppName : "Archivo",
                targetAppBundleID: sourceName == "Micrófono" ? activeTargetAppBundleID : nil
            )

            lastTranscript = finalText
            history.insert(record, at: 0)
            storage.saveHistory(history)

            if sourceName == "Micrófono" {
                let outcome = insertionService.insertText(
                    finalText,
                    autoPaste: settings.autoPasteEnabled,
                    preserveClipboard: settings.preserveClipboard,
                    targetApp: activeTargetApp
                )
                switch outcome {
                case .pasted:
                    activityTracker.recordAutoPasteSuccess()
                    state = .idle
                    hudController?.hide(after: 0)
                case .copiedOnlyDisabled:
                    state = .idle
                    hudController?.hide(after: 0)
                case .copiedMissingAccessibility:
                    permissions.refresh()
                    state = .error("Copiado — activa Accesibilidad para pegar solo")
                    hudController?.hide(after: 2.6)
                }
            } else {
                activityTracker.recordFileTranscribed()
                insertionService.copyToClipboard(finalText)
                state = .idle
                hudController?.hide(after: 0.6)
            }
        } catch {
            activityTracker.recordEmptyOrFailedDictation()
            state = .error(error.localizedDescription)
            hudController?.hide(after: 2.2)
        }
    }

    func copyRecord(_ record: TranscriptionRecord) {
        activityTracker.recordHistoryCopy()
        insertionService.copyToClipboard(record.finalText)
    }

    func deleteRecord(_ record: TranscriptionRecord) {
        history.removeAll { $0.id == record.id }
        storage.saveHistory(history)
    }

    func clearHistory() {
        history.removeAll()
        storage.saveHistory(history)
    }

    func exportHistory(format: HistoryExportFormat) {
        let panel = NSSavePanel()
        panel.title = "Exportar historial de Talkless"
        panel.nameFieldStringValue = "talkless-historial.\(format.fileExtension)"
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let destination = panel.url else { return }

        let content: Data?
        switch format {
        case .json:
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            enc.dateEncodingStrategy = .iso8601
            content = try? enc.encode(history)
        case .markdown:
            var lines = ["# Historial de Talkless\n"]
            for rec in history {
                let dateStr = rec.createdAt.formatted(date: .abbreviated, time: .shortened)
                let app = rec.targetAppName ?? rec.sourceName
                lines.append("## \(dateStr) · \(app) (\(rec.wordCount) palabras)\n\(rec.finalText)\n")
            }
            content = lines.joined(separator: "\n").data(using: .utf8)
        case .csv:
            var rows = ["fecha,app,duracion_s,palabras,texto"]
            let iso = ISO8601DateFormatter()
            for rec in history {
                let escaped = rec.finalText.replacingOccurrences(of: "\"", with: "\"\"")
                let app = (rec.targetAppName ?? rec.sourceName).replacingOccurrences(of: "\"", with: "\"\"")
                rows.append("\"\(iso.string(from: rec.createdAt))\",\"\(app)\",\(Int(round(rec.durationSeconds))),\(rec.wordCount),\"\(escaped)\"")
            }
            content = rows.joined(separator: "\n").data(using: .utf8)
        }

        if let content {
            try? content.write(to: destination, options: .atomic)
        }
    }

    private func recomputeAnalytics() {
        dashboardStats = DashboardStats.compute(from: history, monthOffset: rachaMonthOffset)
        speakingHabits = SpeakingHabitsStats.compute(from: history)
    }

    private func startElapsedTimer() {
        stopElapsedTimer()
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let started = self.recordingStartedAt else { return }
                self.elapsedSeconds = Date().timeIntervalSince(started)

                // Auto-detener tras 2.2s de silencio continuo si el usuario activó esa opción
                if self.settings.autoStopOnSilenceEnabled,
                   self.state == .recording,
                   self.hasDetectedSpeechInSession,
                   let lastVoice = self.lastSpeechTimestamp,
                   Date().timeIntervalSince(lastVoice) >= 2.2 {
                    self.stopDictationAndProcess()
                }
            }
        }
    }

    private func stopElapsedTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
    }
}

private extension DictationState {
    var isErrorState: Bool {
        if case .error = self { return true }
        return false
    }
}
