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
        case .postProcessing: return "Procesando IA..."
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

enum TranscriptionEngineKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case parakeetUltra = "parakeet_ultra"
    case appleSpeech = "apple_speech"
    case cloudAPI = "cloud_api"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .parakeetUltra: return "NVIDIA Parakeet Ultra (Local CoreML)"
        case .appleSpeech: return "Apple Speech (Nativo)"
        case .cloudAPI: return "API en la nube (Próximamente)"
        }
    }

    var subtitle: String {
        switch self {
        case .parakeetUltra: return "Usa tu modelo Parakeet Ultra local en Apple Neural Engine (multilingüe, con puntuación)."
        case .appleSpeech: return "Usa SFSpeechRecognizer de macOS como respaldo nativo."
        case .cloudAPI: return "Slot preparado para OpenAI Whisper, Groq o Gemini."
        }
    }

    var isImplemented: Bool {
        self == .parakeetUltra || self == .appleSpeech
    }
}

enum AIProviderKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case disabled = "disabled"
    case openai = "openai"
    case gemini = "gemini"
    case localOllama = "ollama"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .disabled: return "Desactivado (solo transcripción)"
        case .openai: return "OpenAI (Slot listo)"
        case .gemini: return "Google Gemini (Slot listo)"
        case .localOllama: return "Ollama Local (Slot listo)"
        }
    }
}

struct TranscriptionRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    let rawText: String
    let finalText: String
    let durationSeconds: TimeInterval
    let engine: TranscriptionEngineKind
    let sourceName: String
    let targetAppName: String?
    let targetAppBundleID: String?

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
        targetAppBundleID: String? = nil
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
    }
}

enum AppInfo {
    static let name = "Talkless"
    static let creator = "Created by ABR LLC"
    static let version = "Beta 1.18.26"
    static let fullCredit = "Created by ABR LLC · Beta 1.18.26"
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
    /// Virtual keyCode de macOS (ej. 49 = Espacio, 63 = Fn, 61 = ⌥ Derecha, 54 = ⌘ Derecha)
    var keyCode: UInt32
    /// Máscara de modificadores Carbon (cmdKey, optionKey, controlKey, shiftKey) cuando kind == .keyCombo
    var carbonModifiers: UInt32
    var displayLabel: String

    static let optionSpace = HotkeyBinding(
        kind: .keyCombo,
        keyCode: 49,
        carbonModifiers: 2048, // optionKey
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
        carbonModifiers: 256 | 512, // cmdKey | shiftKey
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
    var theme: AppTheme = .system
    var localeIdentifier: String = "es-ES"
    var autoPasteEnabled: Bool = true
    var showFloatingHUD: Bool = true
    var preserveClipboard: Bool = false
    var keyboardStatsEnabled: Bool = false
    var soundFeedbackEnabled: Bool = true
    var startSoundName: String = "Tink"
    var stopSoundName: String = "Pop"

    // Configuración preparada para conectar IA de post-procesamiento más adelante
    var aiProvider: AIProviderKind = .disabled
    var aiSystemPrompt: String = "Corrige puntuación, ortografía y formato sin cambiar el significado."
    var aiEndpointURL: String = ""
    var aiModelName: String = ""

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        selectedEngine = try c.decodeIfPresent(TranscriptionEngineKind.self, forKey: .selectedEngine) ?? .parakeetUltra
        parakeetModelPath = try c.decodeIfPresent(String.self, forKey: .parakeetModelPath) ?? ParakeetUltraEngine.defaultModelDirectory.path
        hotkey = try c.decodeIfPresent(HotkeyBinding.self, forKey: .hotkey) ?? .optionSpace
        theme = try c.decodeIfPresent(AppTheme.self, forKey: .theme) ?? .system
        localeIdentifier = try c.decodeIfPresent(String.self, forKey: .localeIdentifier) ?? "es-ES"
        autoPasteEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoPasteEnabled) ?? true
        showFloatingHUD = try c.decodeIfPresent(Bool.self, forKey: .showFloatingHUD) ?? true
        preserveClipboard = try c.decodeIfPresent(Bool.self, forKey: .preserveClipboard) ?? false
        keyboardStatsEnabled = try c.decodeIfPresent(Bool.self, forKey: .keyboardStatsEnabled) ?? false
        soundFeedbackEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundFeedbackEnabled) ?? true
        startSoundName = try c.decodeIfPresent(String.self, forKey: .startSoundName) ?? "Tink"
        stopSoundName = try c.decodeIfPresent(String.self, forKey: .stopSoundName) ?? "Pop"
        aiProvider = try c.decodeIfPresent(AIProviderKind.self, forKey: .aiProvider) ?? .disabled
        aiSystemPrompt = try c.decodeIfPresent(String.self, forKey: .aiSystemPrompt) ?? "Corrige puntuación, ortografía y formato sin cambiar el significado."
        aiEndpointURL = try c.decodeIfPresent(String.self, forKey: .aiEndpointURL) ?? ""
        aiModelName = try c.decodeIfPresent(String.self, forKey: .aiModelName) ?? ""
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
