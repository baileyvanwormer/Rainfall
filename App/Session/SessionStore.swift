import Foundation

extension UserDefaults {
    static let appGroupID = "group.com.baileyvanwormer.rainfall"

    /// Shared with widgets (RF-1203). Falls back to standard defaults if the group is unavailable.
    static let rainfall = UserDefaults(suiteName: appGroupID) ?? .standard
}

/// Persists the active session the moment it changes (RF-101, RF-105).
struct SessionStore {
    private let defaults: UserDefaults
    private let key = "activeSession.v1"

    init(defaults: UserDefaults = .rainfall) {
        self.defaults = defaults
    }

    func load() -> ActiveSession? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ActiveSession.self, from: data)
    }

    func save(_ session: ActiveSession?) {
        if let session, let data = try? JSONEncoder().encode(session) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
