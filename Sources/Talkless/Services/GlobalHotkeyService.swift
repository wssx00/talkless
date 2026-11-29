import AppKit
import Carbon.HIToolbox
import Foundation
import TalklessCore

/// Registra cualquier atajo global de macOS con soporte para modo Toggle y Push-to-Talk
/// (eventos Press y Release), además de cancelación global con la tecla Esc mientras grabas.
@MainActor
final class GlobalHotkeyService {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var globalKeyDownMonitor: Any?
    private var localKeyDownMonitor: Any?

    // Monitores temporales de Esc para cancelar grabación
    private var globalEscMonitor: Any?
    private var localEscMonitor: Any?

    private var currentBinding: HotkeyBinding = .optionSpace
    private var onPress: (@MainActor () -> Void)?
    private var onRelease: (@MainActor () -> Void)?
    private var isPaused: Bool = false

    private var modifierDownActive: Bool = false
    private var modifierPressedAlone: Bool = false

    private static weak var activeInstance: GlobalHotkeyService?

    func start(
        binding: HotkeyBinding,
        onPress: @escaping @MainActor () -> Void,
        onRelease: @escaping @MainActor () -> Void
    ) {
        stop()
        self.currentBinding = binding
        self.onPress = onPress
        self.onRelease = onRelease
        Self.activeInstance = self

        switch binding.kind {
        case .keyCombo:
            registerCarbonHotKey(keyCode: binding.keyCode, modifiers: binding.carbonModifiers)
        case .singleModifier:
            registerSingleModifierMonitor(targetKeyCode: UInt16(binding.keyCode))
        }
    }

    func update(binding: HotkeyBinding) {
        guard let onPress, let onRelease else {
            self.currentBinding = binding
            return
        }
        start(binding: binding, onPress: onPress, onRelease: onRelease)
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
    }

    func startEscapeCancelMonitor(onCancel: @escaping @MainActor () -> Void) {
        stopEscapeCancelMonitor()

        globalEscMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                Task { @MainActor in onCancel() }
            }
        }
        localEscMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                Task { @MainActor in onCancel() }
                return nil
            }
            return event
        }
    }

    func stopEscapeCancelMonitor() {
        if let globalEscMonitor {
            NSEvent.removeMonitor(globalEscMonitor)
            self.globalEscMonitor = nil
        }
        if let localEscMonitor {
            NSEvent.removeMonitor(localEscMonitor)
            self.localEscMonitor = nil
        }
    }

    func stop() {
        stopEscapeCancelMonitor()
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
        if let globalFlagsMonitor {
            NSEvent.removeMonitor(globalFlagsMonitor)
            self.globalFlagsMonitor = nil
        }
        if let localFlagsMonitor {
            NSEvent.removeMonitor(localFlagsMonitor)
            self.localFlagsMonitor = nil
        }
        if let globalKeyDownMonitor {
            NSEvent.removeMonitor(globalKeyDownMonitor)
            self.globalKeyDownMonitor = nil
        }
        if let localKeyDownMonitor {
            NSEvent.removeMonitor(localKeyDownMonitor)
            self.localKeyDownMonitor = nil
        }
        modifierDownActive = false
        modifierPressedAlone = false
    }

    private func registerCarbonHotKey(keyCode: UInt32, modifiers: UInt32) {
        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]

        let callback: EventHandlerUPP = { _, eventRef, _ in
            let kind = GetEventKind(eventRef)
            Task { @MainActor in
                guard let instance = GlobalHotkeyService.activeInstance, !instance.isPaused else { return }
                if kind == UInt32(kEventHotKeyPressed) {
                    instance.onPress?()
                } else if kind == UInt32(kEventHotKeyReleased) {
                    instance.onRelease?()
                }
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            eventTypes.count,
            &eventTypes,
            nil,
            &eventHandlerRef
        )

        let hotKeyID = EventHotKeyID(signature: OSType(0x544C4B4C), id: 1)
        RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    private func registerSingleModifierMonitor(targetKeyCode: UInt16) {
        globalKeyDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.modifierPressedAlone = false
            }
        }
        localKeyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.modifierPressedAlone = false
            return event
        }

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let code = event.keyCode
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            Task { @MainActor [weak self] in
                self?.handleFlagsChanged(keyCode: code, flags: flags, targetKeyCode: targetKeyCode)
            }
        }

        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let code = event.keyCode
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            self?.handleFlagsChanged(keyCode: code, flags: flags, targetKeyCode: targetKeyCode)
            return event
        }
    }

    private func handleFlagsChanged(keyCode: UInt16, flags: NSEvent.ModifierFlags, targetKeyCode: UInt16) {
        guard !isPaused else { return }
        guard keyCode == targetKeyCode else {
            modifierPressedAlone = false
            return
        }

        let expectedFlag = Self.modifierFlag(for: targetKeyCode)
        let isNowDown = flags.contains(expectedFlag)

        if isNowDown && !modifierDownActive {
            let otherFlags = flags.subtracting([expectedFlag, .capsLock, .numericPad])
            if otherFlags.isEmpty {
                modifierDownActive = true
                modifierPressedAlone = true
                onPress?()
            }
        } else if !isNowDown && modifierDownActive {
            modifierDownActive = false
            let wasAlone = modifierPressedAlone
            modifierPressedAlone = false
            if wasAlone {
                onRelease?()
            }
        }
    }

    static func modifierFlag(for keyCode: UInt16) -> NSEvent.ModifierFlags {
        switch keyCode {
        case 63: return .function
        case 54, 55: return .command
        case 58, 61: return .option
        case 59, 62: return .control
        case 56, 60: return .shift
        case 57: return .capsLock
        default: return []
        }
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    static func displayName(forKeyCode keyCode: UInt16) -> String {
        switch keyCode {
        case 49: return "Espacio"
        case 36: return "Enter"
        case 48: return "Tab"
        case 51: return "Borrar"
        case 53: return "Esc"
        case 63: return "Fn (🌐)"
        case 54: return "⌘ Derecha"
        case 55: return "⌘ Izquierda"
        case 58: return "⌥ Izquierda"
        case 61: return "⌥ Derecha"
        case 59: return "⌃ Izquierda"
        case 62: return "⌃ Derecha"
        case 56: return "⇧ Izquierda"
        case 60: return "⇧ Derecha"
        case 57: return "Bloq Mayús"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:
            let map: [UInt16: String] = [
                0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
                11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
                20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8",
                29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 37: "L", 38: "J",
                39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 50: "`"
            ]
            return map[keyCode] ?? "Tecla \(keyCode)"
        }
    }

    static func formatCombo(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> String {
        var parts: [String] = []
        if flags.contains(.control) { parts.append("⌃") }
        if flags.contains(.option) { parts.append("⌥") }
        if flags.contains(.shift) { parts.append("⇧") }
        if flags.contains(.command) { parts.append("⌘") }
        parts.append(displayName(forKeyCode: keyCode))
        return parts.joined(separator: " + ")
    }
}
