import Foundation

/// Contrato base para post-procesamiento con IA (limpieza, correo formal, resumen, traducción).
public protocol AIPostProcessor: Sendable {
    var provider: AIProviderKind { get }
    func process(text: String, settings: AppSettings) async throws -> String
}

/// Expande snippets / plantillas por voz (ej. "firma abr" -> "Saludos,\nABR LLC").
public enum VoiceSnippetExpander {
    public static func apply(_ snippets: [VoiceSnippet], to text: String) -> String {
        let cleanedWhole = text
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .lowercased()

        // Coincidencia exacta de toda la frase
        for snippet in snippets {
            let trigger = snippet.trigger.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !trigger.isEmpty, !snippet.expansion.isEmpty else { continue }
            if cleanedWhole == trigger {
                return snippet.expansion
            }
        }

        // Reemplazo dentro de una frase
        var result = text
        for snippet in snippets {
            let trigger = snippet.trigger.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trigger.isEmpty, !snippet.expansion.isEmpty else { continue }
            let escaped = NSRegularExpression.escapedPattern(for: trigger)
            if let regex = try? NSRegularExpression(pattern: "\\b\(escaped)\\b", options: [.caseInsensitive]) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(
                    in: result,
                    options: [],
                    range: range,
                    withTemplate: NSRegularExpression.escapedTemplate(for: snippet.expansion)
                )
            }
        }
        return result
    }
}

/// Procesa comandos de voz de formato ("nueva línea", "nuevo párrafo", "salto de línea").
public enum VoiceCommandProcessor {
    public static func apply(to text: String, enabled: Bool) -> String {
        guard enabled else { return text }
        var result = text
        let rules: [(pattern: String, replacement: String)] = [
            ("(?i)\\s*[,.]?\\s*\\bnuevo p[aá]rrafo\\b\\s*[,.]?\\s*", "\n\n"),
            ("(?i)\\s*[,.]?\\s*\\bnew paragraph\\b\\s*[,.]?\\s*", "\n\n"),
            ("(?i)\\s*[,.]?\\s*\\bnueva l[ií]nea\\b\\s*[,.]?\\s*", "\n"),
            ("(?i)\\s*[,.]?\\s*\\bsalto de l[ií]nea\\b\\s*[,.]?\\s*", "\n"),
            ("(?i)\\s*[,.]?\\s*\\bnew line\\b\\s*[,.]?\\s*", "\n")
        ]
        for rule in rules {
            if let regex = try? NSRegularExpression(pattern: rule.pattern) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: rule.replacement)
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
}

/// Aplica el diccionario personal de reemplazos antes o después de la IA.
public enum DictionaryReplacer {
    public static func apply(_ replacements: [DictionaryReplacement], to text: String) -> String {
        var result = text
        for entry in replacements {
            let spoken = entry.spoken.trimmingCharacters(in: .whitespacesAndNewlines)
            let replacement = entry.replacement.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !spoken.isEmpty, !replacement.isEmpty else { continue }
            let escaped = NSRegularExpression.escapedPattern(for: spoken)
            if let regex = try? NSRegularExpression(pattern: "\\b\(escaped)\\b", options: [.caseInsensitive]) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
            }
        }
        return result
    }
}

/// Implementación neutra por defecto: devuelve el texto sin llamadas externas.
struct PassthroughAIProcessor: AIPostProcessor {
    let provider: AIProviderKind = .disabled

    func process(text: String, settings: AppSettings) async throws -> String {
        text
    }
}

/// Cliente HTTP real para Google Gemini API.
struct GeminiAIProcessor: AIPostProcessor {
    let provider: AIProviderKind = .gemini

    func process(text: String, settings: AppSettings) async throws -> String {
        let apiKey = settings.aiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else { return text }

        let model = settings.aiModelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AIProviderKind.gemini.defaultModel
            : settings.aiModelName.trimmingCharacters(in: .whitespacesAndNewlines)

        let base = settings.aiEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AIProviderKind.gemini.defaultEndpoint
            : settings.aiEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url = URL(string: "\(base)/models/\(model):generateContent?key=\(apiKey)") else {
            return text
        }

        let prompt = settings.effectiveAISystemPrompt
        let payload: [String: Any] = [
            "systemInstruction": ["parts": [["text": prompt]]],
            "contents": [["parts": [["text": text]]]]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return text
        }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let candidates = json["candidates"] as? [[String: Any]],
           let content = candidates.first?["content"] as? [String: Any],
           let parts = content["parts"] as? [[String: Any]],
           let output = parts.first?["text"] as? String {
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? text : trimmed
        }
        return text
    }
}

/// Cliente HTTP real para OpenAI y endpoints compatibles (Groq, OpenRouter, LM Studio, etc.).
struct OpenAICompatibleAIProcessor: AIPostProcessor {
    let provider: AIProviderKind = .openai

    func process(text: String, settings: AppSettings) async throws -> String {
        let apiKey = settings.aiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else { return text }

        let endpoint = settings.aiEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AIProviderKind.openai.defaultEndpoint
            : settings.aiEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: endpoint) else { return text }

        let model = settings.aiModelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AIProviderKind.openai.defaultModel
            : settings.aiModelName.trimmingCharacters(in: .whitespacesAndNewlines)

        let payload: [String: Any] = [
            "model": model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": settings.effectiveAISystemPrompt],
                ["role": "user", "content": text]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return text
        }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let choices = json["choices"] as? [[String: Any]],
           let message = choices.first?["message"] as? [String: Any],
           let output = message["content"] as? String {
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? text : trimmed
        }
        return text
    }
}

/// Cliente HTTP real para Ollama local (100% offline en http://localhost:11434/api/chat).
struct OllamaLocalAIProcessor: AIPostProcessor {
    let provider: AIProviderKind = .localOllama

    func process(text: String, settings: AppSettings) async throws -> String {
        let endpoint = settings.aiEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AIProviderKind.localOllama.defaultEndpoint
            : settings.aiEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: endpoint) else { return text }

        let model = settings.aiModelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AIProviderKind.localOllama.defaultModel
            : settings.aiModelName.trimmingCharacters(in: .whitespacesAndNewlines)

        let payload: [String: Any] = [
            "model": model,
            "stream": false,
            "messages": [
                ["role": "system", "content": settings.effectiveAISystemPrompt],
                ["role": "user", "content": text]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return text
        }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let message = json["message"] as? [String: Any],
           let output = message["content"] as? String {
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? text : trimmed
        }
        return text
    }
}

public enum AIPostProcessorFactory {
    public static func make(for provider: AIProviderKind) -> any AIPostProcessor {
        switch provider {
        case .disabled:
            return PassthroughAIProcessor()
        case .gemini:
            return GeminiAIProcessor()
        case .openai:
            return OpenAICompatibleAIProcessor()
        case .localOllama:
            return OllamaLocalAIProcessor()
        }
    }
}
