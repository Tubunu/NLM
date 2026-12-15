import ActivityKit
import SwiftUI
import WidgetKit

@main
struct NLMusicWidgetBundle: WidgetBundle {
    var body: some Widget {
        NLMusicLiveActivityWidget()
    }
}

struct NLMusicLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NLMusicActivityAttributes.self) { context in
            // Lock Screen Live Activity Banner
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: context.state.isPlaying ? "waveform" : "pause.circle")
                        .foregroundStyle(.pink)
                    Text("\(context.state.title) · \(context.state.artist)")
                        .font(.subheadline.bold())
                        .lineLimit(1)
                    Spacer()
                    Text(context.state.sourceLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Text(context.state.currentLyric)
                    .font(.headline)
                    .lineLimit(1)

                Text(context.state.nextLyric)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                ProgressView(timerInterval: context.state.startTime...context.state.endTime, countsDown: false)
                    .tint(.pink)
            }
            .padding(14)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "music.note")
                        .font(.title2)
                        .foregroundStyle(.pink)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(context.state.title)
                            .font(.subheadline.bold())
                            .lineLimit(1)
                        Text(context.state.currentLyric)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.pink)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.isPlaying ? "PLAY" : "PAUSE")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(timerInterval: context.state.startTime...context.state.endTime, countsDown: false)
                        .tint(.pink)
                }
            } compactLeading: {
                Image(systemName: "music.note")
                    .foregroundStyle(.pink)
            } compactTrailing: {
                Text(context.state.currentLyric)
                    .font(.caption2)
                    .lineLimit(1)
                    .frame(maxWidth: 96)
            } minimal: {
                Image(systemName: "waveform")
                    .foregroundStyle(.pink)
            }
        }
    }
}
