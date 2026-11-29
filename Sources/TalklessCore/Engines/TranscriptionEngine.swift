import Foundation
import Speech

/// Contrato base para cualquier motor de transcripción (Parakeet Ultra CoreML, Apple Speech, API cloud).
public protocol TranscriptionEngine: Sendable {
    var kind: TranscriptionEngineKind { get }
    func transcribe(audioFileURL: URL, localeIdentifier: String) async throws -> String
}

public enum TranscriptionError: LocalizedError {
    case recognizerUnavailable(String)
    case permissionDenied
    case notConfigured(String)
    case emptyTranscript

    public var errorDescription: String? {
        switch self {
        case .recognizerUnavailable(let locale):
            return "El motor de reconocimiento no está disponible para \(locale)."
        case .permissionDenied:
            return "Permiso de reconocimiento de voz denegado."
        case .notConfigured(let msg):
            return msg
        case .emptyTranscript:
            return "No se detectó voz en la grabación."
        }
    }
}

/// Motor nativo de macOS como alternativa o respaldo.
struct AppleSpeechTranscriptionEngine: TranscriptionEngine {
    let kind: TranscriptionEngineKind = .appleSpeech

    func transcribe(audioFileURL: URL, localeIdentifier: String) async throws -> String {
        let status = SFSpeechRecognizer.authorizationStatus()
        if status == .denied || status == .restricted {
            throw TranscriptionError.permissionDenied
        }

        let locale = Locale(identifier: localeIdentifier)
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw TranscriptionError.recognizerUnavailable(localeIdentifier)
        }

        let request = SFSpeechURLRecognitionRequest(url: audioFileURL)
        request.shouldReportPartialResults = false
        request.addsPunctuation = true

        return try await withCheckedThrowingContinuation { continuation in
            var hasResumed = false
            recognizer.recognitionTask(with: request) { result, error in
                guard !hasResumed else { return }
                if let error {
                    hasResumed = true
                    continuation.resume(throwing: error)
                    return
                }
                if let result, result.isFinal {
                    hasResumed = true
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.isEmpty {
                        continuation.resume(throwing: TranscriptionError.emptyTranscript)
                    } else {
                        continuation.resume(returning: text)
                    }
                }
            }
        }
    }
}

/// Placeholder listo para integrar OpenAI Whisper / Groq / Gemini más adelante.
struct CloudAPIEngineStub: TranscriptionEngine {
    let kind: TranscriptionEngineKind = .cloudAPI

    func transcribe(audioFileURL: URL, localeIdentifier: String) async throws -> String {
        throw TranscriptionError.notConfigured(
            "El motor Cloud API aún no está conectado. Agrega aquí tu cliente HTTP cuando integres la IA."
        )
    }
}

public enum TranscriptionEngineFactory {
    public static func make(for settings: AppSettings) -> any TranscriptionEngine {
        switch settings.selectedEngine {
        case .parakeetUltra:
            let path = settings.parakeetModelPath.isEmpty
                ? ParakeetUltraEngine.defaultModelDirectory.path
                : settings.parakeetModelPath
            return ParakeetUltraEngine(
                modelDirectory: URL(fileURLWithPath: path, isDirectory: true),
                trimSilence: settings.trimSilenceEnabled
            )
        case .appleSpeech:
            return AppleSpeechTranscriptionEngine()
        case .cloudAPI:
            return CloudAPIEngineStub()
        }
    }
}
