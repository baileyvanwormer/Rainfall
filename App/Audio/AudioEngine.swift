import AVFoundation

@MainActor
protocol AudioEngineDelegate: AnyObject {
    func audioEngine(_ engine: AudioEngine, didStartTrack track: Track)
    func audioEngineInterruptionBegan(_ engine: AudioEngine)
    func audioEngineInterruptionEnded(_ engine: AudioEngine, shouldResume: Bool)
    func audioEngineOutputLost(_ engine: AudioEngine)
}

/// Music through Focus, rain through Break, and the crossfade between them (Epic 2).
///
/// Music and rain are separate player nodes on their own mixers, so they overlap during a
/// crossfade and keep independent volume sliders (RF-202, RF-203, RF-205). The bell has its
/// own node so it rings through the engine while locked (RF-207).
@MainActor
final class AudioEngine {
    /// RF-203: the one constant to tune the music/rain crossfade.
    nonisolated static let crossfadeDuration: TimeInterval = 6
    /// RF-408: start, pause, resume, and end never fade faster than this.
    nonisolated static let fadeDuration: TimeInterval = 1.2
    /// RF-207: the bell rings this long before the crossfade begins.
    nonisolated static let bellLeadIn: TimeInterval = 1.1

    enum Bed { case music, rain }

    weak var delegate: AudioEngineDelegate?
    private(set) var currentTrack: Track?
    private(set) var activeBed: Bed?
    private(set) var isPlaying = false

    var musicVolume: Float = 0.8 { didSet { musicBus.outputVolume = musicVolume } }
    var rainVolume: Float = 0.7 { didSet { rainBus.outputVolume = rainVolume } }

    private let engine = AVAudioEngine()
    private let music = AVAudioPlayerNode()
    private let rain = AVAudioPlayerNode()
    private let bell = AVAudioPlayerNode()
    private let musicBus = AVAudioMixerNode()
    private let rainBus = AVAudioMixerNode()
    private let fader = Fader()
    private let catalog: TrackCatalog
    private let format: AVAudioFormat
    private let rainBuffer: AVAudioPCMBuffer?
    private let bellBuffer: AVAudioPCMBuffer?

    private var genre: Genre = .lofi
    private var queue: ShuffleQueue?
    /// Tracks scheduled on the music node; the first is playing.
    private var scheduled: [Track] = []
    /// Bumped to invalidate completion handlers from stopped music.
    private var musicGeneration = 0
    /// Bumped to cancel in-flight transitions when something newer happens.
    private var transitionGeneration = 0
    /// Set when the system tore the engine down (interruption, media reset).
    private var needsRebuild = false
    private var observers: [NSObjectProtocol] = []

    init(catalog: TrackCatalog) {
        self.catalog = catalog
        rainBuffer = Self.loadBuffer(catalog.rainLoopURL)
        bellBuffer = Self.loadBuffer(catalog.bellURL)
        format = rainBuffer?.format ?? AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

        for node in [music, rain, bell, musicBus, rainBus] as [AVAudioNode] { engine.attach(node) }
        engine.connect(music, to: musicBus, format: format)
        engine.connect(musicBus, to: engine.mainMixerNode, format: format)
        engine.connect(rain, to: rainBus, format: format)
        engine.connect(rainBus, to: engine.mainMixerNode, format: format)
        engine.connect(bell, to: engine.mainMixerNode, format: bellBuffer?.format ?? format)
        bell.volume = 0.85
        musicBus.outputVolume = musicVolume
        rainBus.outputVolume = rainVolume
        engine.prepare()
        observeSystem()
    }

    // MARK: Playback

    /// Starts a bed from silence, e.g. at session start or when restoring a session (RF-105).
    func start(_ bed: Bed, genre: Genre, fadeIn: TimeInterval = AudioEngine.fadeDuration) {
        transitionGeneration += 1
        self.genre = genre
        guard activate() else { return }
        fader.cancelAll()
        switch bed {
        case .music:
            rain.stop()
            startMusic()
            fader.ramp(music, to: 1, duration: fadeIn)
        case .rain:
            stopMusic()
            startRain()
            fader.ramp(rain, to: 1, duration: fadeIn)
        }
        activeBed = bed
        isPlaying = true
    }

    /// Focus ends: bell, then music fades into rain (RF-203, RF-207).
    func crossfadeToRain(bell ringBell: Bool) {
        activeBed = .rain
        guard isPlaying else { return }
        transitionGeneration += 1
        let generation = transitionGeneration
        if ringBell { playBell() }
        let delay = ringBell ? Self.bellLeadIn : 0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, generation == self.transitionGeneration, self.isPlaying else { return }
                self.startRain()
                self.fader.ramp(self.rain, to: 1, duration: Self.crossfadeDuration)
                self.fader.ramp(self.music, to: 0, duration: Self.crossfadeDuration) { [weak self] in
                    guard let self, generation == self.transitionGeneration else { return }
                    self.stopMusic()
                }
            }
        }
    }

    /// Break ends: rain fades back into music (RF-203).
    func crossfadeToMusic(genre: Genre) {
        self.genre = genre
        activeBed = .music
        guard isPlaying else { return }
        transitionGeneration += 1
        let generation = transitionGeneration
        startMusic()
        fader.ramp(music, to: 1, duration: Self.crossfadeDuration)
        fader.ramp(rain, to: 0, duration: Self.crossfadeDuration) { [weak self] in
            guard let self, generation == self.transitionGeneration else { return }
            self.rain.stop()
        }
    }

    /// RF-104: fades out, then pauses the engine so positions are kept.
    func pause() {
        guard isPlaying else { return }
        isPlaying = false
        transitionGeneration += 1
        let generation = transitionGeneration
        bell.stop()
        fader.ramp(music, to: 0, duration: Self.fadeDuration)
        fader.ramp(rain, to: 0, duration: Self.fadeDuration) { [weak self] in
            guard let self, generation == self.transitionGeneration, !self.isPlaying else { return }
            self.engine.pause()
        }
    }

    /// RF-104: fades the active bed back in.
    func resume(genre: Genre) {
        guard !isPlaying, let bed = activeBed else { return }
        if needsRebuild {
            start(bed, genre: genre)
            return
        }
        self.genre = genre
        transitionGeneration += 1
        let generation = transitionGeneration
        guard activate() else { return }
        isPlaying = true
        switch bed {
        case .music:
            if scheduled.isEmpty { startMusic() } else { music.play() }
            fader.ramp(music, to: 1, duration: Self.fadeDuration)
            fader.ramp(rain, to: 0, duration: Self.fadeDuration) { [weak self] in
                guard let self, generation == self.transitionGeneration else { return }
                self.rain.stop()
            }
        case .rain:
            if rain.isPlaying { rain.play() } else { startRain() }
            fader.ramp(rain, to: 1, duration: Self.fadeDuration)
            fader.ramp(music, to: 0, duration: Self.fadeDuration) { [weak self] in
                guard let self, generation == self.transitionGeneration else { return }
                self.stopMusic()
            }
        }
    }

    /// Session over: everything fades out and the audio session is released.
    func stop() {
        transitionGeneration += 1
        let generation = transitionGeneration
        isPlaying = false
        activeBed = nil
        fader.ramp(music, to: 0, duration: Self.fadeDuration)
        fader.ramp(rain, to: 0, duration: Self.fadeDuration) { [weak self] in
            guard let self, generation == self.transitionGeneration else { return }
            self.stopMusic()
            self.rain.stop()
            self.bell.stop()
            self.engine.stop()
            self.currentTrack = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func playBell() {
        guard let bellBuffer, activate() else { return }
        bell.stop()
        bell.scheduleBuffer(bellBuffer, at: nil)
        bell.play()
    }

    /// Picks up newly downloaded tracks for the current genre.
    func catalogDidChange() {
        queue?.update(tracks: catalog.playableTracks(for: genre))
    }

    // MARK: Nodes

    private func startMusic() {
        stopMusic()
        let tracks = catalog.playableTracks(for: genre)
        if queue?.genre == genre {
            queue?.update(tracks: tracks)
        } else {
            queue = ShuffleQueue(genre: genre, tracks: tracks)
        }
        music.volume = 0
        scheduleNextTrack()
        scheduleNextTrack()
        music.play()
    }

    private func stopMusic() {
        musicGeneration += 1
        music.stop()
        scheduled.removeAll()
    }

    /// Keeps two tracks queued so playback is gapless (RF-201).
    private func scheduleNextTrack() {
        let attempts = max(1, queue?.tracks.count ?? 0)
        for _ in 0..<attempts {
            guard let track = queue?.next() else { return }
            guard let url = catalog.localURL(for: track),
                  let file = try? AVAudioFile(forReading: url),
                  file.processingFormat.sampleRate == format.sampleRate,
                  file.processingFormat.channelCount == format.channelCount else { continue }
            let generation = musicGeneration
            scheduled.append(track)
            if scheduled.count == 1 { setCurrent(track) }
            music.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.trackFinished(generation: generation) }
                }
            }
            return
        }
    }

    private func trackFinished(generation: Int) {
        guard generation == musicGeneration, !scheduled.isEmpty else { return }
        scheduled.removeFirst()
        if let next = scheduled.first { setCurrent(next) }
        scheduleNextTrack()
    }

    private func setCurrent(_ track: Track) {
        currentTrack = track
        delegate?.audioEngine(self, didStartTrack: track)
    }

    /// RF-202: one buffer looped sample-accurately, so there's no audible loop point.
    private func startRain() {
        rain.stop()
        guard let rainBuffer else { return }
        rain.volume = 0
        rain.scheduleBuffer(rainBuffer, at: nil, options: .loops)
        rain.play()
    }

    // MARK: System

    /// RF-204: .playback so audio continues when locked and other apps' audio pauses.
    private func activate() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            if !engine.isRunning { try engine.start() }
            needsRebuild = false
            return true
        } catch {
            return false
        }
    }

    private func observeSystem() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.handleInterruption(note) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.handleRouteChange(note) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleEngineReset() }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleEngineReset() }
        })
    }

    /// RF-204: calls and Siri pause the session; it resumes afterwards if it was playing.
    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            needsRebuild = true
            delegate?.audioEngineInterruptionBegan(self)
        case .ended:
            let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
            delegate?.audioEngineInterruptionEnded(self, shouldResume: options.contains(.shouldResume))
        @unknown default:
            break
        }
    }

    /// RF-204: unplugging headphones pauses playback.
    private func handleRouteChange(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
        delegate?.audioEngineOutputLost(self)
    }

    private func handleEngineReset() {
        needsRebuild = true
        if isPlaying, let activeBed {
            isPlaying = false
            start(activeBed, genre: genre)
        }
    }

    private static func loadBuffer(_ url: URL?) -> AVAudioPCMBuffer? {
        guard let url, let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { return nil }
        try? file.read(into: buffer)
        return buffer
    }
}
