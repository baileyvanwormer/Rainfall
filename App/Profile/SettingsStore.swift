import Foundation
import Observation

/// Setup and preferences, remembered across launches (RF-205, RF-304, RF-207, RF-404, RF-503, RF-504).
@Observable
final class SettingsStore {
    private enum Key {
        static let preset = "setup.preset"
        static let length = "setup.length"
        static let genre = "setup.genre"
        static let musicVolume = "mix.music"
        static let rainVolume = "mix.rain"
        static let bell = "sound.bell"
        static let notificationSound = "sound.notification"
        static let timeSensitive = "notify.timeSensitive"
        static let keepAwake = "session.keepAwake"
        static let longBreak = "session.longBreak"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var preset: IntervalPreset { didSet { defaults.set(preset.id, forKey: Key.preset) } }
    var length: SessionLength { didSet { defaults.set(length.id, forKey: Key.length) } }
    var genre: Genre { didSet { defaults.set(genre.rawValue, forKey: Key.genre) } }
    var musicVolume: Double { didSet { defaults.set(musicVolume, forKey: Key.musicVolume) } }
    var rainVolume: Double { didSet { defaults.set(rainVolume, forKey: Key.rainVolume) } }
    var bellEnabled: Bool { didSet { defaults.set(bellEnabled, forKey: Key.bell) } }
    var notificationSound: Bool { didSet { defaults.set(notificationSound, forKey: Key.notificationSound) } }
    var timeSensitive: Bool { didSet { defaults.set(timeSensitive, forKey: Key.timeSensitive) } }
    var keepAwake: Bool { didSet { defaults.set(keepAwake, forKey: Key.keepAwake) } }
    var longBreakEnabled: Bool { didSet { defaults.set(longBreakEnabled, forKey: Key.longBreak) } }

    init(defaults: UserDefaults = .rainfall) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.musicVolume: 0.8,
            Key.rainVolume: 0.7,
            Key.bell: true,
            Key.notificationSound: true,
            Key.timeSensitive: false,
            Key.keepAwake: true,
            Key.longBreak: false,
        ])
        preset = defaults.string(forKey: Key.preset).flatMap(IntervalPreset.preset(id:)) ?? .default
        length = defaults.string(forKey: Key.length).flatMap(SessionLength.init(id:)) ?? .default
        genre = defaults.string(forKey: Key.genre).flatMap(Genre.init(rawValue:)) ?? .lofi
        musicVolume = defaults.double(forKey: Key.musicVolume)
        rainVolume = defaults.double(forKey: Key.rainVolume)
        bellEnabled = defaults.bool(forKey: Key.bell)
        notificationSound = defaults.bool(forKey: Key.notificationSound)
        timeSensitive = defaults.bool(forKey: Key.timeSensitive)
        keepAwake = defaults.bool(forKey: Key.keepAwake)
        longBreakEnabled = defaults.bool(forKey: Key.longBreak)
    }

    var plan: SessionPlan {
        SessionPlan(preset: preset, length: length, longBreakEnabled: longBreakEnabled)
    }
}
