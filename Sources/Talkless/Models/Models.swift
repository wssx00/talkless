import Foundation

enum DictationState: Equatable, Sendable {
    case idle
    case recording
    case transcribing
    case postProcessing
    case error(String)

    var statusLabel: String {
        switch self {
        case .idle: return "Listo"
        case .recording: return "Escuchando..."
        case .transcribing: return "Transcribiendo..."
        case .postProcessing: return "Mejorando con IA..."
        case .error(let msg): return "Error: \(msg)"
        }
    }

    var isBusy: Bool {
        switch self {
        case .recording, .transcribing, .postProcessing: return true
        default: return false
        }
    }
}

enum DictationTriggerMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case toggle = "toggle"
    case pushToTalk = "push_to_talk"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .toggle: return "Pulsar para iniciar / detener"
        case .pushToTalk: return "Push-to-Talk (mantener presionado para hablar)"
        }
    }
}

enum TranscriptionEngineKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case parakeetUltra = "parakeet_ultra"
    case appleSpeech = "apple_speech"
    case cloudAPI = "cloud_api"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .parakeetUltra: return "NVIDIA Parakeet Ultra (Local CoreML)"
        case .appleSpeech: return "Apple Speech (Nativo)"
        case .cloudAPI: return "API en la nube (OpenAI / Groq)"
        }
    }

    var subtitle: String {
        switch self {
        case .parakeetUltra: return "Usa tu modelo Parakeet Ultra local en Apple Neural Engine (multilingüe, con puntuación)."
        case .appleSpeech: return "Usa SFSpeechRecognizer de macOS como respaldo nativo."
        case .cloudAPI: return "Requiere una API Key de OpenAI o Groq en la sección de IA."
        }
    }

    var isImplemented: Bool {
        self == .parakeetUltra || self == .appleSpeech
    }
}

enum AIProviderKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case disabled = "disabled"
    case gemini = "gemini"
    case openai = "openai"
    case localOllama = "ollama"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .disabled: return "Desactivado (solo transcripción)"
        case .gemini: return "Google Gemini API"
        case .openai: return "OpenAI / Compatible (Groq, OpenRouter)"
        case .localOllama: return "Ollama Local (100% offline)"
        }
    }

    var defaultModel: String {
        switch self {
        case .disabled: return ""
        case .gemini: return "gemini-2.5-flash"
        case .openai: return "gpt-4o-mini"
        case .localOllama: return "llama3.2"
        }
    }

    var defaultEndpoint: String {
        switch self {
        case .disabled: return ""
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .openai: return "https://api.openai.com/v1/chat/completions"
        case .localOllama: return "http://localhost:11434/api/chat"
        }
    }
}

enum AIModePreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case cleanAndPunctuate = "clean"
    case formalEmail = "email"
    case conciseMessage = "concise"
    case translateEnglish = "translate_en"
    case custom = "custom"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cleanAndPunctuate: return "Limpiar y puntuar"
        case .formalEmail: return "Correo formal"
        case .conciseMessage: return "Mensaje corto y directo"
        case .translateEnglish: return "Traducir a inglés"
        case .custom: return "Prompt personalizado"
        }
    }

    var systemPrompt: String {
        switch self {
        case .cleanAndPunctuate:
            return "Corrige ortografía, puntuación y muletillas de esta transcripción de voz sin cambiar el significado ni agregar comentarios. Devuelve solo el texto corregido."
        case .formalEmail:
            return "Reescribe esta transcripción como un correo profesional, claro y amable en español. Devuelve solo el texto listo para enviar."
        case .conciseMessage:
            return "Resume y limpia esta transcripción en un mensaje breve, natural y directo listo para chat. Devuelve solo el mensaje."
        case .translateEnglish:
            return "Translate this voice transcript into natural, clear English. Return only the translated text."
        case .custom:
            return ""
        }
    }
}

struct DictionaryReplacement: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var spoken: String
    var replacement: String

    init(id: UUID = UUID(), spoken: String, replacement: String) {
        self.id = id
        self.spoken = spoken
        self.replacement = replacement
    }

    static let defaults: [DictionaryReplacement] = [
        DictionaryReplacement(spoken: "talcules", replacement: "Talkless"),
        DictionaryReplacement(spoken: "talk less", replacement: "Talkless")
    ]
}

struct VoiceSnippet: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var trigger: String
    var expansion: String

    init(id: UUID = UUID(), trigger: String, expansion: String) {
        self.id = id
        self.trigger = trigger
        self.expansion = expansion
    }

    static let defaults: [VoiceSnippet] = [
        VoiceSnippet(trigger: "firma abr", expansion: "Saludos,\nABR LLC")
    ]
}

struct AppModeRule: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var appNameContains: String
    var mode: AIModePreset

    init(id: UUID = UUID(), appNameContains: String, mode: AIModePreset) {
        self.id = id
        self.appNameContains = appNameContains
        self.mode = mode
    }

    static let defaults: [AppModeRule] = [
        AppModeRule(appNameContains: "Mail", mode: .formalEmail),
        AppModeRule(appNameContains: "WhatsApp", mode: .conciseMessage),
        AppModeRule(appNameContains: "Slack", mode: .conciseMessage)
    ]
}

struct TranscriptionRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    let rawText: String
    var finalText: String
    let durationSeconds: TimeInterval
    let engine: TranscriptionEngineKind
    let sourceName: String
    let targetAppName: String?
    let targetAppBundleID: String?
    var isFavorite: Bool

    var wordCount: Int {
        finalText.split { $0.isWhitespace || $0.isNewline }.count
    }

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        rawText: String,
        finalText: String? = nil,
        durationSeconds: TimeInterval,
        engine: TranscriptionEngineKind,
        sourceName: String = "Micrófono",
        targetAppName: String? = nil,
        targetAppBundleID: String? = nil,
        isFavorite: Bool = false
    ) {
        self.id = id
        self.createdAt = createdAt
        self.rawText = rawText
        self.finalText = finalText ?? rawText
        self.durationSeconds = durationSeconds
        self.engine = engine
        self.sourceName = sourceName
        self.targetAppName = targetAppName
        self.targetAppBundleID = targetAppBundleID
        self.isFavorite = isFavorite
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        rawText = try c.decode(String.self, forKey: .rawText)
        finalText = try c.decode(String.self, forKey: .finalText)
        durationSeconds = try c.decode(TimeInterval.self, forKey: .durationSeconds)
        engine = try c.decode(TranscriptionEngineKind.self, forKey: .engine)
        sourceName = try c.decode(String.self, forKey: .sourceName)
        targetAppName = try c.decodeIfPresent(String.self, forKey: .targetAppName)
        targetAppBundleID = try c.decodeIfPresent(String.self, forKey: .targetAppBundleID)
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
    }
}

enum AppInfo {
    static let name = "Talkless"
    static let creator = "Created by ABR LLC"
    static let version = "Beta 1.21.26"
    static let fullCredit = "Created by ABR LLC · Beta 1.21.26"
}

enum AppTheme: String, CaseIterable, Codable, Identifiable, Sendable {
    case system = "system"
    case dark = "dark"
    case light = "light"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "Automático (según el sistema)"
        case .dark: return "Oscuro (Negro)"
        case .light: return "Claro (Blanco)"
        }
    }
}

struct HotkeyBinding: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case keyCombo
        case singleModifier
    }

    var kind: Kind
    var keyCode: UInt32
    var carbonModifiers: UInt32
    var displayLabel: String

    static let optionSpace = HotkeyBinding(
        kind: .keyCombo,
        keyCode: 49,
        carbonModifiers: 2048,
        displayLabel: "⌥ + Espacio"
    )

    static let fnKey = HotkeyBinding(
        kind: .singleModifier,
        keyCode: 63,
        carbonModifiers: 0,
        displayLabel: "Fn (🌐)"
    )

    static let rightOption = HotkeyBinding(
        kind: .singleModifier,
        keyCode: 61,
        carbonModifiers: 0,
        displayLabel: "⌥ Derecha"
    )

    static let rightCommand = HotkeyBinding(
        kind: .singleModifier,
        keyCode: 54,
        carbonModifiers: 0,
        displayLabel: "⌘ Derecha"
    )

    static let cmdShiftSpace = HotkeyBinding(
        kind: .keyCombo,
        keyCode: 49,
        carbonModifiers: 256 | 512,
        displayLabel: "⌘ + ⇧ + Espacio"
    )

    static let presets: [HotkeyBinding] = [
        .optionSpace,
        .fnKey,
        .rightOption,
        .rightCommand,
        .cmdShiftSpace
    ]
}

struct AppSettings: Codable, Equatable, Sendable {
    var selectedEngine: TranscriptionEngineKind = .parakeetUltra
    var parakeetModelPath: String = ParakeetUltraEngine.defaultModelDirectory.path
    var hotkey: HotkeyBinding = .optionSpace
    var triggerMode: DictationTriggerMode = .toggle
    var theme: AppTheme = .system
    var localeIdentifier: String = "es-ES"
    var selectedMicrophoneUID: String = "" // "" = Predeterminado del sistema
    var autoPasteEnabled: Bool = true
    var showFloatingHUD: Bool = true
    var preserveClipboard: Bool = false
    var pauseMediaWhileDictating: Bool = true
    var trimSilenceEnabled: Bool = true
    var autoStopOnSilenceEnabled: Bool = false
    var launchAtLogin: Bool = false
    var keyboardStatsEnabled: Bool = false
    var soundFeedbackEnabled: Bool = true
    var startSoundName: String = "Tink"
    var stopSoundName: String = "Pop"

    // Diccionario personal, snippets, comandos de voz y modos por app
    var voiceCommandsEnabled: Bool = true
    var dictionaryReplacements: [DictionaryReplacement] = DictionaryReplacement.defaults
    var voiceSnippets: [VoiceSnippet] = VoiceSnippet.defaults
    var appModeRulesEnabled: Bool = true
    var appModeRules: [AppModeRule] = AppModeRule.defaults

    // Post-procesamiento con IA
    var aiProvider: AIProviderKind = .disabled
    var aiModePreset: AIModePreset = .cleanAndPunctuate
    var aiSystemPrompt: String = AIModePreset.cleanAndPunctuate.systemPrompt
    var aiEndpointURL: String = ""
    var aiModelName: String = ""
    var aiAPIKey: String = ""

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        selectedEngine = try c.decodeIfPresent(TranscriptionEngineKind.self, forKey: .selectedEngine) ?? .parakeetUltra
        parakeetModelPath = try c.decodeIfPresent(String.self, forKey: .parakeetModelPath) ?? ParakeetUltraEngine.defaultModelDirectory.path
        hotkey = try c.decodeIfPresent(HotkeyBinding.self, forKey: .hotkey) ?? .optionSpace
        triggerMode = try c.decodeIfPresent(DictationTriggerMode.self, forKey: .triggerMode) ?? .toggle
        theme = try c.decodeIfPresent(AppTheme.self, forKey: .theme) ?? .system
        localeIdentifier = try c.decodeIfPresent(String.self, forKey: .localeIdentifier) ?? "es-ES"
        selectedMicrophoneUID = try c.decodeIfPresent(String.self, forKey: .selectedMicrophoneUID) ?? ""
        autoPasteEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoPasteEnabled) ?? true
        showFloatingHUD = try c.decodeIfPresent(Bool.self, forKey: .showFloatingHUD) ?? true
        preserveClipboard = try c.decodeIfPresent(Bool.self, forKey: .preserveClipboard) ?? false
        pauseMediaWhileDictating = try c.decodeIfPresent(Bool.self, forKey: .pauseMediaWhileDictating) ?? true
        trimSilenceEnabled = try c.decodeIfPresent(Bool.self, forKey: .trimSilenceEnabled) ?? true
        autoStopOnSilenceEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoStopOnSilenceEnabled) ?? false
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        keyboardStatsEnabled = try c.decodeIfPresent(Bool.self, forKey: .keyboardStatsEnabled) ?? false
        soundFeedbackEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundFeedbackEnabled) ?? true
        startSoundName = try c.decodeIfPresent(String.self, forKey: .startSoundName) ?? "Tink"
        stopSoundName = try c.decodeIfPresent(String.self, forKey: .stopSoundName) ?? "Pop"
        voiceCommandsEnabled = try c.decodeIfPresent(Bool.self, forKey: .voiceCommandsEnabled) ?? true
        dictionaryReplacements = try c.decodeIfPresent([DictionaryReplacement].self, forKey: .dictionaryReplacements) ?? DictionaryReplacement.defaults
        voiceSnippets = try c.decodeIfPresent([VoiceSnippet].self, forKey: .voiceSnippets) ?? VoiceSnippet.defaults
        appModeRulesEnabled = try c.decodeIfPresent(Bool.self, forKey: .appModeRulesEnabled) ?? true
        appModeRules = try c.decodeIfPresent([AppModeRule].self, forKey: .appModeRules) ?? AppModeRule.defaults
        aiProvider = try c.decodeIfPresent(AIProviderKind.self, forKey: .aiProvider) ?? .disabled
        aiModePreset = try c.decodeIfPresent(AIModePreset.self, forKey: .aiModePreset) ?? .cleanAndPunctuate
        aiSystemPrompt = try c.decodeIfPresent(String.self, forKey: .aiSystemPrompt) ?? AIModePreset.cleanAndPunctuate.systemPrompt
        aiEndpointURL = try c.decodeIfPresent(String.self, forKey: .aiEndpointURL) ?? ""
        aiModelName = try c.decodeIfPresent(String.self, forKey: .aiModelName) ?? ""
        aiAPIKey = try c.decodeIfPresent(String.self, forKey: .aiAPIKey) ?? ""
    }

    var effectiveAISystemPrompt: String {
        aiModePreset == .custom ? aiSystemPrompt : aiModePreset.systemPrompt
    }

    static let supportedLocales: [(id: String, name: String)] = [
        ("es-ES", "Español (España)"),
        ("es-MX", "Español (México)"),
        ("en-US", "English (US)"),
        ("en-GB", "English (UK)"),
        ("fr-FR", "Français"),
        ("de-DE", "Deutsch"),
        ("pt-BR", "Português (Brasil)")
    ]
}
