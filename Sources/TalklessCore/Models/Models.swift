import Foundation

public enum DictationState: Equatable, Sendable {
    case idle
    case recording
    case transcribing
    case postProcessing
    case error(String)

    public var statusLabel: String {
        switch self {
        case .idle: return "Listo"
        case .recording: return "Escuchando..."
        case .transcribing: return "Transcribiendo..."
        case .postProcessing: return "Mejorando con IA..."
        case .error(let msg): return "Error: \(msg)"
        }
    }

    public var isBusy: Bool {
        switch self {
        case .recording, .transcribing, .postProcessing: return true
        default: return false
        }
    }
}

public enum DictationTriggerMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case toggle = "toggle"
    case pushToTalk = "push_to_talk"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .toggle: return "Pulsar para iniciar / detener"
        case .pushToTalk: return "Push-to-Talk (mantener presionado para hablar)"
        }
    }
}

public enum TranscriptionEngineKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case parakeetUltra = "parakeet_ultra"
    case appleSpeech = "apple_speech"
    case cloudAPI = "cloud_api"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .parakeetUltra: return "NVIDIA Parakeet Ultra (Local CoreML)"
        case .appleSpeech: return "Apple Speech (Nativo)"
        case .cloudAPI: return "API en la nube (OpenAI / Groq)"
        }
    }

    public var subtitle: String {
        switch self {
        case .parakeetUltra: return "Usa tu modelo Parakeet Ultra local en Apple Neural Engine (multilingüe, con puntuación)."
        case .appleSpeech: return "Usa SFSpeechRecognizer nativo de Apple como respaldo."
        case .cloudAPI: return "Requiere una API Key de OpenAI o Groq en la sección de IA."
        }
    }

    public var isImplemented: Bool {
        self == .parakeetUltra || self == .appleSpeech
    }
}

public enum AIProviderKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case disabled = "disabled"
    case gemini = "gemini"
    case openai = "openai"
    case localOllama = "ollama"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .disabled: return "Desactivado (solo transcripción)"
        case .gemini: return "Google Gemini API"
        case .openai: return "OpenAI / Compatible (Groq, OpenRouter)"
        case .localOllama: return "Ollama Local (100% offline)"
        }
    }

    public var defaultModel: String {
        switch self {
        case .disabled: return ""
        case .gemini: return "gemini-2.5-flash"
        case .openai: return "gpt-4o-mini"
        case .localOllama: return "llama3.2"
        }
    }

    public var defaultEndpoint: String {
        switch self {
        case .disabled: return ""
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .openai: return "https://api.openai.com/v1/chat/completions"
        case .localOllama: return "http://localhost:11434/api/chat"
        }
    }
}

public enum AIModePreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case cleanAndPunctuate = "clean"
    case formalEmail = "email"
    case conciseMessage = "concise"
    case translateEnglish = "translate_en"
    case custom = "custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cleanAndPunctuate: return "Limpiar y puntuar"
        case .formalEmail: return "Correo formal"
        case .conciseMessage: return "Mensaje corto y directo"
        case .translateEnglish: return "Traducir a inglés"
        case .custom: return "Prompt personalizado"
        }
    }

    public var systemPrompt: String {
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

public struct DictionaryReplacement: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var spoken: String
    public var replacement: String

    public init(id: UUID = UUID(), spoken: String, replacement: String) {
        self.id = id
        self.spoken = spoken
        self.replacement = replacement
    }

    public static let defaults: [DictionaryReplacement] = [
        DictionaryReplacement(spoken: "talcules", replacement: "Talkless"),
        DictionaryReplacement(spoken: "talk less", replacement: "Talkless")
    ]
}

public struct VoiceSnippet: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var trigger: String
    public var expansion: String

    public init(id: UUID = UUID(), trigger: String, expansion: String) {
        self.id = id
        self.trigger = trigger
        self.expansion = expansion
    }

    public static let defaults: [VoiceSnippet] = [
        VoiceSnippet(trigger: "firma abr", expansion: "Saludos,\nABR LLC")
    ]
}

public struct AppModeRule: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var appNameContains: String
    public var mode: AIModePreset

    public init(id: UUID = UUID(), appNameContains: String, mode: AIModePreset) {
        self.id = id
        self.appNameContains = appNameContains
        self.mode = mode
    }

    public static let defaults: [AppModeRule] = [
        AppModeRule(appNameContains: "Mail", mode: .formalEmail),
        AppModeRule(appNameContains: "WhatsApp", mode: .conciseMessage),
        AppModeRule(appNameContains: "Slack", mode: .conciseMessage)
    ]
}

public enum DevicePlatform: String, Codable, Sendable {
    case mac
    case iphone
}

public struct TranscriptionRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let rawText: String
    public var finalText: String
    public let durationSeconds: TimeInterval
    public let engine: TranscriptionEngineKind
    public let sourceName: String
    public let targetAppName: String?
    public let targetAppBundleID: String?
    public var isFavorite: Bool
    public let platform: DevicePlatform

    public var wordCount: Int {
        finalText.split { $0.isWhitespace || $0.isNewline }.count
    }

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        rawText: String,
        finalText: String? = nil,
        durationSeconds: TimeInterval,
        engine: TranscriptionEngineKind,
        sourceName: String = "Micrófono",
        targetAppName: String? = nil,
        targetAppBundleID: String? = nil,
        isFavorite: Bool = false,
        platform: DevicePlatform = .mac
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
        self.platform = platform
    }

    public init(from decoder: Decoder) throws {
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
        platform = try c.decodeIfPresent(DevicePlatform.self, forKey: .platform) ?? .mac
    }
}

public enum AppInfo {
    public static let name = "Talkless"
    public static let creator = "Created by ABR LLC"
    public static let version = "Beta 1.22.26"
    public static let fullCredit = "Created by ABR LLC · Beta 1.22.26"
    public static let appGroupIdentifier = "group.app.talkless.shared"
}

public enum AppTheme: String, CaseIterable, Codable, Identifiable, Sendable {
    case system = "system"
    case dark = "dark"
    case light = "light"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "Automático (según el sistema)"
        case .dark: return "Oscuro (Negro)"
        case .light: return "Claro (Blanco)"
        }
    }
}

public struct HotkeyBinding: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case keyCombo
        case singleModifier
    }

    public var kind: Kind
    public var keyCode: UInt32
    public var carbonModifiers: UInt32
    public var displayLabel: String

    public init(kind: Kind, keyCode: UInt32, carbonModifiers: UInt32, displayLabel: String) {
        self.kind = kind
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.displayLabel = displayLabel
    }

    public static let optionSpace = HotkeyBinding(
        kind: .keyCombo,
        keyCode: 49,
        carbonModifiers: 2048,
        displayLabel: "⌥ + Espacio"
    )

    public static let fnKey = HotkeyBinding(
        kind: .singleModifier,
        keyCode: 63,
        carbonModifiers: 0,
        displayLabel: "Fn (🌐)"
    )

    public static let rightOption = HotkeyBinding(
        kind: .singleModifier,
        keyCode: 61,
        carbonModifiers: 0,
        displayLabel: "⌥ Derecha"
    )

    public static let rightCommand = HotkeyBinding(
        kind: .singleModifier,
        keyCode: 54,
        carbonModifiers: 0,
        displayLabel: "⌘ Derecha"
    )

    public static let cmdShiftSpace = HotkeyBinding(
        kind: .keyCombo,
        keyCode: 49,
        carbonModifiers: 256 | 512,
        displayLabel: "⌘ + ⇧ + Espacio"
    )

    public static let presets: [HotkeyBinding] = [
        .optionSpace,
        .fnKey,
        .rightOption,
        .rightCommand,
        .cmdShiftSpace
    ]
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var selectedEngine: TranscriptionEngineKind = .parakeetUltra
    public var parakeetModelPath: String = ParakeetUltraEngine.defaultModelDirectory.path
    public var hotkey: HotkeyBinding = .optionSpace
    public var triggerMode: DictationTriggerMode = .toggle
    public var theme: AppTheme = .system
    public var localeIdentifier: String = "es-ES"
    public var selectedMicrophoneUID: String = ""
    public var autoPasteEnabled: Bool = true
    public var showFloatingHUD: Bool = true
    public var preserveClipboard: Bool = false
    public var pauseMediaWhileDictating: Bool = true
    public var trimSilenceEnabled: Bool = true
    public var autoStopOnSilenceEnabled: Bool = false
    public var launchAtLogin: Bool = false
    public var keyboardStatsEnabled: Bool = false
    public var soundFeedbackEnabled: Bool = true
    public var startSoundName: String = "Tink"
    public var stopSoundName: String = "Pop"

    public var voiceCommandsEnabled: Bool = true
    public var dictionaryReplacements: [DictionaryReplacement] = DictionaryReplacement.defaults
    public var voiceSnippets: [VoiceSnippet] = VoiceSnippet.defaults
    public var appModeRulesEnabled: Bool = true
    public var appModeRules: [AppModeRule] = AppModeRule.defaults

    public var aiProvider: AIProviderKind = .disabled
    public var aiModePreset: AIModePreset = .cleanAndPunctuate
    public var aiSystemPrompt: String = AIModePreset.cleanAndPunctuate.systemPrompt
    public var aiEndpointURL: String = ""
    public var aiModelName: String = ""
    public var aiAPIKey: String = ""

    public init() {}

    public init(from decoder: Decoder) throws {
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

    public var effectiveAISystemPrompt: String {
        aiModePreset == .custom ? aiSystemPrompt : aiModePreset.systemPrompt
    }

    public static let supportedLocales: [(id: String, name: String)] = [
        ("es-ES", "Español (España)"),
        ("es-MX", "Español (México)"),
        ("en-US", "English (US)"),
        ("en-GB", "English (UK)"),
        ("fr-FR", "Français"),
        ("de-DE", "Deutsch"),
        ("pt-BR", "Português (Brasil)")
    ]
}
