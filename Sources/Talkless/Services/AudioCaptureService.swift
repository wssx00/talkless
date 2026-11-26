@preconcurrency import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation

enum AudioCaptureError: LocalizedError {
    case noActiveRecording
    case invalidInputFormat

    var errorDescription: String? {
        switch self {
        case .noActiveRecording:
            return "No hay ninguna grabación activa."
        case .invalidInputFormat:
            return "El formato de entrada del micrófono no es válido."
        }
    }
}

/// Captura audio del micrófono con AVAudioEngine directamente en el formato nativo del hardware
/// (sin pérdida de frames por conversión en tiempo real) y publica el nivel RMS para el HUD flotante.
final class AudioCaptureService: @unchecked Sendable {
    private var engine = AVAudioEngine()
    private let writeQueue = DispatchQueue(label: "app.talkless.audio.write")
    private var outputFile: AVAudioFile?
    private var currentFileURL: URL?
    private var startedAt: Date?
    private var isRecording = false

    func startRecording(
        inputDeviceUID: String = "",
        onLevelUpdate: @escaping @Sendable (Float) -> Void
    ) throws {
        guard !isRecording else { return }

        // Reiniciar instancia del motor para evitar estados obsoletos al cambiar de micrófono/AirPods
        engine = AVAudioEngine()
        let inputNode = engine.inputNode

        // Aplicar micrófono específico si el usuario eligió uno en Ajustes
        if !inputDeviceUID.isEmpty,
           var devID = AudioDeviceService.deviceID(forUID: inputDeviceUID),
           let audioUnit = inputNode.audioUnit {
            AudioUnitSetProperty(
                audioUnit,
                kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global,
                0,
                &devID,
                UInt32(MemoryLayout<AudioDeviceID>.size)
            )
        }

        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw AudioCaptureError.invalidInputFormat
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("talkless-\(UUID().uuidString).caf")

        let file = try AVAudioFile(
            forWriting: tempURL,
            settings: inputFormat.settings
        )

        self.outputFile = file
        self.currentFileURL = tempURL
        self.startedAt = Date()

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }

            let level = Self.computeNormalizedRMS(buffer: buffer)
            onLevelUpdate(level)

            // Copiar el buffer antes de enviarlo a la cola de escritura en disco
            guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else {
                return
            }
            copy.frameLength = buffer.frameLength
            if let src = buffer.floatChannelData, let dst = copy.floatChannelData {
                let channels = Int(buffer.format.channelCount)
                let frames = Int(buffer.frameLength)
                for ch in 0..<channels {
                    dst[ch].update(from: src[ch], count: frames)
                }
            }

            self.writeQueue.async { [weak self] in
                try? self?.outputFile?.write(from: copy)
            }
        }

        engine.prepare()
        try engine.start()
        isRecording = true
    }

    func stopRecording() throws -> (url: URL, duration: TimeInterval) {
        guard isRecording, let url = currentFileURL else {
            throw AudioCaptureError.noActiveRecording
        }

        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRecording = false

        writeQueue.sync {
            self.outputFile = nil
        }

        let duration = Date().timeIntervalSince(startedAt ?? Date())
        self.currentFileURL = nil
        self.startedAt = nil
        return (url, duration)
    }

    private static func computeNormalizedRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0 }

        var sumSquares: Float = 0
        for i in 0..<frameLength {
            let sample = channelData[i]
            sumSquares += sample * sample
        }
        let rms = sqrt(sumSquares / Float(frameLength))
        return min(max(rms * 14.0, 0.0), 1.0)
    }
}
