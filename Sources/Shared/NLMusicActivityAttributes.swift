import ActivityKit
import Foundation

public struct NLMusicActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var title: String
        public var artist: String
        public var sourceLabel: String
        public var currentLyric: String
        public var nextLyric: String
        public var isPlaying: Bool
        public var startTime: Date
        public var endTime: Date

        public init(
            title: String,
            artist: String,
            sourceLabel: String,
            currentLyric: String,
            nextLyric: String,
            isPlaying: Bool,
            startTime: Date,
            endTime: Date
        ) {
            self.title = title
            self.artist = artist
            self.sourceLabel = sourceLabel
            self.currentLyric = currentLyric
            self.nextLyric = nextLyric
            self.isPlaying = isPlaying
            self.startTime = startTime
            self.endTime = endTime
        }
    }

    public var trackID: String

    public init(trackID: String) {
        self.trackID = trackID
    }
}
