import ActivityKit
import Foundation

public nonisolated struct RecordingActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var isPaused: Bool
        public var recordingStartDate: Date
        public var accumulatedSeconds: TimeInterval
        public var transcriptPreview: String
        public var audioLevel: Double

        public init(
            isPaused: Bool = false,
            recordingStartDate: Date = .now,
            accumulatedSeconds: TimeInterval = 0,
            transcriptPreview: String = "",
            audioLevel: Double = 0.2
        ) {
            self.isPaused = isPaused
            self.recordingStartDate = recordingStartDate
            self.accumulatedSeconds = accumulatedSeconds
            self.transcriptPreview = transcriptPreview
            self.audioLevel = audioLevel
        }
    }

    public var sourceLabel: String
    public var sourceSymbol: String

    public init(sourceLabel: String, sourceSymbol: String) {
        self.sourceLabel = sourceLabel
        self.sourceSymbol = sourceSymbol
    }
}
