@preconcurrency import AVFoundation
import Foundation

enum MediaImportError: LocalizedError {
    case noAudioTrack
    case readerFailed(String)

    var errorDescription: String? {
        switch self {
        case .noAudioTrack:
            return "El archivo seleccionado no contiene una pista de audio legible."
        case .readerFailed(let msg):
            return "No se pudo extraer el audio del archivo: \(msg)"
        }
    }
}

/// Extrae y normaliza el audio de cualquier archivo de audio o video (MP4, MOV, M4V, MP3, M4A, WAV, FLAC)
/// a un archivo temporal WAV 16 kHz mono listo para Parakeet Ultra, reportando progreso real.
enum MediaImportService {
    static func extractAudioToWAV(
        from sourceURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> (wavURL: URL, durationSeconds: TimeInterval) {
        let asset = AVURLAsset(url: sourceURL)
        let durationCM = try await asset.load(.duration)
        let durationSeconds = max(0, CMTimeGetSeconds(durationCM))

        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = audioTracks.first else {
            throw MediaImportError.noAudioTrack
        }

        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]

        let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw MediaImportError.readerFailed("Formato de pista no compatible.")
        }
        reader.add(output)

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        ) else {
            throw MediaImportError.readerFailed("No se pudo crear formato WAV 16 kHz.")
        }

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("talkless-media-\(UUID().uuidString).wav")
        let outFile = try AVAudioFile(forWriting: outURL, settings: targetFormat.settings)

        guard reader.startReading() else {
            throw MediaImportError.readerFailed(reader.error?.localizedDescription ?? "error al iniciar lectura")
        }

        let totalExpectedFrames = max(1.0, durationSeconds * 16_000.0)
        var framesWritten: Double = 0

        while reader.status == .reading {
            guard let sampleBuffer = output.copyNextSampleBuffer() else { break }
            guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }

            var length = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(
                blockBuffer,
                atOffset: 0,
                lengthAtOffsetOut: nil,
                totalLengthOut: &length,
                dataPointerOut: &dataPointer
            )
            guard status == kCMBlockBufferNoErr, let dataPointer, length > 0 else { continue }

            let frameCount = AVAudioFrameCount(length / MemoryLayout<Float>.size)
            guard frameCount > 0,
                  let pcm = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: frameCount),
                  let dst = pcm.floatChannelData?[0] else { continue }

            pcm.frameLength = frameCount
            dataPointer.withMemoryRebound(to: Float.self, capacity: Int(frameCount)) { src in
                dst.update(from: src, count: Int(frameCount))
            }

            try outFile.write(from: pcm)
            framesWritten += Double(frameCount)
            onProgress(min(0.99, framesWritten / totalExpectedFrames))
        }

        if reader.status == .failed {
            try? FileManager.default.removeItem(at: outURL)
            throw MediaImportError.readerFailed(reader.error?.localizedDescription ?? "falló la decodificación")
        }

        onProgress(1.0)
        return (outURL, durationSeconds > 0 ? durationSeconds : (framesWritten / 16_000.0))
    }
}
