import AppKit
import Foundation

@MainActor
final class AppController: ObservableObject {
    @Published var state: DictationState = .idle
    @Published var audioLevel: Float = 0
    @Published var waveformSamples: [Float] = Array(repeating: 0.0, count: 30)
    @Published var elapsedSeconds: TimeInterval = 0
    @Published var lastTranscript: String = ""
    @Published var history: [TranscriptionRecord] = [] {
        didSet {
            dashboardStats = DashboardStats.compute(from: history)
            speakingHabits = SpeakingHabitsStats.compute(from: history)
        }
    }
    @Published private(set) var dashboardStats: DashboardStats = DashboardStats.compute(from: [])
    @Published private(set) var speakingHabits: SpeakingHabitsStats = SpeakingHabitsStats.compute(from: [])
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
        }
    }

    let permissions = PermissionManager()
    let activityTracker = ActivityTrackerService()
    let soundService = SoundFeedbackService()

    private let audioService = AudioCaptureService()
    private let hotkeyService = GlobalHotkeyService()
    private let insertionService = TextInsertionService()
    private let storage = StorageService()
    private var hudController: FloatingHUDController?
    private var recordingTimer: Timer?
    private var recordingStartedAt: Date?
    private var activeTargetApp: NSRunningApplication?
    private var activeTargetAppName: String?
    private var activeTargetAppBundleID: String?

    init() {
        let loadedSettings = storage.loadSettings()
        let loadedHistory = storage.loadHistory()
        self.settings = loadedSettings
        self.history = loadedHistory
        self.dashboardStats = DashboardStats.compute(from: loadedHistory)
        self.speakingHabits = SpeakingHabitsStats.compute(from: loadedHistory)
        self.hudController = FloatingHUDController(controller: self)
        self.activityTracker.setKeyboardTracking(enabled: loadedSettings.keyboardStatsEnabled)

        hotkeyService.start(binding: loadedSettings.hotkey) { [weak self] in
            self?.toggleDictation(viaHotkey: true)
        }
    }

    func setHotkeyRecordingActive(_ active: Bool) {
        hotkeyService.setPaused(active)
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
        // Captura la aplicación activa antes de grabar para HUD, pegado automático y estadísticas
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

        do {
            try audioService.startRecording { [weak self] level in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.audioLevel = level
                    self.waveformSamples.removeFirst()
                    self.waveformSamples.append(level)
                }
            }

            state = .recording
            recordingStartedAt = Date()
            elapsedSeconds = 0
            startElapsedTimer()

            if settings.soundFeedbackEnabled {
                soundService.play(named: settings.startSoundName, volume: 0.40)
            }

            if settings.showFloatingHUD {
                hudController?.show()
            }
        } catch {
            state = .error(error.localizedDescription)
        }
    }

    func stopDictationAndProcess() {
        stopElapsedTimer()
        audioLevel = 0

        if settings.soundFeedbackEnabled {
            soundService.play(named: settings.stopSoundName, volume: 0.45)
        }

        let capture: (url: URL, duration: TimeInterval)
        do {
            capture = try audioService.stopRecording()
        } catch {
            state = .error(error.localizedDescription)
            hudController?.hide(after: 1.5)
            return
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

            var finalText = rawText
            if settings.aiProvider != .disabled {
                state = .postProcessing
                let processor = AIPostProcessorFactory.make(for: settings.aiProvider)
                finalText = try await processor.process(text: rawText, settings: settings)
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

    private func startElapsedTimer() {
        stopElapsedTimer()
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let started = self.recordingStartedAt else { return }
                self.elapsedSeconds = Date().timeIntervalSince(started)
            }
        }
    }

    private func stopElapsedTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
    }
}
