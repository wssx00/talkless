import Foundation

/// Persistencia compartida multiplataforma (macOS e iOS). En iOS soporta App Group para
/// compartir historial, diccionario y ajustes entre la app principal y el Teclado personalizado.
public final class StorageService: @unchecked Sendable {
    private let baseDirectory: URL
    private let historyURL: URL
    private let settingsURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(appGroupIdentifier: String? = nil) {
        if let groupID = appGroupIdentifier,
           let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
            self.baseDirectory = groupURL.appendingPathComponent("Talkless", isDirectory: true)
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.baseDirectory = appSupport.appendingPathComponent("Talkless", isDirectory: true)
        }

        self.historyURL = baseDirectory.appendingPathComponent("history.json")
        self.settingsURL = baseDirectory.appendingPathComponent("settings.json")

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }

    public func loadHistory() -> [TranscriptionRecord] {
        guard let data = try? Data(contentsOf: historyURL),
              let records = try? decoder.decode([TranscriptionRecord].self, from: data)
        else { return [] }
        return records
    }

    public func saveHistory(_ records: [TranscriptionRecord]) {
        guard let data = try? encoder.encode(records) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }

    public func loadSettings() -> AppSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let settings = try? decoder.decode(AppSettings.self, from: data)
        else { return AppSettings() }
        return settings
    }

    public func saveSettings(_ settings: AppSettings) {
        guard let data = try? encoder.encode(settings) else { return }
        try? data.write(to: settingsURL, options: .atomic)
    }
}
