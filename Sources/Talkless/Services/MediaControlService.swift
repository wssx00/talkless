import AppKit
import CoreAudio
import Foundation

/// Pausa automáticamente YouTube (Chrome/Safari/Arc/Brave), Spotify, Apple Music o cualquier
/// reproductor multimedia activo sin reproducir jamás un video que ya estaba en pausa.
///
/// Estrategia:
/// 1. Detecta a nivel de proceso (`kAudioHardwarePropertyProcessObjectList`, macOS 14.2+)
///    si un navegador o reproductor multimedia distinto de Talkless está emitiendo audio ahora mismo
///    (evitando falsos positivos por sonidos del sistema o del propio Talkless).
/// 2. Envía comandos explícitos `kMRPause` (1) y `kMRPlay` (0) en lugar del toggle ciego
///    `NX_KEYTYPE_PLAY`, garantizando que un video pausado nunca se reproduzca al invocar Talkless.
@MainActor
final class MediaControlService {
    private var didPauseMedia: Bool = false
    private var sessionToken: UInt64 = 0

    /// Prefijos de bundle ID de navegadores y reproductores multimedia reales.
    private static let mediaBundlePrefixes: [String] = [
        // Navegadores (YouTube, Twitch, Netflix, etc.)
        "com.google.Chrome",
        "com.apple.Safari",
        "com.apple.WebKit",
        "company.thebrowser.Browser", // Arc
        "com.brave.Browser",
        "org.mozilla.firefox",
        "com.microsoft.edgemac",
        "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi",
        "com.kagi.kagimacOS",         // Orion
        "app.zen-browser.zen",
        // Reproductores multimedia
        "com.spotify.client",
        "com.apple.Music",
        "com.apple.TV",
        "com.apple.podcasts",
        "com.apple.QuickTimePlayerX",
        "org.videolan.vlc",
        "com.colliderli.iina",
        "com.tidal.desktop",
        "com.amazon.music",
        "com.deezer.deezer-desktop",
        "com.plexamp.Plexamp",
        "tv.plex.desktop"
    ]

    private typealias MRMediaRemoteSendCommandFn = @convention(c) (UInt32, UnsafeRawPointer?) -> DarwinBoolean

    private static let sendCommandFn: MRMediaRemoteSendCommandFn? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY),
              let sym = dlsym(handle, "MRMediaRemoteSendCommand") else {
            return nil
        }
        return unsafeBitCast(sym, to: MRMediaRemoteSendCommandFn.self)
    }()

    func pauseIfPlaying() {
        didPauseMedia = false
        sessionToken &+= 1
        let currentToken = sessionToken

        // 1. Verificar que realmente exista un navegador o reproductor multimedia emitiendo audio.
        guard Self.isMediaProcessOutputRunning() else { return }

        // 2. Enviar comando estricto PAUSE (kMRPause = 1). A diferencia del toggle Play/Pause,
        //    kMRPause es un no-op si el video ya está pausado: nunca lo reproducirá.
        guard Self.sendMediaRemoteCommand(1) else { return }
        didPauseMedia = true

        // 3. Verificación anti-falso-positivo: si tras 450 ms el proceso sigue emitiendo audio
        //    (p. ej. WebAudio silencioso o una llamada que no responde a Pause), cancelamos la
        //    reanudación para no enviar Play accidentalmente al terminar de dictar.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.sessionToken == currentToken, self.didPauseMedia else { return }
            if Self.isMediaProcessOutputRunning() {
                self.didPauseMedia = false
            }
        }
    }

    func resumeIfPaused() {
        sessionToken &+= 1
        guard didPauseMedia else { return }
        didPauseMedia = false

        // Pequeño margen para no chocar con el sonido de cierre de Talkless
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            _ = Self.sendMediaRemoteCommand(0) // kMRPlay = 0
        }
    }

    /// Envía un comando explícito a MediaRemote (`0 = kMRPlay`, `1 = kMRPause`).
    private static func sendMediaRemoteCommand(_ command: UInt32) -> Bool {
        guard let fn = sendCommandFn else { return false }
        return fn(command, nil).boolValue
    }

    /// Inspecciona los procesos activos de salida en CoreAudio (macOS 14.2+) y devuelve `true`
    /// únicamente si un navegador o reproductor multimedia (distinto de Talkless) está emitiendo audio.
    private static func isMediaProcessOutputRunning() -> Bool {
        var listAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var listSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &listAddr,
            0,
            nil,
            &listSize
        ) == noErr, listSize > 0 else {
            return false
        }

        let count = Int(listSize) / MemoryLayout<AudioObjectID>.size
        var processObjects = Array(repeating: AudioObjectID(0), count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &listAddr,
            0,
            nil,
            &listSize,
            &processObjects
        ) == noErr else {
            return false
        }

        let selfPID = ProcessInfo.processInfo.processIdentifier

        for procObj in processObjects {
            var isRunningOut: UInt32 = 0
            var runSize = UInt32(MemoryLayout<UInt32>.size)
            var runAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )

            guard AudioObjectGetPropertyData(
                procObj,
                &runAddr,
                0,
                nil,
                &runSize,
                &isRunningOut
            ) == noErr, isRunningOut != 0 else {
                continue
            }

            // Excluir siempre al propio Talkless (p. ej. sonidos Tink/Pop)
            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var pidAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(procObj, &pidAddr, 0, nil, &pidSize, &pid) == noErr,
               pid == selfPID {
                continue
            }

            // Obtener bundle ID del proceso de audio
            var bundleID = ""
            var cfBundle: Unmanaged<CFString>?
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var bundleAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyBundleID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(procObj, &bundleAddr, 0, nil, &bundleSize, &cfBundle) == noErr,
               let value = cfBundle?.takeRetainedValue() as String? {
                bundleID = value
            } else if pid > 0, let runningApp = NSRunningApplication(processIdentifier: pid),
                      let appBundle = runningApp.bundleIdentifier {
                bundleID = appBundle
            }

            guard !bundleID.isEmpty else { continue }

            if mediaBundlePrefixes.contains(where: { bundleID.hasPrefix($0) }) {
                return true
            }
        }

        return false
    }
}
