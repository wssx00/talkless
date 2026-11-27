@preconcurrency import AVFoundation
import CoreMedia
import Foundation
@preconcurrency import ScreenCaptureKit

enum MeetingCaptureError: LocalizedError {
    case noDisplayAvailable
    case alreadyRecording
    case notRecording

    var errorDescription: String? {
        switch self {
        case .noDisplayAvailable:
            return "No se encontró pantalla disponible para capturar audio del sistema (verifica permiso de Grabación de pantalla)."
        case .alreadyRecording:
            return "Ya hay una grabación de reunión en curso."
        case .notRecording:
            return "No hay ninguna reunión grabándose."
        }
    }
}

/// Captura audio del sistema (Zoom, Meet, YouTube, Teams) mediante ScreenCaptureKit
/// para el Modo Reuniones de Talkless, y lo mezcla con el audio del micrófono en un WAV 16 kHz.
final class MeetingCaptureService: NSObject, SCStreamOutput, @unchecked Sendable {
    private var stream: SCStream?
    private let audioQueue = DispatchQueue(label: "app.talkless.meeting.audio")
    private var systemAudioSamples: [Float] = []
    private var isCapturing = false

    func startSystemAudioCapture() async throws {
        guard !isCapturing else { throw MeetingCaptureError.alreadyRecording }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first else {
            throw MeetingCaptureError.noDisplayAvailable
        }

        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 16_000
        config.channelCount = 1
        // Video mínimo (requerido por SCStream, sin consumo real)
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        audioQueue.sync {
            self.systemAudioSamples.removeAll(keepingCapacity: true)
        }

        let newStream = SCStream(filter: filter, configuration: config, delegate: nil)
        try newStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        try await newStream.startCapture()

        self.stream = newStream
        self.isCapturing = true
    }

    func stopSystemAudioCaptureAndMix(withMicURL micURL: URL) async throws -> URL {
        guard isCapturing, let activeStream = stream else {
            throw MeetingCaptureError.notRecording
        }
        try? await activeStream.stopCapture()
        self.stream = nil
        self.isCapturing = false

        let sysSamples: [Float] = audioQueue.sync {
            let copy = self.systemAudioSamples
            self.systemAudioSamples.removeAll(keepingCapacity: false)
            return copy
        }

        // Si no llegó audio del sistema, devolvemos directamente el archivo del micrófono
        guard !sysSamples.isEmpty else {
            return micURL
        }

        // Cargar micrófono a 16 kHz Float32 y mezclar ambos canales
        let micSamples = (try? Self.loadMono16k(from: micURL)) ?? []
        let total = max(micSamples.count, sysSamples.count)
        guard total > 0 else { return micURL }

        var mixed = Array(repeating: Float(0), count: total)
        for i in 0..<total {
            let m = i < micSamples.count ? micSamples[i] : 0
            let s = i < sysSamples.count ? sysSamples[i] : 0
            mixed[i] = max(-1.0, min(1.0, (m + s) * 0.75))
        }

        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total)),
              let dst = buf.floatChannelData?[0] else {
            return micURL
        }
        buf.frameLength = AVAudioFrameCount(total)
        mixed.withUnsafeBufferPointer { src in
            if let base = src.baseAddress {
                dst.update(from: base, count: total)
            }
        }

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("talkless-meeting-\(UUID().uuidString).wav")
        let outFile = try AVAudioFile(forWriting: outURL, settings: format.settings)
        try outFile.write(from: buf)
        return outURL
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
        var length = 0
        var ptr: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(
            blockBuffer,
            atOffset: 0,
            lengthAtOffsetOut: nil,
            totalLengthOut: &length,
            dataPointerOut: &ptr
        )
        guard status == kCMBlockBufferNoErr, let ptr, length > 0 else { return }

        let count = length / MemoryLayout<Float>.size
        ptr.withMemoryRebound(to: Float.self, capacity: count) { fptr in
            self.systemAudioSamples.append(contentsOf: UnsafeBufferPointer(start: fptr, count: count))
        }
    }

    private static func loadMono16k(from url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let srcFmt = file.processingFormat
        guard let dstFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false) else {
            return []
        }
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0, let srcBuf = AVAudioPCMBuffer(pcmFormat: srcFmt, frameCapacity: frames) else { return [] }
        try file.read(into: srcBuf)

        guard let conv = AVAudioConverter(from: srcFmt, to: dstFmt) else { return [] }
        let cap = AVAudioFrameCount(Double(srcBuf.frameLength) * (16_000.0 / srcFmt.sampleRate)) + 1024
        guard let dstBuf = AVAudioPCMBuffer(pcmFormat: dstFmt, frameCapacity: cap) else { return [] }
        var err: NSError?
        var done = false
        conv.convert(to: dstBuf, error: &err) { _, st in
            if done { st.pointee = .endOfStream; return nil }
            done = true; st.pointee = .haveData; return srcBuf
        }
        guard err == nil, let ptr = dstBuf.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: ptr, count: Int(dstBuf.frameLength)))
    }
}
