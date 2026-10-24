import Observation
import SwiftUI
import UIKit

/// Owns the session loop and wires the timer engine to audio, the lock screen, notifications,
/// the Live Activity, and the profile.
@MainActor
@Observable
final class AppModel {
    enum Screen: Equatable {
        case onboarding, home, session, complete
    }

    let profile: ProfileStore
    let settings: SettingsStore

    private(set) var screen: Screen
    private(set) var session: ActiveSession?
    private(set) var currentTrack: Track?

    @ObservationIgnored let clock = SessionClock()
    @ObservationIgnored private let store = SessionStore()
    @ObservationIgnored private let catalog = TrackCatalog()
    @ObservationIgnored private let audio: AudioEngine
    @ObservationIgnored private let downloader: TrackDownloader
    @ObservationIgnored private let nowPlaying = NowPlayingController()
    @ObservationIgnored private let notifications = NotificationScheduler()
    @ObservationIgnored private let liveActivity = LiveActivityController()
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var lastProgressSummary = ""
    /// DEBUG demo runs skip notifications and the Live Activity, whose permission prompts simctl cannot answer.
    @ObservationIgnored private var quietDemo = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    var now: Date { clock.now }

    init(profile: ProfileStore = ProfileStore(), settings: SettingsStore = SettingsStore()) {
        self.profile = profile
        self.settings = settings
        audio = AudioEngine(catalog: catalog)
        downloader = TrackDownloader(catalog: catalog)
        screen = profile.hasOnboarded ? .home : .onboarding
        #if DEBUG
        let speed = UserDefaults.standard.double(forKey: "RFSecondsPerMinute")
        if speed > 0 { SessionPlan.secondsPerMinute = speed }
        #endif
        audio.musicVolume = Float(settings.musicVolume)
        audio.rainVolume = Float(settings.rainVolume)
        audio.delegate = self
        wireRemoteCommands()
        observeLifecycle()
        restore()
        #if DEBUG
        applyDemoLaunchArgument()
        #endif
    }

    #if DEBUG
    /// `-RFDemo home` skips onboarding; `-RFDemo session` also starts a session.
    /// `-RFDemo home-anon` skips it without a name.
    /// Pair with `-RFSecondsPerMinute 1` to watch a whole loop in a minute.
    private func applyDemoLaunchArgument() {
        guard let demo = UserDefaults.standard.string(forKey: "RFDemo"), session == nil else { return }
        if !profile.hasOnboarded { profile.finishOnboarding(name: demo == "home-anon" ? nil : "Bailey") }
        screen = .home
        // Skips the permission prompt, which simctl can't answer.
        if demo == "session" {
            quietDemo = true
            beginSession()
        }
    }
    #endif

    // MARK: Onboarding (RF-1201)

    func finishOnboarding(name: String?) {
        profile.finishOnboarding(name: name)
        transition(to: .home)
    }

    // MARK: Home

    var plan: SessionPlan { settings.plan }

    /// e.g. "4 loops · ends 3:40 PM" (RF-303)
    func setupSummary(at date: Date) -> String {
        guard let loops = plan.totalLoops, let total = plan.totalDuration else {
            return "Free-range · runs until you end it"
        }
        let end = date.addingTimeInterval(total).formatted(date: .omitted, time: .shortened)
        return "\(loops) \(loops == 1 ? "loop" : "loops") · ends \(end)"
    }

    /// RF-206: downloads happen on Home only, and stop the moment a session starts.
    func refreshCatalog() async {
        await downloader.refresh(preferred: settings.genre) { [weak self] in
            self?.session == nil
        }
        audio.catalogDidChange()
    }

    // MARK: Session control (RF-101, RF-104)

    /// RF-503 asks for notification permission at the first session start; RF-408 keeps prompts
    /// off the session screen, so the question is asked on Home and the session begins after it.
    func startSession() {
        Task {
            await notifications.requestAuthorizationIfNeeded()
            beginSession()
        }
    }

    private func beginSession() {
        guard session == nil || session?.isComplete == true else { return }
        let started = ActiveSession.start(plan: plan, genre: settings.genre, at: now)
        session = started
        persist()
        audio.start(.music, genre: started.genre)
        Haptics.gentle()
        transition(to: .session)
        startTicker()
        applyIdleTimer()
        if !quietDemo { liveActivity.start(started, now: now) }
        syncSystem()
        rescheduleNotifications()
    }

    func togglePause() {
        guard let session else { return }
        session.isPaused ? resume() : pause()
    }

    func pause() {
        guard var session, !session.isPaused, !session.isComplete else { return }
        session.pause(at: now)
        self.session = session
        persist()
        audio.pause()
        notifications.cancelAll()
        syncSystem()
    }

    func resume() {
        guard var session, session.isPaused else { return }
        session.resume(at: now)
        self.session = session
        persist()
        audio.resume(genre: session.genre)
        rescheduleNotifications()
        syncSystem()
    }

    func skip() {
        guard var session, !session.isComplete else { return }
        let wasPaused = session.isPaused
        let events = session.skip(at: now)
        self.session = session
        if wasPaused { audio.resume(genre: session.genre) }
        handle(events, live: true)
        persist()
        rescheduleNotifications()
    }

    func end() {
        guard var session, !session.isComplete else { return }
        let events = session.end(at: now)
        self.session = session
        handle(events, live: true)
        persist()
    }

    /// RF-407: Done goes back to Home.
    func finish() {
        session = nil
        persist()
        transition(to: .home)
    }

    /// RF-407: Start another session with the same setup.
    func startAnother() {
        session = nil
        startSession()
    }

    func setMusicVolume(_ value: Double) {
        settings.musicVolume = value
        audio.musicVolume = Float(value)
    }

    func setRainVolume(_ value: Double) {
        settings.rainVolume = value
        audio.rainVolume = Float(value)
    }

    // MARK: Engine loop

    private func startTicker() {
        guard ticker == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    /// RF-103: block changes fire on time, also while backgrounded with audio playing.
    private func tick() {
        guard var session, !session.isComplete else { return }
        let events = session.advance(to: now)
        guard !events.isEmpty else {
            refreshLockScreenProgress(session)
            return
        }
        self.session = session
        handle(events, live: true)
        persist()
    }

    /// RF-406: keeps "… min left" on the lock screen current between block changes.
    private func refreshLockScreenProgress(_ session: ActiveSession) {
        let summary = session.progressSummary(at: now)
        guard summary != lastProgressSummary else { return }
        lastProgressSummary = summary
        nowPlaying.update(session: session, track: currentTrack, now: now)
    }

    /// - Parameter live: false when catching up after a gap (restore), so no crossfades or haptics fire for the past.
    private func handle(_ events: [SessionEvent], live: Bool) {
        guard let session else { return }
        var changedTo: BlockKind?
        for event in events {
            switch event {
            case .focusCompleted(let seconds, let countsRainfall):
                profile.addFocus(seconds: seconds)
                if countsRainfall { profile.addRainfall() }
            case .focusPartial(let seconds):
                profile.addFocus(seconds: seconds)
            case .blockChanged(let kind, _):
                changedTo = kind
            case .completed:
                completeSession()
                return
            }
        }
        guard let changedTo else { return }
        let recent = now.timeIntervalSince(session.blockStartedAt) < AudioEngine.crossfadeDuration
        if live && recent {
            switch changedTo {
            case .rest: audio.crossfadeToRain(bell: settings.bellEnabled)
            case .focus: audio.crossfadeToMusic(genre: session.genre)
            }
            Haptics.gentle()
        } else if !session.isPaused {
            audio.start(changedTo == .focus ? .music : .rain, genre: session.genre)
        }
        syncSystem()
    }

    private func completeSession() {
        stopTicker()
        audio.stop()
        notifications.cancelAll()
        liveActivity.end()
        nowPlaying.clear()
        currentTrack = nil
        Haptics.gentle()
        UIApplication.shared.isIdleTimerDisabled = false
        transition(to: .complete)
    }

    /// RF-105: rebuilds a session that was running when iOS terminated the app.
    private func restore() {
        guard var restored = store.load() else { return }
        if restored.isComplete {
            session = restored
            screen = .complete
            return
        }
        let events = restored.advance(to: now)
        session = restored
        if restored.isComplete {
            handle(events, live: false)
            liveActivity.end()
            persist()
            screen = .complete
            return
        }
        handle(events.filter { if case .blockChanged = $0 { false } else { true } }, live: false)
        persist()
        screen = .session
        if !restored.isPaused {
            audio.start(restored.kind == .focus ? .music : .rain, genre: restored.genre, fadeIn: 2)
        }
        startTicker()
        applyIdleTimer()
        rescheduleNotifications()
        syncSystem()
    }

    // MARK: System sync

    private func persist() {
        store.save(session)
    }

    private func syncSystem() {
        guard let session, !session.isComplete else { return }
        nowPlaying.update(session: session, track: currentTrack, now: now)
        if !quietDemo { liveActivity.update(session, now: now) }
    }

    private func rescheduleNotifications() {
        guard let session, !quietDemo else { return }
        // RF-207: the in-app bell already marks block ends, so alerts stay silent while it's on.
        notifications.schedule(for: session, now: now,
                               withSound: settings.notificationSound && !settings.bellEnabled,
                               timeSensitive: settings.timeSensitive)
    }

    func settingsDidChange() {
        applyIdleTimer()
        if session?.isComplete == false { rescheduleNotifications() }
    }

    /// RF-404: optional keep-awake during a session.
    private func applyIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = settings.keepAwake && screen == .session
    }

    private func transition(to next: Screen) {
        withAnimation(Motion.screen) { screen = next }
    }

    private func wireRemoteCommands() {
        nowPlaying.onPlay = { [weak self] in self?.resume() }
        nowPlaying.onPause = { [weak self] in self?.pause() }
        nowPlaying.onToggle = { [weak self] in self?.togglePause() }
        nowPlaying.onSkip = { [weak self] in self?.skip() }
    }

    private func observeLifecycle() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didForeground() }
        })
        observers.append(center.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.clockDidChange() }
        })
    }

    /// RF-102: recompute everything from timestamps on foreground.
    private func didForeground() {
        if abs(clock.drift) > 1 { clockDidChange() }
        tick()
        syncSystem()
    }

    /// RF-102: the device clock moved; keep the session on monotonic time and re-sync dates.
    private func clockDidChange() {
        let jump = clock.rebase()
        guard var session, abs(jump) > 0.5 else { return }
        session.shift(by: jump)
        self.session = session
        persist()
        rescheduleNotifications()
        syncSystem()
    }
}

extension AppModel: AudioEngineDelegate {
    func audioEngine(_ engine: AudioEngine, didStartTrack track: Track) {
        withAnimation(Motion.standard) { currentTrack = track }
        if let session { nowPlaying.update(session: session, track: track, now: now) }
    }

    func audioEngineInterruptionBegan(_ engine: AudioEngine) {
        guard let session, !session.isPaused, !session.isComplete else { return }
        resumeAfterInterruption = true
        pause()
    }

    func audioEngineInterruptionEnded(_ engine: AudioEngine, shouldResume: Bool) {
        defer { resumeAfterInterruption = false }
        if shouldResume && resumeAfterInterruption { resume() }
    }

    func audioEngineOutputLost(_ engine: AudioEngine) {
        resumeAfterInterruption = false
        pause()
    }
}
