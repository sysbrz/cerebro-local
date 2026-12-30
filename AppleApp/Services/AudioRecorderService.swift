import ActivityKit
import AVFoundation
import Foundation
import Observation
import Speech

struct RecordingResult: Sendable {
    let audioFileName: String
    let duration: TimeInterval
    let liveTranscript: String
    let segments: [TranscriptSegment]
}

enum AudioRecorderError: LocalizedError {
    case microphonePermissionDenied
    case audioInputUnavailable
    case audioSessionFailed(String)
    case engineStartFailed(String)

    var errorDescription: String? {
        switch self {
        case .microphonePermissionDenied:
            return "Permissão de microfone negada. Ative em Ajustes > Cérebro Local."
        case .audioInputUnavailable:
            #if targetEnvironment(simulator)
            return "Nenhuma entrada de microfone ativa foi detectada no Simulador (0 Hz). No menu do Simulador, selecione I/O → Audio Input → Microfone do Mac, ou toque em \"Digitar ideia manualmente\"."
            #else
            return "Entrada de microfone indisponível no momento. Verifique se outro app ou acessório Bluetooth está usando o áudio e tente novamente."
            #endif
        case .audioSessionFailed(let detail):
            return "Não foi possível preparar a sessão de áudio: \(detail)"
        case .engineStartFailed(let detail):
            return "Não foi possível iniciar a gravação: \(detail)"
        }
    }
}

private actor AudioSessionCoordinator {
    static let shared = AudioSessionCoordinator()

    func activateForRecording() async throws {
        let session = AVAudioSession.sharedInstance()
        #if targetEnvironment(simulator)
        let options: AVAudioSession.CategoryOptions = [.defaultToSpeaker]
        #else
        let options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothHFP]
        #endif

        try session.setCategory(.playAndRecord, mode: .default, options: options)
        try? session.setPreferredSampleRate(44_100)
        try? session.setPreferredIOBufferDuration(0.02)
        try await activateAsync(session: session)
    }

    func activateForPlayback() async throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        try await activateAsync(session: session)
    }

    func deactivate() async {
        let session = AVAudioSession.sharedInstance()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.deactivate(options: .notifyOthersOnDeactivation) { _, _ in
                continuation.resume()
            }
        }
    }

    private func activateAsync(session: AVAudioSession) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            session.activate(options: []) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}

@Observable
final class AudioRecorderService {
    var isRecording = false
    var isPaused = false
    var elapsedTime: TimeInterval = 0
    var waveformSamples: [Float] = Array(repeating: 0.08, count: 36)
    var liveTranscript: String = ""
    var isUsingOnDeviceSpeech = true
    var errorMessage: String?

    private var audioEngine: AVAudioEngine?
    private var audioFile: AVAudioFile?
    private var currentFileName: String?
    private var recordingStartDate: Date?
    private var accumulatedDuration: TimeInterval = 0
    private var timer: Timer?
    private var isSessionActive = false

    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var liveSegments: [TranscriptSegment] = []
    private var liveActivity: Activity<RecordingActivityAttributes>?
    private var lastActivityUpdate: Date = .distantPast

    func requestMicrophonePermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func startRecording(
        source: AudioSource = .mic,
        enableLiveTranscription: Bool = true
    ) async throws {
        errorMessage = nil
        let micGranted = await requestMicrophonePermission()
        guard micGranted else {
            throw AudioRecorderError.microphonePermissionDenied
        }

        let speechAuthorized: Bool
        if enableLiveTranscription {
            speechAuthorized = await SpeechTranscriptionService.requestAuthorization()
        } else {
            speechAuthorized = false
        }

        do {
            try await AudioSessionCoordinator.shared.activateForRecording()
            isSessionActive = true
        } catch {
            throw AudioRecorderError.audioSessionFailed(error.localizedDescription)
        }

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let outputFormat = inputNode.outputFormat(forBus: 0)
        let hardwareFormat = inputNode.inputFormat(forBus: 0)

        let validFormat: AVAudioFormat
        if outputFormat.sampleRate > 0 && outputFormat.channelCount > 0 {
            validFormat = outputFormat
        } else if hardwareFormat.sampleRate > 0 && hardwareFormat.channelCount > 0 {
            validFormat = hardwareFormat
        } else {
            cleanupResources()
            throw AudioRecorderError.audioInputUnavailable
        }

        let fileName = "\(UUID().uuidString).caf"
        let fileURL = AppConstants.audioFileURL(for: fileName)
        let audioFile: AVAudioFile
        do {
            audioFile = try AVAudioFile(forWriting: fileURL, settings: validFormat.settings)
        } catch {
            cleanupResources()
            throw AudioRecorderError.engineStartFailed(error.localizedDescription)
        }

        self.audioEngine = engine
        self.audioFile = audioFile
        self.currentFileName = fileName
        self.liveTranscript = ""
        self.liveSegments = []
        self.elapsedTime = 0
        self.accumulatedDuration = 0
        self.waveformSamples = Array(repeating: 0.08, count: 36)

        if speechAuthorized {
            configureLiveSpeechRecognizer()
        }

        let activeRequest = self.recognitionRequest
        let activeFile = audioFile

        do {
            try inputNode.__installTap(
                onBus: 0,
                bufferSize: 4096,
                format: validFormat,
                error: ()
            ) { [weak self] buffer, _ in
                try? activeFile.write(from: buffer)
                activeRequest?.append(buffer)

                let level = Self.computeNormalizedPower(from: buffer)
                Task { @MainActor [weak self] in
                    guard let self, self.isRecording, !self.isPaused else { return }
                    self.pushWaveformSample(level)
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            cleanupResources()
            throw AudioRecorderError.audioInputUnavailable
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            try? FileManager.default.removeItem(at: fileURL)
            cleanupResources()
            throw AudioRecorderError.engineStartFailed(error.localizedDescription)
        }

        self.isRecording = true
        self.isPaused = false
        self.recordingStartDate = .now
        startTimer()
        startLiveActivity(source: source)
    }

    func togglePause() {
        guard isRecording, let engine = audioEngine else { return }
        if isPaused {
            try? engine.start()
            recordingStartDate = .now
            isPaused = false
            startTimer()
            updateLiveActivity(force: true)
        } else {
            if let start = recordingStartDate {
                accumulatedDuration += Date().timeIntervalSince(start)
            }
            engine.pause()
            stopTimer()
            isPaused = true
            updateLiveActivity(force: true)
        }
    }

    func stopRecording() -> RecordingResult? {
        guard isRecording else { return nil }

        if !isPaused, let start = recordingStartDate {
            accumulatedDuration += Date().timeIntervalSince(start)
        }
        let finalDuration = max(elapsedTime, accumulatedDuration)

        stopTimer()
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        recognitionRequest?.endAudio()
        recognitionTask?.finish()

        let resultFileName = currentFileName
        let capturedTranscript = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let capturedSegments = liveSegments

        cleanupResources()

        guard let resultFileName else { return nil }
        return RecordingResult(
            audioFileName: resultFileName,
            duration: finalDuration,
            liveTranscript: capturedTranscript,
            segments: capturedSegments
        )
    }

    func cancelRecording() {
        stopTimer()
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()

        if let fileName = currentFileName {
            try? FileManager.default.removeItem(at: AppConstants.audioFileURL(for: fileName))
        }
        cleanupResources()
    }

    private func configureLiveSpeechRecognizer() {
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: AppConstants.preferredLocaleIdentifier))
            ?? SFSpeechRecognizer()
        guard let recognizer, recognizer.isAvailable else { return }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
            isUsingOnDeviceSpeech = true
        } else {
            isUsingOnDeviceSpeech = false
        }

        self.speechRecognizer = recognizer
        self.recognitionRequest = request
        self.recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            if let result {
                let text = result.bestTranscription.formattedString
                let rawSegments = result.bestTranscription.segments.map { seg in
                    TranscriptSegment(
                        text: seg.substring,
                        startTime: seg.timestamp,
                        endTime: seg.timestamp + max(seg.duration, 0.1)
                    )
                }
                Task { @MainActor [weak self] in
                    self?.liveTranscript = text
                    self?.liveSegments = Self.compactWordSegments(rawSegments)
                    self?.updateLiveActivity(force: false)
                }
            }
            if error != nil {
                // Live recognition may finish early; file transcription acts as fallback if needed.
            }
        }
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let start = self.recordingStartDate, !self.isPaused else { return }
                self.elapsedTime = self.accumulatedDuration + Date().timeIntervalSince(start)
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func pushWaveformSample(_ value: Float) {
        if waveformSamples.count >= 36 {
            waveformSamples.removeFirst()
        }
        waveformSamples.append(max(0.06, min(1.0, value)))
    }

    private func cleanupResources() {
        audioEngine = nil
        audioFile = nil
        currentFileName = nil
        recordingStartDate = nil
        recognitionRequest = nil
        recognitionTask = nil
        speechRecognizer = nil
        isRecording = false
        isPaused = false
        endLiveActivity()
        if isSessionActive {
            isSessionActive = false
            Task {
                await AudioSessionCoordinator.shared.deactivate()
            }
        }
    }

    private func startLiveActivity(source: AudioSource) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = RecordingActivityAttributes(
            sourceLabel: source.label,
            sourceSymbol: source.systemImage
        )
        let state = RecordingActivityAttributes.ContentState(
            isPaused: false,
            recordingStartDate: recordingStartDate ?? .now,
            accumulatedSeconds: 0,
            transcriptPreview: "",
            audioLevel: 0.2
        )
        let content = ActivityContent(state: state, staleDate: nil)
        liveActivity = try? Activity.request(
            attributes: attributes,
            content: content,
            pushType: nil
        )
        lastActivityUpdate = .now
    }

    private func updateLiveActivity(force: Bool) {
        guard let activity = liveActivity else { return }
        let now = Date()
        if !force && now.timeIntervalSince(lastActivityUpdate) < 1.2 { return }
        lastActivityUpdate = now

        let preview = String(liveTranscript.suffix(90))
        let state = RecordingActivityAttributes.ContentState(
            isPaused: isPaused,
            recordingStartDate: recordingStartDate ?? now,
            accumulatedSeconds: accumulatedDuration,
            transcriptPreview: preview,
            audioLevel: Double(waveformSamples.last ?? 0.2)
        )
        let content = ActivityContent(state: state, staleDate: nil)
        Task {
            await activity.update(content)
        }
    }

    private func endLiveActivity() {
        guard let activity = liveActivity else { return }
        liveActivity = nil
        let finalState = RecordingActivityAttributes.ContentState(
            isPaused: true,
            recordingStartDate: .now,
            accumulatedSeconds: elapsedTime,
            transcriptPreview: String(liveTranscript.suffix(90)),
            audioLevel: 0
        )
        let content = ActivityContent(state: finalState, staleDate: nil)
        Task {
            await activity.end(content, dismissalPolicy: .immediate)
        }
    }

    private nonisolated static func compactWordSegments(_ words: [TranscriptSegment]) -> [TranscriptSegment] {
        guard !words.isEmpty else { return [] }
        var grouped: [TranscriptSegment] = []
        var buffer: [String] = []
        var start = words[0].startTime
        var end = words[0].endTime

        for (index, item) in words.enumerated() {
            let gap = index > 0 ? item.startTime - end : 0
            if !buffer.isEmpty && (gap > 1.1 || buffer.count >= 14) {
                grouped.append(TranscriptSegment(text: buffer.joined(separator: " "), startTime: start, endTime: end))
                buffer = [item.text]
                start = item.startTime
                end = item.endTime
            } else {
                if buffer.isEmpty { start = item.startTime }
                buffer.append(item.text)
                end = item.endTime
            }
        }
        if !buffer.isEmpty {
            grouped.append(TranscriptSegment(text: buffer.joined(separator: " "), startTime: start, endTime: end))
        }
        return grouped
    }

    private nonisolated static func computeNormalizedPower(from buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0.08 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0.08 }

        var sum: Float = 0
        for i in 0..<frameLength {
            let sample = channelData[i]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(frameLength))
        let db = 20 * log10(max(rms, 0.00001))
        let normalized = (db + 50) / 45
        return max(0.06, min(1.0, normalized))
    }
}

@Observable
final class AudioPlayerService: NSObject, AVAudioPlayerDelegate {
    var isPlaying = false
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var playbackRate: Float = 1.0
    var loadedURL: URL?

    private var player: AVAudioPlayer?
    private var timer: Timer?

    static let supportedRates: [Float] = [1.0, 1.5, 2.0]

    func load(url: URL) {
        stop()
        do {
            let audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer.enableRate = true
            audioPlayer.rate = playbackRate
            audioPlayer.delegate = self
            audioPlayer.prepareToPlay()

            self.player = audioPlayer
            self.loadedURL = url
            self.duration = audioPlayer.duration
            self.currentTime = 0
        } catch {
            self.player = nil
            self.loadedURL = nil
        }
    }

    func togglePlayPause() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            stopTimer()
        } else {
            let rate = playbackRate
            Task { [weak self] in
                try? await AudioSessionCoordinator.shared.activateForPlayback()
                guard let self, let activePlayer = self.player else { return }
                activePlayer.rate = rate
                activePlayer.play()
                self.isPlaying = true
                self.startTimer()
            }
        }
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        let clamped = max(0, min(time, player.duration))
        player.currentTime = clamped
        currentTime = clamped
    }

    func cycleRate() {
        guard let idx = Self.supportedRates.firstIndex(of: playbackRate) else {
            playbackRate = 1.0
            player?.rate = 1.0
            return
        }
        let next = Self.supportedRates[(idx + 1) % Self.supportedRates.count]
        playbackRate = next
        if isPlaying {
            player?.rate = next
        }
    }

    func stop() {
        stopTimer()
        player?.stop()
        isPlaying = false
        currentTime = 0
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
                if !player.isPlaying {
                    self.isPlaying = false
                    self.stopTimer()
                }
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.isPlaying = false
            self?.currentTime = 0
            self?.stopTimer()
        }
    }
}
