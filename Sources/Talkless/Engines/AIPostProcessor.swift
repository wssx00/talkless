import Foundation

/// Contrato base para post-procesamiento con IA (limpieza, puntuación, resumen, traducción, etc.).
protocol AIPostProcessor: Sendable {
    var provider: AIProviderKind { get }
    func process(text: String, settings: AppSettings) async throws -> String
}

/// Implementación neutra por defecto: devuelve el texto sin llamadas externas.
struct PassthroughAIProcessor: AIPostProcessor {
    let provider: AIProviderKind = .disabled

    func process(text: String, settings: AppSettings) async throws -> String {
        text
    }
}

/// Placeholder listo para conectar OpenAI, Gemini u Ollama más adelante.
struct PendingAIProcessor: AIPostProcessor {
    let provider: AIProviderKind

    func process(text: String, settings: AppSettings) async throws -> String {
        // Por ahora retorna el texto original sin bloquear el flujo de dictado.
        // Cuando integres la IA, reemplaza este método con tu llamada al API elegido.
        text
    }
}

enum AIPostProcessorFactory {
    static func make(for provider: AIProviderKind) -> any AIPostProcessor {
        switch provider {
        case .disabled:
            return PassthroughAIProcessor()
        case .openai, .gemini, .localOllama:
            return PendingAIProcessor(provider: provider)
        }
    }
}
