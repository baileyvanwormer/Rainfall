import XCTest
@testable import Rainfall

/// RF-1204
final class GreetingTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }()

    private func date(_ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: hour, minute: minute))!
    }

    func testBoundaryTimes() {
        let cases: [(Int, Int, Greeting.Period)] = [
            (4, 59, .evening),
            (5, 0, .morning),
            (11, 59, .morning),
            (12, 0, .afternoon),
            (16, 59, .afternoon),
            (17, 0, .evening),
            (0, 0, .evening),
            (23, 59, .evening),
        ]
        for (hour, minute, expected) in cases {
            XCTAssertEqual(Greeting.Period(date: date(hour, minute), calendar: calendar), expected,
                           String(format: "%d:%02d", hour, minute))
        }
    }

    func testEveryPeriodWithAName() {
        XCTAssertEqual(Greeting.home(period: .morning, name: "Bailey"), "Good morning, Bailey")
        XCTAssertEqual(Greeting.home(period: .afternoon, name: "Bailey"), "Good afternoon, Bailey")
        XCTAssertEqual(Greeting.home(period: .evening, name: "Bailey"), "Good evening, Bailey")
    }

    func testEveryPeriodWithoutAName() {
        for period in Greeting.Period.allCases {
            for name in [nil, "", "   ", "\n\t"] as [String?] {
                let text = Greeting.home(period: period, name: name)
                XCTAssertEqual(text, period.salutation)
                XCTAssertFalse(text.contains(","), "no trailing comma")
            }
        }
    }

    func testHomeUsesLocalTime() {
        XCTAssertEqual(Greeting.home(at: date(8, 30), name: "Bailey", calendar: calendar), "Good morning, Bailey")
        XCTAssertEqual(Greeting.home(at: date(21, 0), name: nil, calendar: calendar), "Good evening")
    }

    func testCompleteScreen() {
        XCTAssertEqual(Greeting.complete(name: "Bailey"), "Nice work, Bailey")
        XCTAssertEqual(Greeting.complete(name: nil), "Nice work.")
        XCTAssertEqual(Greeting.complete(name: "  "), "Nice work.")
    }
}
