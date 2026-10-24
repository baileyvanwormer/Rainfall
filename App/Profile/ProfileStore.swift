import Foundation
import Observation

/// The on-device profile: a chosen name and lifetime totals (Epic 12).
/// Backed by UserDefaults in the App Group so storage can change later without touching the UI (RF-1203).
@Observable
final class ProfileStore {
    static let nameLimit = 24
    /// Earlier builds stored this when onboarding was skipped; it now means no name (RF-1204).
    private static let legacySkippedName = "Raindrop"

    private enum Key {
        static let name = "profile.name"
        static let hasOnboarded = "profile.hasOnboarded"
        static let focusSeconds = "profile.lifetimeFocusSeconds"
        static let rainfalls = "profile.lifetimeRainfalls"
    }

    @ObservationIgnored private let defaults: UserDefaults

    /// Nil when the user skipped onboarding or cleared their name (RF-1204).
    private(set) var name: String?
    private(set) var hasOnboarded: Bool
    private(set) var lifetimeFocusSeconds: TimeInterval
    private(set) var lifetimeRainfalls: Int

    init(defaults: UserDefaults = .rainfall) {
        self.defaults = defaults
        let stored = defaults.string(forKey: Key.name)
        if stored == Self.legacySkippedName {
            defaults.removeObject(forKey: Key.name)
            name = nil
        } else {
            name = stored.flatMap(Self.sanitized)
        }
        hasOnboarded = defaults.bool(forKey: Key.hasOnboarded)
        lifetimeFocusSeconds = defaults.double(forKey: Key.focusSeconds)
        lifetimeRainfalls = defaults.integer(forKey: Key.rainfalls)
    }

    /// RF-1201 / RF-1204: 1 to 24 characters. Empty or whitespace-only means no name.
    static func sanitized(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(nameLimit))
    }

    func setName(_ raw: String?) {
        name = raw.flatMap(Self.sanitized)
        if let name {
            defaults.set(name, forKey: Key.name)
        } else {
            defaults.removeObject(forKey: Key.name)
        }
    }

    /// RF-1201: onboarding never shows again once finished or skipped. Skip stores no name.
    func finishOnboarding(name raw: String?) {
        setName(raw)
        hasOnboarded = true
        defaults.set(true, forKey: Key.hasOnboarded)
    }

    /// RF-1202: written as each Focus block completes, so nothing earned is lost to a crash.
    func addFocus(seconds: TimeInterval) {
        guard seconds > 0 else { return }
        lifetimeFocusSeconds += seconds
        defaults.set(lifetimeFocusSeconds, forKey: Key.focusSeconds)
    }

    func addRainfall() {
        lifetimeRainfalls += 1
        defaults.set(lifetimeRainfalls, forKey: Key.rainfalls)
    }

    /// e.g. "128 hr studied · 64 rainfalls"
    var summary: String {
        let hours = Int(lifetimeFocusSeconds / 3600)
        let studied = hours >= 1 ? "\(hours) hr studied" : "\(Int(lifetimeFocusSeconds / 60)) min studied"
        let rain = lifetimeRainfalls == 1 ? "1 rainfall" : "\(lifetimeRainfalls) rainfalls"
        return "\(studied) · \(rain)"
    }
}
