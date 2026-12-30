import AVFoundation
import CoreMedia
import Foundation
import Speech

nonisolated struct TranscriptionResult: Sendable, Equatable {
    let transcript: String
    let segments: [TranscriptSegment]
    let engineUsed: String
}

enum SpeechTranscriptionError: LocalizedError {
    case permissionDenied
    case recognizerUnavailable
    case emptyTranscription
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Permissão de reconhecimento de fala negada. Ative em Ajustes > Cérebro Local."
        case .recognizerUnavailable:
            return "Reconhecimento de fala em Português indisponível no momento."
        case .emptyTranscription:
            return "Não foi possível detectar fala neste áudio."
        case .recognitionFailed(let reason):
            return "Falha ao transcrever o áudio: \(reason)"
        }
    }
}

struct SpeechTranscriptionService: Sendable {
    private static let chunkDurationSeconds: Double = 50

    static var supportsOnDevicePortuguese: Bool {
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: AppConstants.preferredLocaleIdentifier))
            ?? SFSpeechRecognizer()
        return recognizer?.supportsOnDeviceRecognition ?? false
    }

    static var supportsModernSpeechAnalyzer: Bool {
        if #available(iOS 26.0, *) {
            return SpeechTranscriber.isAvailable
        }
        return false
    }

    static var authorizationStatus: SFSpeechRecognizerAuthorizationStatus {
        SFSpeechRecognizer.authorizationStatus()
    }

    static func requestAuthorization() async -> Bool {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current == .authorized { return true }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    static func audioDuration(for url: URL) async -> TimeInterval {
        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(duration)
            return seconds.isFinite && seconds > 0 ? seconds : 0
        } catch {
            return 0
        }
    }

    func transcribeAudioFile(
        at url: URL,
        localeIdentifier: String = AppConstants.preferredLocaleIdentifier
    ) async throws -> TranscriptionResult {
        let authorized = await Self.requestAuthorization()
        guard authorized else {
            throw SpeechTranscriptionError.permissionDenied
        }

        let preparedURL = await prepareCompatibleAudioURLIfNeeded(from: url)
        defer {
            if preparedURL != url {
                try? FileManager.default.removeItem(at: preparedURL)
            }
        }

        // 1. Primary (iOS 26/27): SpeechAnalyzer + SpeechTranscriber (handles long WhatsApp audios natively offline)
        if #available(iOS 26.0, *), SpeechTranscriber.isAvailable {
            if let modernResult = try? await transcribeWithSpeechAnalyzer(
                url: preparedURL,
                localeIdentifier: localeIdentifier
            ), !modernResult.transcript.isEmpty {
                return modernResult
            }
        }

        // 2. Fallback: Classic SFSpeechRecognizer with automatic chunking for long audios (> 50s)
        return try await transcribeWithChunkedClassicRecognizer(
            url: preparedURL,
            localeIdentifier: localeIdentifier
        )
    }

    // MARK: - iOS 26/27 SpeechAnalyzer + SpeechTranscriber

    @available(iOS 26.0, *)
    private func transcribeWithSpeechAnalyzer(
        url: URL,
        localeIdentifier: String
    ) async throws -> TranscriptionResult {
        let requestedLocale = Locale(identifier: localeIdentifier)
        let installed = await SpeechTranscriber.installedLocales
        let supportedLocale = await SpeechTranscriber.supportedLocale(equivalentTo: requestedLocale)
        guard let locale = supportedLocale,
              installed.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }) else {
            throw SpeechTranscriptionError.recognizerUnavailable
        }

        let transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [],
            attributeOptions: [.audioTimeRange]
        )

        let audioFile = try AVAudioFile(forReading: url)
        let analyzer = SpeechAnalyzer(modules: [transcriber])

        let collectTask = Task<[TranscriptSegment], Error> {
            var collected: [TranscriptSegment] = []
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let start = max(0, CMTimeGetSeconds(result.range.start))
                let end = max(start, CMTimeGetSeconds(result.range.end))
                collected.append(
                    TranscriptSegment(
                        text: text,
                        startTime: start.isFinite ? start : 0,
                        endTime: end.isFinite ? end : start
                    )
                )
            }
            return collected
        }

        _ = try await analyzer.analyzeSequence(from: audioFile)
        try await analyzer.finalizeAndFinishThroughEndOfInput()

        let segments = try await collectTask.value
        let fullText = segments
            .map(\.text)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !fullText.isEmpty else {
            throw SpeechTranscriptionError.emptyTranscription
        }

        return TranscriptionResult(
            transcript: fullText,
            segments: segments,
            engineUsed: "SpeechAnalyzer (iOS 27 Local)"
        )
    }

    // MARK: - Chunked Fallback for Long WhatsApp Audios (SFSpeechRecognizer)

    private func transcribeWithChunkedClassicRecognizer(
        url: URL,
        localeIdentifier: String
    ) async throws -> TranscriptionResult {
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
            ?? SFSpeechRecognizer()
        guard let recognizer, recognizer.isAvailable else {
            throw SpeechTranscriptionError.recognizerUnavailable
        }

        let totalDuration = await Self.audioDuration(for: url)
        if totalDuration <= Self.chunkDurationSeconds + 5 {
            let single = try await recognizeSingleFile(url: url, recognizer: recognizer, offsetSeconds: 0)
            return TranscriptionResult(
                transcript: single.text,
                segments: single.segments,
                engineUsed: recognizer.supportsOnDeviceRecognition ? "Speech Local (pt-BR)" : "Speech iOS"
            )
        }

        // Split long WhatsApp audios into 50s chunks to avoid SFSpeechRecognizer duration limits
        var combinedTexts: [String] = []
        var combinedSegments: [TranscriptSegment] = []
        var offset: Double = 0

        while offset < totalDuration {
            let chunkLength = min(Self.chunkDurationSeconds, totalDuration - offset)
            if chunkLength < 0.8 { break }

            if let chunkURL = await exportAudioChunk(from: url, start: offset, duration: chunkLength) {
                defer { try? FileManager.default.removeItem(at: chunkURL) }
                if let chunkResult = try? await recognizeSingleFile(
                    url: chunkURL,
                    recognizer: recognizer,
                    offsetSeconds: offset
                ), !chunkResult.text.isEmpty {
                    combinedTexts.append(chunkResult.text)
                    combinedSegments.append(contentsOf: chunkResult.segments)
                }
            }
            offset += Self.chunkDurationSeconds
        }

        let merged = combinedTexts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !merged.isEmpty else {
            throw SpeechTranscriptionError.emptyTranscription
        }

        return TranscriptionResult(
            transcript: merged,
            segments: combinedSegments,
            engineUsed: recognizer.supportsOnDeviceRecognition ? "Speech Local (Long Audio)" : "Speech iOS (Long Audio)"
        )
    }

    private func recognizeSingleFile(
        url: URL,
        recognizer: SFSpeechRecognizer,
        offsetSeconds: TimeInterval
    ) async throws -> (text: String, segments: [TranscriptSegment]) {
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        return try await withCheckedThrowingContinuation { continuation in
            var didResume = false
            recognizer.recognitionTask(with: request) { result, error in
                guard !didResume else { return }
                if let error {
                    didResume = true
                    continuation.resume(throwing: SpeechTranscriptionError.recognitionFailed(error.localizedDescription))
                    return
                }
                if let result, result.isFinal {
                    didResume = true
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    let grouped = Self.groupPhraseSegments(
                        from: result.bestTranscription.segments,
                        offset: offsetSeconds
                    )
                    continuation.resume(returning: (text, grouped))
                }
            }
        }
    }

    private static func groupPhraseSegments(
        from wordSegments: [SFTranscriptionSegment],
        offset: TimeInterval
    ) -> [TranscriptSegment] {
        guard !wordSegments.isEmpty else { return [] }
        var phrases: [TranscriptSegment] = []
        var bufferWords: [String] = []
        var phraseStart: TimeInterval = offset + wordSegments[0].timestamp
        var phraseEnd: TimeInterval = phraseStart

        for (index, seg) in wordSegments.enumerated() {
            let wordStart = offset + seg.timestamp
            let wordEnd = wordStart + max(seg.duration, 0.1)
            let gap = index > 0 ? wordStart - phraseEnd : 0

            let shouldSplit = !bufferWords.isEmpty && (gap > 1.1 || bufferWords.count >= 16)
            if shouldSplit {
                phrases.append(
                    TranscriptSegment(
                        text: bufferWords.joined(separator: " "),
                        startTime: phraseStart,
                        endTime: phraseEnd
                    )
                )
                bufferWords = [seg.substring]
                phraseStart = wordStart
                phraseEnd = wordEnd
            } else {
                if bufferWords.isEmpty { phraseStart = wordStart }
                bufferWords.append(seg.substring)
                phraseEnd = wordEnd
            }
        }

        if !bufferWords.isEmpty {
            phrases.append(
                TranscriptSegment(
                    text: bufferWords.joined(separator: " "),
                    startTime: phraseStart,
                    endTime: phraseEnd
                )
            )
        }
        return phrases
    }

    private func exportAudioChunk(from url: URL, start: Double, duration: Double) async -> URL? {
        let asset = AVURLAsset(url: url)
        guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            return nil
        }
        exportSession.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            duration: CMTime(seconds: duration, preferredTimescale: 600)
        )
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("chunk-\(UUID().uuidString).m4a")
        do {
            try await exportSession.export(to: tempURL, as: .m4a)
            return tempURL
        } catch {
            return nil
        }
    }

    /// WhatsApp voice notes often arrive as `.opus` or `.ogg` containers.
    /// Attempts conversion via AVAssetExportSession to `.m4a`, or PCM `.caf` fallback via AVAudioFile.
    private func prepareCompatibleAudioURLIfNeeded(from url: URL) async -> URL {
        let ext = url.pathExtension.lowercased()
        let directlySupported: Set<String> = ["m4a", "caf", "wav", "mp3", "aac", "aiff"]
        if directlySupported.contains(ext) {
            return url
        }

        let asset = AVURLAsset(url: url)
        if let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) {
            let tempM4A = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(UUID().uuidString).m4a")
            do {
                try await exportSession.export(to: tempM4A, as: .m4a)
                return tempM4A
            } catch {
                // Fall through to AVAudioFile conversion attempt
            }
        }

        if let convertedCAF = transcodeViaAVAudioFile(from: url) {
            return convertedCAF
        }
        return url
    }

    private func transcodeViaAVAudioFile(from url: URL) -> URL? {
        guard let inputFile = try? AVAudioFile(forReading: url) else { return nil }
        let processingFormat = inputFile.processingFormat
        let tempCAF = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).caf")
        guard let outputFile = try? AVAudioFile(
            forWriting: tempCAF,
            settings: processingFormat.settings
        ) else {
            return nil
        }

        let frameCapacity: AVAudioFrameCount = 8192
        guard let buffer = AVAudioPCMBuffer(pcmFormat: processingFormat, frameCapacity: frameCapacity) else {
            return nil
        }

        while inputFile.framePosition < inputFile.length {
            do {
                try inputFile.read(into: buffer)
                if buffer.frameLength == 0 { break }
                try outputFile.write(from: buffer)
            } catch {
                break
            }
        }
        return tempCAF
    }
}
