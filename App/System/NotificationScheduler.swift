import UserNotifications

/// Block-end alerts for when the phone isn't in view (RF-503, RF-504).
@MainActor
final class NotificationScheduler: NSObject, UNUserNotificationCenterDelegate {
    /// iOS keeps at most 64 pending requests per app.
    static let maxPending = 60

    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    /// RF-503: asked at the first session start, never at first launch.
    func requestAuthorizationIfNeeded() async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// Schedules every upcoming block end. Called at start and again on pause, resume, or skip.
    ///
    /// - Parameter withSound: RF-207 keeps alerts silent while the in-app bell covers block
    ///   changes, so the chime never doubles up.
    func schedule(for session: ActiveSession, now: Date, withSound: Bool, timeSensitive: Bool) {
        cancelAll()
        guard !session.isComplete, !session.isPaused else { return }
        let plan = session.plan
        let lastIndex = plan.blockCount.map { $0 - 1 } ?? (session.blockIndex + Self.maxPending)
        var end = session.blockEndsAt
        var index = session.blockIndex
        var requests: [UNNotificationRequest] = []
        while index <= lastIndex, requests.count < Self.maxPending {
            let content = UNMutableNotificationContent()
            let isLast = index == lastIndex && plan.blockCount != nil
            switch (plan.kind(ofBlock: index), isLast) {
            case (_, true):
                content.title = "Session complete"
                content.body = "The rain has cleared. Nice work."
            case (.focus, false):
                let minutes = Int(plan.duration(ofBlock: index + 1) / SessionPlan.secondsPerMinute)
                content.title = "Focus complete"
                content.body = "Time for rain. Take \(minutes) minutes."
            case (.rest, false):
                let loop = plan.loop(ofBlock: index + 1)
                content.title = "Break's over"
                content.body = plan.totalLoops.map { "Back to focus · loop \(loop) of \($0)" } ?? "Back to focus · loop \(loop)"
            }
            content.sound = withSound ? UNNotificationSound(named: UNNotificationSoundName("bell.caf")) : nil
            content.interruptionLevel = timeSensitive ? .timeSensitive : .active
            content.threadIdentifier = session.id.uuidString
            let interval = end.timeIntervalSince(now)
            if interval > 0.5 {
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
                requests.append(UNNotificationRequest(identifier: "block-\(index)", content: content, trigger: trigger))
            }
            index += 1
            end.addTimeInterval(plan.duration(ofBlock: index))
        }
        for request in requests { center.add(request) }
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    /// While Rainfall is on screen the scene itself shows the change, so no banner.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        []
    }
}
