import AppKit
import CoreAudio
import Foundation

/// Pausa automáticamente YouTube (Chrome/Safari/Arc/Brave), Spotify, Apple Music o cualquier
/// reproducción activa detectando audio en salida vía CoreAudio (API pública) y enviando
/// la tecla multimedia física Play/Pause (NX_KEYTYPE_PLAY).
@MainActor
final class MediaControlService {
    private var didPauseMedia: Bool = false

    func pauseIfPlaying() {
        didPauseMedia = false
        guard Self.isSystemAudioPlaying() else { return }
        Self.sendHardwarePlayPauseKey()
        didPauseMedia = true
    }

    func resumeIfPaused() {
        guard didPauseMedia else { return }
        didPauseMedia = false
        // Pequeño margen para no chocar con el sonido de cierre de Talkless
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            Self.sendHardwarePlayPauseKey()
        }
    }

    /// Verifica con CoreAudio si algún proceso (YouTube, Spotify, Music, etc.) está reproduciendo audio ahora mismo.
    private static func isSystemAudioPlaying() -> Bool {
        var defaultOutputID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var outputAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &outputAddr,
            0,
            nil,
            &size,
            &defaultOutputID
        ) == noErr, defaultOutputID != 0 else {
            return false
        }

        var isRunning: UInt32 = 0
        var runSize = UInt32(MemoryLayout<UInt32>.size)
        var runAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        guard AudioObjectGetPropertyData(
            defaultOutputID,
            &runAddr,
            0,
            nil,
            &runSize,
            &isRunning
        ) == noErr else {
            return false
        }

        return isRunning != 0
    }

    /// Envía el evento de tecla multimedia Play/Pause (NX_KEYTYPE_PLAY = 16),
    /// idéntico a pulsar F8 (⏯) en el teclado del Mac.
    private static func sendHardwarePlayPauseKey() {
        let keyType = 16 // NX_KEYTYPE_PLAY

        func post(keyDown: Bool) {
            let flags = keyDown ? 0xa00 : 0xb00
            let data1 = (keyType << 16) | flags
            if let nsEvent = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8, // NX_SUBTYPE_AUX_CONTROL_BUTTONS
                data1: data1,
                data2: -1
            ), let cgEvent = nsEvent.cgEvent {
                cgEvent.post(tap: .cghidEventTap)
            }
        }

        post(keyDown: true)
        usleep(15_000)
        post(keyDown: false)
    }
}
