import AppKit
import ApplicationServices
import Foundation

enum PasteOutcome: Sendable {
    case pasted
    case copiedOnlyDisabled
    case copiedMissingAccessibility
}

/// Copia el texto transcrito al portapapeles y pega automáticamente (⌘V) en la aplicación
/// donde el usuario invocó Talkless.
@MainActor
final class TextInsertionService {
    func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    func insertText(
        _ text: String,
        autoPaste: Bool,
        preserveClipboard: Bool,
        targetApp: NSRunningApplication? = nil
    ) -> PasteOutcome {
        let pasteboard = NSPasteboard.general
        let previousString = preserveClipboard ? pasteboard.string(forType: .string) : nil

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        guard autoPaste else { return .copiedOnlyDisabled }

        let trusted = AXIsProcessTrusted()
        guard trusted else {
            // Intentar respaldo por AppleScript por si el usuario ya concedió Automatización
            let scriptOK = Self.simulateCommandVWithAppleScript()
            return scriptOK ? .pasted : .copiedMissingAccessibility
        }

        // Solo reactivar la app destino si Talkless tomó el foco accidentalmente
        if let targetApp,
           targetApp.bundleIdentifier != Bundle.main.bundleIdentifier,
           NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Bundle.main.bundleIdentifier {
            targetApp.activate()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            Self.simulateCommandVWithCGEvent()

            if preserveClipboard, let previousString {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.40) {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(previousString, forType: .string)
                }
            }
        }

        return .pasted
    }

    private static func simulateCommandVWithCGEvent() {
        let source = CGEventSource(stateID: .hidSystemState)
        // Virtual keycode 9 = 'v'
        guard
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false)
        else { return }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        keyDown.post(tap: .cghidEventTap)
        usleep(20_000)
        keyUp.post(tap: .cghidEventTap)
    }

    @discardableResult
    private static func simulateCommandVWithAppleScript() -> Bool {
        let scriptSource = """
        tell application "System Events"
            keystroke "v" using command down
        end tell
        """
        guard let script = NSAppleScript(source: scriptSource) else { return false }
        var errorInfo: NSDictionary?
        script.executeAndReturnError(&errorInfo)
        return errorInfo == nil
    }
}
