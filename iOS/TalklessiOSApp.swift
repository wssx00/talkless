#if os(iOS)
import AVFoundation
import SwiftUI
import TalklessCore

/// Base lista para el target iOS de Talkless en Xcode.
/// Comparte 100% de TalklessCore (modelos, Parakeet Ultra CoreML, Apple Speech, IA, diccionario y snippets).
@main
struct TalklessiOSApp: App {
    @StateObject private var model = TalklessiOSController()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                VStack(spacing: 24) {
                    VStack(spacing: 6) {
                        Image(systemName: "waveform")
                            .font(.system(size: 40, weight: .bold))
                            .foregroundStyle(.blue)
                        Text(AppInfo.name)
                            .font(.largeTitle.bold())
                        Text(AppInfo.fullCredit)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        model.toggleRecording()
                    } label: {
                        Label(
                            model.state == .recording ? "Detener dictado" : "Hablar ahora",
                            systemImage: model.state == .recording ? "stop.circle.fill" : "mic.circle.fill"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(model.state == .recording ? .red : .blue)
                    .padding(.horizontal)

                    List(model.history) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.finalText)
                            Text("\(item.wordCount) palabras · \(item.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.top, 20)
                .navigationTitle("Talkless")
            }
        }
    }
}

@MainActor
final class TalklessiOSController: ObservableObject {
    @Published var state: DictationState = .idle
    @Published var history: [TranscriptionRecord] = []
    @Published var settings: AppSettings

    private let storage = StorageService(appGroupIdentifier: AppInfo.appGroupIdentifier)
    private var recorder: AVAudioRecorder?
    private var recordingURL: URL?
    private var startedAt: Date?

    init() {
        self.settings = storage.loadSettings()
        self.history = storage.loadHistory()
    }

    func toggleRecording() {
        if state == .recording {
            stopAndTranscribe()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
        try? session.setActive(true)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("talkless-ios-\(UUID().uuidString).wav")
        let recSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false
        ]
        if let rec = try? AVAudioRecorder(url: url, settings: recSettings) {
            rec.record()
            recorder = rec
            recordingURL = url
            startedAt = Date()
            state = .recording
        }
    }

    private func stopAndTranscribe() {
        recorder?.stop()
        recorder = nil
        guard let url = recordingURL else { state = .idle; return }
        let duration = Date().timeIntervalSince(startedAt ?? Date())
        state = .transcribing

        Task {
            defer { try? FileManager.default.removeItem(at: url) }
            let engine = TranscriptionEngineFactory.make(for: settings)
            do {
                let raw = try await engine.transcribe(audioFileURL: url, localeIdentifier: settings.localeIdentifier)
                var text = VoiceCommandProcessor.apply(to: raw, enabled: settings.voiceCommandsEnabled)
                text = DictionaryReplacer.apply(settings.dictionaryReplacements, to: text)
                text = VoiceSnippetExpander.apply(settings.voiceSnippets, to: text)
                if settings.aiProvider != .disabled {
                    let ai = AIPostProcessorFactory.make(for: settings.aiProvider)
                    text = (try? await ai.process(text: text, settings: settings)) ?? text
                }
                let rec = TranscriptionRecord(
                    rawText: raw,
                    finalText: text,
                    durationSeconds: duration,
                    engine: settings.selectedEngine,
                    sourceName: "iPhone",
                    platform: .iphone
                )
                history.insert(rec, at: 0)
                storage.saveHistory(history)
                state = .idle
            } catch {
                state = .error(error.localizedDescription)
            }
        }
    }
}
#endif
