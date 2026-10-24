import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RainfallWidgets: WidgetBundle {
    var body: some Widget {
        RainfallLiveActivity()
    }
}

/// RF-502: lock screen and Dynamic Island countdown in the app's style.
/// The countdown uses the system timer view, so it updates without waking the app.
struct RainfallLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RainfallActivityAttributes.self) { context in
            LockScreenView(state: context.state, attributes: context.attributes)
                .activityBackgroundTint(background(context.state).color)
                .activitySystemActionForegroundColor(Palette.cloud.color)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(state.blockLabel, systemImage: symbol(state))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(accent(state).color)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(state.loopText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Palette.cloud.color.opacity(0.7))
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        Countdown(state: state)
                            .font(.system(size: 40, weight: .ultraLight, design: .rounded))
                            .foregroundStyle(Palette.cloud.color)
                        BlockProgress(state: state)
                        SessionProgress(state: state)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Palette.cloud.color.opacity(0.7))
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: symbol(state))
                    .foregroundStyle(accent(state).color)
            } compactTrailing: {
                Countdown(state: state)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.cloud.color)
                    .frame(maxWidth: 46)
            } minimal: {
                Image(systemName: symbol(state))
                    .foregroundStyle(accent(state).color)
            }
            .keylineTint(accent(state).color)
        }
    }
}

private func symbol(_ state: RainfallActivityAttributes.ContentState) -> String {
    if state.pausedRemaining != nil { return "pause.fill" }
    return state.isFocus ? "sun.max.fill" : "cloud.rain.fill"
}

private func accent(_ state: RainfallActivityAttributes.ContentState) -> RGB {
    state.isFocus ? Palette.sunGold : Palette.mist
}

private func background(_ state: RainfallActivityAttributes.ContentState) -> RGB {
    state.isFocus ? Palette.dusk : Palette.deepNight
}

private struct LockScreenView: View {
    var state: RainfallActivityAttributes.ContentState
    var attributes: RainfallActivityAttributes

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(state.pausedRemaining == nil ? state.blockLabel : "\(state.blockLabel) · Paused",
                      systemImage: symbol(state))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(accent(state).color)
                Spacer()
                SessionProgress(state: state)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Palette.cloud.color.opacity(0.7))
            }
            Countdown(state: state)
                .font(.system(size: 44, weight: .ultraLight, design: .rounded))
                .foregroundStyle(Palette.cloud.color)
            BlockProgress(state: state)
            Text("\(attributes.intervalLabel) · \(attributes.genreName)")
                .font(.caption)
                .foregroundStyle(Palette.cloud.color.opacity(0.7))
        }
        .padding(18)
    }
}

/// RF-406: loop and time left in the whole session, e.g. "Loop 2 of 4 · 1:40:12 left".
/// Counts down on its own via the system timer view; frozen while paused.
private struct SessionProgress: View {
    var state: RainfallActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 4) {
            Text(state.loopText)
            if let paused = state.pausedSessionRemaining {
                Text("· \(Duration.seconds(paused).formatted(.time(pattern: .hourMinuteSecond))) left")
            } else if let end = state.sessionEnd, end > state.blockStart {
                Text("·")
                Text(timerInterval: state.blockStart...end, countsDown: true)
                    .frame(maxWidth: 64)
                Text("left")
            }
        }
        .lineLimit(1)
    }
}

private struct Countdown: View {
    var state: RainfallActivityAttributes.ContentState

    var body: some View {
        if let paused = state.pausedRemaining {
            Text(Duration.seconds(paused).formatted(.time(pattern: paused >= 3600 ? .hourMinuteSecond : .minuteSecond)))
                .monospacedDigit()
        } else {
            Text(timerInterval: state.blockStart...state.blockEnd, countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}

/// A slim rain-gauge style bar that fills through the block.
private struct BlockProgress: View {
    var state: RainfallActivityAttributes.ContentState

    var body: some View {
        if state.pausedRemaining == nil {
            ProgressView(timerInterval: state.blockStart...state.blockEnd, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.linear)
            .tint(accent(state).color)
        } else {
            let total = state.blockEnd.timeIntervalSince(state.blockStart)
            ProgressView(value: max(0, total - (state.pausedRemaining ?? 0)), total: max(1, total))
                .progressViewStyle(.linear)
                .tint(accent(state).color)
        }
    }
}
