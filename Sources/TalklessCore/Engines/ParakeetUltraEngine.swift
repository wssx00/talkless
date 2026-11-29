@preconcurrency import AVFoundation
@preconcurrency import CoreML
import Foundation

/// Motor nativo CoreML para NVIDIA Parakeet Ultra TDT v3 (compatible con macOS 14+ e iOS 17+).
public final class ParakeetUltraEngine: TranscriptionEngine, @unchecked Sendable {
    public let kind: TranscriptionEngineKind = .parakeetUltra
    private let modelDirectory: URL
    private let trimSilence: Bool

    public init(modelDirectory: URL, trimSilence: Bool = true) {
        self.modelDirectory = modelDirectory
        self.trimSilence = trimSilence
    }

    public static var defaultModelDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        #if os(macOS)
        return appSupport.appendingPathComponent("FluidAudio/Models/parakeet-ultra", isDirectory: true)
        #else
        return appSupport.appendingPathComponent("Talkless/Models/parakeet-ultra", isDirectory: true)
        #endif
    }

    public static func isModelAvailable(at directory: URL) -> Bool {
        let fm = FileManager.default
        let required = [
            "Preprocessor.mlmodelc",
            "Encoder.mlmodelc",
            "Decoder.mlmodelc",
            "JointDecisionv3.mlmodelc",
            "parakeet_v3_vocab.json"
        ]
        return required.allSatisfy { fm.fileExists(atPath: directory.appendingPathComponent($0).path) }
    }

    public func transcribe(audioFileURL: URL, localeIdentifier: String) async throws -> String {
        try await transcribeWithProgress(audioFileURL: audioFileURL, localeIdentifier: localeIdentifier, onProgress: nil)
    }

    public func transcribeWithProgress(
        audioFileURL: URL,
        localeIdentifier: String,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> String {
        let loaded = try await ParakeetModelStore.shared.load(from: modelDirectory)
        var samples = try Self.loadMono16kFloatSamples(from: audioFileURL)
        guard !samples.isEmpty else {
            throw TranscriptionError.emptyTranscript
        }

        if trimSilence {
            samples = Self.trimLeadingAndTrailingSilence(samples)
            if samples.isEmpty {
                throw TranscriptionError.emptyTranscript
            }
        }

        // Parakeet Preprocessor recibe ventanas de hasta 15s (240,000 muestras @ 16kHz)
        let chunkSize = 240_000
        let totalChunks = max(1, Int(ceil(Double(samples.count) / Double(chunkSize))))
        var transcriptParts: [String] = []
        var offset = 0
        var chunkIndex = 0

        while offset < samples.count {
            let end = min(offset + chunkSize, samples.count)
            let chunk = Array(samples[offset..<end])
            let piece = try loaded.transcribeChunk(chunk)
            if !piece.isEmpty {
                transcriptParts.append(piece)
            }
            chunkIndex += 1
            onProgress?(Double(chunkIndex) / Double(totalChunks))
            offset = end
        }

        let finalText = transcriptParts
            .joined(separator: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if finalText.isEmpty {
            throw TranscriptionError.emptyTranscript
        }
        return finalText
    }

    /// Lee cualquier archivo de audio soportado por AVFoundation y lo convierte a Float32 16kHz mono.
    private static func loadMono16kFloatSamples(from url: URL) throws -> [Float] {
        let audioFile = try AVAudioFile(forReading: url)
        let sourceFormat = audioFile.processingFormat
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        ) else {
            throw TranscriptionError.notConfigured("No se pudo crear formato de audio 16 kHz Float32.")
        }

        let totalFrames = AVAudioFrameCount(audioFile.length)
        guard let sourceBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: totalFrames) else {
            throw TranscriptionError.emptyTranscript
        }
        try audioFile.read(into: sourceBuffer)

        if sourceFormat.sampleRate == 16_000,
           sourceFormat.channelCount == 1,
           sourceFormat.commonFormat == .pcmFormatFloat32,
           let ptr = sourceBuffer.floatChannelData?[0] {
            return Array(UnsafeBufferPointer(start: ptr, count: Int(sourceBuffer.frameLength)))
        }

        guard let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            throw TranscriptionError.notConfigured("No se pudo inicializar AVAudioConverter a 16 kHz.")
        }

        let ratio = 16_000.0 / sourceFormat.sampleRate
        let outCapacity = AVAudioFrameCount(Double(sourceBuffer.frameLength) * ratio) + 1024
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else {
            throw TranscriptionError.emptyTranscript
        }

        var error: NSError?
        var consumed = false
        converter.convert(to: outBuffer, error: &error) { _, outStatus in
            if consumed {
                outStatus.pointee = .endOfStream
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return sourceBuffer
        }

        if let error {
            throw error
        }
        guard let ptr = outBuffer.floatChannelData?[0] else {
            return []
        }
        return Array(UnsafeBufferPointer(start: ptr, count: Int(outBuffer.frameLength)))
    }

    /// Recorta silencios largos al inicio y final (VAD basado en energía RMS por ventanas de 20 ms)
    /// manteniendo 250 ms de margen para que Parakeet no pierda consonantes iniciales ni finales.
    private static func trimLeadingAndTrailingSilence(_ samples: [Float]) -> [Float] {
        let windowSize = 320 // 20 ms @ 16 kHz
        guard samples.count > windowSize * 4 else { return samples }

        let threshold: Float = 0.008
        var firstVoice = -1
        var lastVoice = -1

        var i = 0
        while i + windowSize <= samples.count {
            var sumSq: Float = 0
            for j in i..<(i + windowSize) {
                let v = samples[j]
                sumSq += v * v
            }
            let rms = sqrt(sumSq / Float(windowSize))
            if rms >= threshold {
                if firstVoice == -1 { firstVoice = i }
                lastVoice = i + windowSize
            }
            i += windowSize
        }

        guard firstVoice != -1, lastVoice > firstVoice else {
            // Si todo fue muy bajo, devolver original para no descartar voz susurrada
            return samples
        }

        let pad = 4_000 // 250 ms @ 16 kHz
        let start = max(0, firstVoice - pad)
        let end = min(samples.count, lastVoice + pad)
        return Array(samples[start..<end])
    }
}

/// Cachea los 4 modelos CoreML de Parakeet en memoria para evitar recargas entre dictados.
private actor ParakeetModelStore {
    static let shared = ParakeetModelStore()

    private var cachedPath: String?
    private var cachedPipeline: ParakeetCoreMLPipeline?

    func load(from directory: URL) throws -> ParakeetCoreMLPipeline {
        if let cachedPipeline, cachedPath == directory.path {
            return cachedPipeline
        }
        guard ParakeetUltraEngine.isModelAvailable(at: directory) else {
            throw TranscriptionError.notConfigured(
                "No se encontró Parakeet Ultra en \(directory.path). Verifica la ruta en Motores e IA."
            )
        }
        let pipeline = try ParakeetCoreMLPipeline(modelDirectory: directory)
        self.cachedPath = directory.path
        self.cachedPipeline = pipeline
        return pipeline
    }
}

/// Pipeline CoreML completo: Preprocessor -> Encoder -> TDT Greedy (Decoder + JointDecisionv3).
private final class ParakeetCoreMLPipeline: @unchecked Sendable {
    private let preprocessor: MLModel
    private let encoder: MLModel
    private let decoder: MLModel
    private let joint: MLModel
    private let vocab: [Int: String]

    private let blankId: Int32 = 8192
    private let maxAudioSamples = 240_000
    private let maxSymbolsPerFrame = 10

    init(modelDirectory: URL) throws {
        // Encoder pesado va en Neural Engine; Preprocessor (STFT/log-mel), Decoder y Joint
        // deben correr en CPU para evitar desbordamiento Float16 en ANE.
        let neuralConfig = MLModelConfiguration()
        neuralConfig.computeUnits = .cpuAndNeuralEngine

        let cpuOnlyConfig = MLModelConfiguration()
        cpuOnlyConfig.computeUnits = .cpuOnly

        self.preprocessor = try MLModel(
            contentsOf: modelDirectory.appendingPathComponent("Preprocessor.mlmodelc"),
            configuration: cpuOnlyConfig
        )
        self.encoder = try MLModel(
            contentsOf: modelDirectory.appendingPathComponent("Encoder.mlmodelc"),
            configuration: neuralConfig
        )
        self.decoder = try MLModel(
            contentsOf: modelDirectory.appendingPathComponent("Decoder.mlmodelc"),
            configuration: cpuOnlyConfig
        )
        self.joint = try MLModel(
            contentsOf: modelDirectory.appendingPathComponent("JointDecisionv3.mlmodelc"),
            configuration: cpuOnlyConfig
        )

        let vocabURL = modelDirectory.appendingPathComponent("parakeet_v3_vocab.json")
        let vocabData = try Data(contentsOf: vocabURL)
        let rawMap = try JSONDecoder().decode([String: String].self, from: vocabData)
        var parsed: [Int: String] = [:]
        parsed.reserveCapacity(rawMap.count)
        for (key, value) in rawMap {
            if let id = Int(key) {
                parsed[id] = value
            }
        }
        self.vocab = parsed
    }

    func transcribeChunk(_ samples: [Float]) throws -> String {
        let actualLength = min(samples.count, maxAudioSamples)

        // 1. Preprocessor: audio_signal [1, 240000], audio_length [1]
        let audioSignal = try MLMultiArray(shape: [1, NSNumber(value: maxAudioSamples)], dataType: .float32)
        let signalPtr = audioSignal.dataPointer.assumingMemoryBound(to: Float.self)
        signalPtr.initialize(repeating: 0, count: maxAudioSamples)
        samples.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress {
                signalPtr.update(from: base, count: actualLength)
            }
        }

        let audioLength = try MLMultiArray(shape: [1], dataType: .int32)
        audioLength.dataPointer.assumingMemoryBound(to: Int32.self)[0] = Int32(actualLength)

        let preOut = try preprocessor.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "audio_signal": MLFeatureValue(multiArray: audioSignal),
            "audio_length": MLFeatureValue(multiArray: audioLength)
        ]))

        guard let mel = preOut.featureValue(for: "mel")?.multiArrayValue,
              let melLength = preOut.featureValue(for: "mel_length")?.multiArrayValue else {
            throw TranscriptionError.notConfigured("Salida inesperada de Preprocessor.mlmodelc")
        }

        // 2. Encoder: mel [1, 128, 1501], mel_length [1] -> encoder [1, 1024, 188], encoder_length [1]
        let encOut = try encoder.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "mel": MLFeatureValue(multiArray: mel),
            "mel_length": MLFeatureValue(multiArray: melLength)
        ]))

        guard let encoderFeatures = encOut.featureValue(for: "encoder")?.multiArrayValue,
              let encoderLengthArr = encOut.featureValue(for: "encoder_length")?.multiArrayValue else {
            throw TranscriptionError.notConfigured("Salida inesperada de Encoder.mlmodelc")
        }

        let encoderLength = min(Int(encoderLengthArr.dataPointer.assumingMemoryBound(to: Int32.self)[0]), 188)
        guard encoderLength > 0 else { return "" }

        // 3. Estado inicial del Decoder: h_in [2, 1, 640], c_in [2, 1, 640], targets [1, 1] = blankId
        var hState = try makeZeroArray(shape: [2, 1, 640])
        var cState = try makeZeroArray(shape: [2, 1, 640])
        let targetLength = try MLMultiArray(shape: [1], dataType: .int32)
        targetLength.dataPointer.assumingMemoryBound(to: Int32.self)[0] = 1

        var (decoderStep, nextH, nextC) = try runDecoder(
            tokenId: blankId,
            targetLength: targetLength,
            hIn: hState,
            cIn: cState
        )
        hState = nextH
        cState = nextC

        // Buffer reutilizable para encoder_step [1, 1024, 1]
        let encoderStep = try MLMultiArray(shape: [1, 1024, 1], dataType: .float32)
        let encStepPtr = encoderStep.dataPointer.assumingMemoryBound(to: Float.self)
        let encStepStrideC = encoderStep.strides[1].intValue
        let encPtr = encoderFeatures.dataPointer.assumingMemoryBound(to: Float.self)
        let encStrideC = encoderFeatures.strides[1].intValue
        let encStrideT = encoderFeatures.strides[2].intValue

        // 4. Bucle TDT Greedy
        var emittedTokens: [Int] = []
        var t = 0
        var symbolsOnFrame = 0

        while t < encoderLength {
            for c in 0..<1024 {
                encStepPtr[c * encStepStrideC] = encPtr[c * encStrideC + t * encStrideT]
            }

            let jointOut = try joint.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                "encoder_step": MLFeatureValue(multiArray: encoderStep),
                "decoder_step": MLFeatureValue(multiArray: decoderStep)
            ]))

            guard let tokenIdArr = jointOut.featureValue(for: "token_id")?.multiArrayValue,
                  let durationArr = jointOut.featureValue(for: "duration")?.multiArrayValue else {
                break
            }

            let tokenId = tokenIdArr.dataPointer.assumingMemoryBound(to: Int32.self)[0]
            let duration = Int(durationArr.dataPointer.assumingMemoryBound(to: Int32.self)[0])

            if tokenId == blankId {
                t += max(1, duration)
                symbolsOnFrame = 0
            } else {
                emittedTokens.append(Int(tokenId))
                let decResult = try runDecoder(
                    tokenId: tokenId,
                    targetLength: targetLength,
                    hIn: hState,
                    cIn: cState
                )
                decoderStep = decResult.decoderStep
                hState = decResult.hOut
                cState = decResult.cOut

                if duration > 0 {
                    t += duration
                    symbolsOnFrame = 0
                } else {
                    symbolsOnFrame += 1
                    if symbolsOnFrame >= maxSymbolsPerFrame {
                        t += 1
                        symbolsOnFrame = 0
                    }
                }
            }
        }

        return decodeTokens(emittedTokens)
    }

    private func runDecoder(
        tokenId: Int32,
        targetLength: MLMultiArray,
        hIn: MLMultiArray,
        cIn: MLMultiArray
    ) throws -> (decoderStep: MLMultiArray, hOut: MLMultiArray, cOut: MLMultiArray) {
        let targets = try MLMultiArray(shape: [1, 1], dataType: .int32)
        targets.dataPointer.assumingMemoryBound(to: Int32.self)[0] = tokenId

        let out = try decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "targets": MLFeatureValue(multiArray: targets),
            "target_length": MLFeatureValue(multiArray: targetLength),
            "h_in": MLFeatureValue(multiArray: hIn),
            "c_in": MLFeatureValue(multiArray: cIn)
        ]))

        guard let dec = out.featureValue(for: "decoder")?.multiArrayValue,
              let hOut = out.featureValue(for: "h_out")?.multiArrayValue,
              let cOut = out.featureValue(for: "c_out")?.multiArrayValue else {
            throw TranscriptionError.notConfigured("Salida inesperada de Decoder.mlmodelc")
        }
        return (dec, hOut, cOut)
    }

    private func makeZeroArray(shape: [NSNumber]) throws -> MLMultiArray {
        let arr = try MLMultiArray(shape: shape, dataType: .float32)
        let total = shape.reduce(1) { $0 * $1.intValue }
        arr.dataPointer.assumingMemoryBound(to: Float.self).initialize(repeating: 0, count: total)
        return arr
    }

    private func decodeTokens(_ tokenIds: [Int]) -> String {
        var result = ""
        for id in tokenIds {
            guard let piece = vocab[id] else { continue }
            if piece.hasPrefix("<") && piece.hasSuffix(">") {
                continue
            }
            result += piece
        }
        return result
            .replacingOccurrences(of: "\u{2581}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
