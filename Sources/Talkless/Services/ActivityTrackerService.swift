import AppKit
import Carbon.HIToolbox
import Foundation

struct ActivityMetrics: Codable, Equatable, Sendable {
    // Acciones dentro de Talkless
    var hotkeyInvocations: Int = 0
    var buttonInvocations: Int = 0
    var autoPastesSucceeded: Int = 0
    var historyCopies: Int = 0
    var filesTranscribed: Int = 0
    var emptyOrFailedDictations: Int = 0
    var tabVisits: [String: Int] = [:]

    // Contadores agregados de teclado (NUNCA almacena texto, secuencias ni contraseñas)
    var totalKeyPresses: Int = 0
    var keyCounts: [String: Int] = [:]
    var categoryCounts: [String: Int] = [:]
}

/// Registra estadísticas locales de acciones dentro de Talkless y (opcionalmente) contadores
/// agregados de pulsaciones de teclado. Respeta IsSecureEventInputEnabled() para no contar
/// nunca en campos de contraseña. Persiste en ~/Library/Application Support/Talkless/activity.json.
@MainActor
final class ActivityTrackerService: ObservableObject {
    @Published private(set) var metrics: ActivityMetrics

    private let fileURL: URL
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var saveWorkItem: DispatchWorkItem?
    private var isKeyboardTrackingEnabled: Bool = false

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Talkless", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("activity.json")

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(ActivityMetrics.self, from: data) {
            self.metrics = decoded
        } else {
            self.metrics = ActivityMetrics()
        }
    }

    func setKeyboardTracking(enabled: Bool) {
        guard enabled != isKeyboardTrackingEnabled else { return }
        isKeyboardTrackingEnabled = enabled
        if enabled {
            startKeyboardMonitors()
        } else {
            stopKeyboardMonitors()
        }
    }

    // MARK: - Eventos de Talkless
    func recordHotkeyInvocation() {
        metrics.hotkeyInvocations += 1
        scheduleSave()
    }

    func recordButtonInvocation() {
        metrics.buttonInvocations += 1
        scheduleSave()
    }

    func recordAutoPasteSuccess() {
        metrics.autoPastesSucceeded += 1
        scheduleSave()
    }

    func recordHistoryCopy() {
        metrics.historyCopies += 1
        scheduleSave()
    }

    func recordFileTranscribed() {
        metrics.filesTranscribed += 1
        scheduleSave()
    }

    func recordEmptyOrFailedDictation() {
        metrics.emptyOrFailedDictations += 1
        scheduleSave()
    }

    func recordTabVisit(_ tabName: String) {
        metrics.tabVisits[tabName, default: 0] += 1
        scheduleSave()
    }

    func resetKeyboardStats() {
        metrics.totalKeyPresses = 0
        metrics.keyCounts = [:]
        metrics.categoryCounts = [:]
        saveImmediately()
    }

    func resetAllStats() {
        metrics = ActivityMetrics()
        saveImmediately()
    }

    // MARK: - Monitorización agregada de teclado (opcional)
    private func startKeyboardMonitors() {
        stopKeyboardMonitors()

        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let chars = event.charactersIgnoringModifiers
            Task { @MainActor [weak self] in
                self?.recordKeyEvent(keyCode: keyCode, flags: flags, chars: chars)
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let chars = event.charactersIgnoringModifiers
            self?.recordKeyEvent(keyCode: keyCode, flags: flags, chars: chars)
            return event
        }
    }

    private func stopKeyboardMonitors() {
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }

    private func recordKeyEvent(keyCode: UInt16, flags: NSEvent.ModifierFlags, chars: String?) {
        // Nunca observar ni contar en campos de contraseña / entrada segura de macOS
        if IsSecureEventInputEnabled() { return }

        let (label, category) = Self.classifyKey(keyCode: keyCode, flags: flags, chars: chars)
        metrics.totalKeyPresses += 1
        metrics.keyCounts[label, default: 0] += 1
        metrics.categoryCounts[category, default: 0] += 1
        scheduleSave()
    }

    private static func classifyKey(keyCode: UInt16, flags: NSEvent.ModifierFlags, chars: String?) -> (label: String, category: String) {
        let baseName: String
        let known = GlobalHotkeyService.displayName(forKeyCode: keyCode)
        if known.hasPrefix("Tecla "),
           let c = chars?.trimmingCharacters(in: .whitespacesAndNewlines),
           !c.isEmpty {
            baseName = c.uppercased()
        } else {
            baseName = known
        }

        // Atajos con ⌘ o ⌃
        if flags.contains(.command) || flags.contains(.control) {
            var parts: [String] = []
            if flags.contains(.control) { parts.append("⌃") }
            if flags.contains(.option) { parts.append("⌥") }
            if flags.contains(.shift) { parts.append("⇧") }
            if flags.contains(.command) { parts.append("⌘") }
            parts.append(baseName)
            return (parts.joined(separator: " + "), "Atajos (⌘/⌃)")
        }

        switch keyCode {
        case 51, 117:
            return ("Borrar", "Borrar / Edición")
        case 36, 76:
            return ("Enter", "Enter / Espacio")
        case 49:
            return ("Espacio", "Enter / Espacio")
        case 48, 53:
            return (baseName, "Navegación")
        case 123, 124, 125, 126:
            return (baseName, "Navegación")
        case 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111:
            return (baseName, "Teclas F1–F12")
        default:
            if let scalar = baseName.unicodeScalars.first, CharacterSet.decimalDigits.contains(scalar) {
                return (baseName, "Números")
            }
            return (baseName, "Letras y símbolos")
        }
    }

    // MARK: - Persistencia con debounce (cero impacto en FPS)
    private func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.saveImmediately()
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: item)
    }

    private func saveImmediately() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        let snapshot = metrics
        let url = fileURL
        DispatchQueue.global(qos: .utility).async {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
