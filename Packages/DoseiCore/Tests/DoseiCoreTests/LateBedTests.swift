import XCTest

@testable import DoseiCore

final class LateBedTests: XCTestCase {
    private let calendar = DoseiFormatter.diaryCalendar

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    /// 区切りを過ぎて寝ても、前の日の就寝にする
    func testLateBedBelongsToPreviousDay() {
        let previous = DiaryDay(year: 2026, month: 11, day: 3)
        let next = DiaryDay(year: 2026, month: 11, day: 4)
        XCTAssertEqual(DiaryDay(containing: date(4, 5), kind: .sleep), previous)
        XCTAssertEqual(DiaryDay(containing: date(4, 9), kind: .sleep), previous)
        XCTAssertEqual(DiaryDay(containing: date(4, 10), kind: .sleep), next)
        XCTAssertEqual(DiaryDay(containing: date(4, 5), kind: .wake), next)
    }

    func testFindsBedAfterBoundary() {
        let night = TimeSpan(start: date(4, 7), end: date(4, 14))
        let day = DiaryDay(year: 2026, month: 11, day: 3)
        XCTAssertEqual(SleepAnalyzer.wakeAndBed(sessions: [night], day: day).bed, date(4, 7))
    }
}
