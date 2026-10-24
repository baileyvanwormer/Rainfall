import Foundation

/// Everywhere Rainfall addresses the user by name (RF-1204).
enum Greeting {
    enum Period: Equatable, CaseIterable {
        case morning, afternoon, evening

        /// Morning 5:00–11:59, afternoon 12:00–16:59, evening 17:00–4:59, in local time.
        init(hour: Int) {
            switch hour {
            case 5..<12: self = .morning
            case 12..<17: self = .afternoon
            default: self = .evening
            }
        }

        init(date: Date, calendar: Calendar = .current) {
            self.init(hour: calendar.component(.hour, from: date))
        }

        var salutation: String {
            switch self {
            case .morning: "Good morning"
            case .afternoon: "Good afternoon"
            case .evening: "Good evening"
            }
        }
    }

    /// The one rule for adding a name: "Good afternoon, Bailey", or just "Good afternoon" when
    /// there's no name. Empty or whitespace-only counts as no name.
    static func text(_ phrase: String, name: String?, end: String = "") -> String {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? phrase + end : "\(phrase), \(name)"
    }

    /// Home: "Good afternoon, Bailey" / "Good afternoon".
    static func home(period: Period, name: String?) -> String {
        text(period.salutation, name: name)
    }

    static func home(at date: Date, name: String?, calendar: Calendar = .current) -> String {
        home(period: Period(date: date, calendar: calendar), name: name)
    }

    /// Session complete: "Nice work, Bailey" / "Nice work."
    static func complete(name: String?) -> String {
        text("Nice work", name: name, end: ".")
    }
}
