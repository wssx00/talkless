import AppKit
import SwiftUI
import TalklessCore

@MainActor
final class HotkeyRecorderState: ObservableObject {
    @Published var isRecording: Bool = false
    private var keyMonitor: Any?
    private var flagsMonitor: Any?
    private var pendingModifierKeyCode: UInt16?

    func startRecording(
        onPauseChanged: @escaping (Bool) -> Void,
        onCaptured: @escaping (HotkeyBinding) -> Void
    ) {
        stopRecording(onPauseChanged: onPauseChanged)
        isRecording = true
        pendingModifierKeyCode = nil
        onPauseChanged(true)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let keyCode = event.keyCode
            // Esc cancela la grabación
            if keyCode == 53 && event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
                self.stopRecording(onPauseChanged: onPauseChanged)
                return nil
            }

            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let carbonMods = GlobalHotkeyService.carbonModifiers(from: flags)
            let knownName = GlobalHotkeyService.displayName(forKeyCode: keyCode)
            let keyLabel: String
            if knownName.hasPrefix("Tecla "),
               let chars = event.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespacesAndNewlines),
               !chars.isEmpty {
                keyLabel = chars.uppercased()
            } else {
                keyLabel = knownName
            }
            var parts: [String] = []
            if flags.contains(.control) { parts.append("⌃") }
            if flags.contains(.option) { parts.append("⌥") }
            if flags.contains(.shift) { parts.append("⇧") }
            if flags.contains(.command) { parts.append("⌘") }
            parts.append(keyLabel)
            let label = parts.joined(separator: " + ")
            let binding = HotkeyBinding(
                kind: .keyCombo,
                keyCode: UInt32(keyCode),
                carbonModifiers: carbonMods,
                displayLabel: label
            )
            self.stopRecording(onPauseChanged: onPauseChanged)
            onCaptured(binding)
            return nil
        }

        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self else { return event }
            let code = event.keyCode
            let flag = GlobalHotkeyService.modifierFlag(for: code)
            guard !flag.isEmpty else { return event }

            let activeFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if activeFlags.contains(flag) {
                let others = activeFlags.subtracting([flag, .capsLock, .numericPad])
                if others.isEmpty {
                    self.pendingModifierKeyCode = code
                } else {
                    self.pendingModifierKeyCode = nil
                }
            } else if self.pendingModifierKeyCode == code {
                // Soltó la tecla modificadora sola -> guardarla como atajo de 1 sola tecla
                let label = GlobalHotkeyService.displayName(forKeyCode: code)
                let binding = HotkeyBinding(
                    kind: .singleModifier,
                    keyCode: UInt32(code),
                    carbonModifiers: 0,
                    displayLabel: label
                )
                self.stopRecording(onPauseChanged: onPauseChanged)
                onCaptured(binding)
            }
            return event
        }
    }

    func stopRecording(onPauseChanged: @escaping (Bool) -> Void) {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let flagsMonitor {
            NSEvent.removeMonitor(flagsMonitor)
            self.flagsMonitor = nil
        }
        pendingModifierKeyCode = nil
        if isRecording {
            isRecording = false
            onPauseChanged(false)
        }
    }
}

struct HotkeyRecorderView: View {
    @ObservedObject var controller: AppController
    @StateObject private var recorder = HotkeyRecorderState()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tecla para invocar Talkless")
                        .font(.headline)
                    Text("Pulsa «Cambiar tecla» y presiona cualquier tecla, combinación o modificador solo (como Fn o ⌥ Derecha).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    if recorder.isRecording {
                        recorder.stopRecording { controller.setHotkeyRecordingActive($0) }
                    } else {
                        recorder.startRecording(
                            onPauseChanged: { controller.setHotkeyRecordingActive($0) },
                            onCaptured: { binding in
                                controller.settings.hotkey = binding
                            }
                        )
                    }
                } label: {
                    HStack(spacing: 6) {
                        if recorder.isRecording {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 8, height: 8)
                            Text("Pulsa cualquier tecla... (Esc cancelar)")
                        } else {
                            Text(controller.settings.hotkey.displayLabel)
                                .font(.system(.body, design: .monospaced).bold())
                            Image(systemName: "keyboard")
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(recorder.isRecording ? .red : .accentColor)
            }

            HStack(spacing: 8) {
                Text("Atajos rápidos:")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(HotkeyBinding.presets, id: \.displayLabel) { preset in
                    Button(preset.displayLabel) {
                        recorder.stopRecording { controller.setHotkeyRecordingActive($0) }
                        controller.settings.hotkey = preset
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(controller.settings.hotkey == preset ? .accentColor : nil)
                }
            }
        }
        .onDisappear {
            recorder.stopRecording { controller.setHotkeyRecordingActive($0) }
        }
    }
}
