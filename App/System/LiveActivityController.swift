import ActivityKit
import Foundation

/// The lock screen and Dynamic Island countdown (RF-502).
///
/// The countdown uses the system timer view, so the activity only needs updating at block
/// changes and on pause or resume.
@MainActor
final class LiveActivityController {
    private var activity: Activity<RainfallActivityAttributes>?

    init() {
        activity = Activity<RainfallActivityAttributes>.activities.first
    }

    func start(_ session: ActiveSession, now: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        endAll()
        let attributes = RainfallActivityAttributes(genreName: session.genre.displayName,
                                                    intervalLabel: session.plan.preset.label)
        activity = try? Activity.request(attributes: attributes, content: content(for: session, now: now), pushType: nil)
    }

    func update(_ session: ActiveSession, now: Date) {
        guard let activity else {
            start(session, now: now)
            return
        }
        let content = content(for: session, now: now)
        Task { await activity.update(content) }
    }

    func end() {
        endAll()
    }

    private func endAll() {
        let running = Activity<RainfallActivityAttributes>.activities
        activity = nil
        for activity in running {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private func content(for session: ActiveSession, now: Date) -> ActivityContent<RainfallActivityAttributes.ContentState> {
        let state = RainfallActivityAttributes.ContentState(
            isFocus: session.kind == .focus,
            blockLabel: session.blockLabel,
            blockStart: session.blockStartedAt,
            blockEnd: session.blockEndsAt,
            pausedRemaining: session.isPaused ? session.remaining(at: now) : nil,
            loop: session.loop,
            totalLoops: session.plan.totalLoops,
            sessionEnd: session.isPaused ? nil : session.estimatedEnd(at: now),
            pausedSessionRemaining: session.isPaused ? session.sessionRemaining(at: now) : nil
        )
        let stale = session.isPaused ? nil : session.blockEndsAt.addingTimeInterval(AudioEngine.crossfadeDuration + 60)
        return ActivityContent(state: state, staleDate: stale)
    }
}
