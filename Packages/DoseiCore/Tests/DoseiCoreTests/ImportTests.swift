import XCTest

@testable import DoseiCore

final class ImportTests: XCTestCase {
    let day = DiaryDay(year: 2026, month: 11, day: 3)

    /// 保存済みデータとの対応が崩れないよう、sourceID の形式を固定しておく
    func testSourceIDFormat() {
        XCTAssertEqual(SourceID.wake(day), "hk-wake-2026-11-03")
        XCTAssertEqual(SourceID.bed(day), "hk-bed-2026-11-03")
        let uuid = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        XCTAssertEqual(SourceID.workout(uuid), "hk-workout-00000000-0000-0000-0000-000000000001")
        XCTAssertEqual(RecordKind.allCases.map(\.rawValue), ["memo", "wake", "sleep", "workout", "checkin", "music"])
    }

    func testSleepRecords() {
        let wake = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(
            ImportedRecord.sleep(wake: wake, bed: nil, day: day),
            [
                ImportedRecord(sourceID: "hk-wake-2026-11-03", kind: .wake, start: wake, text: "起床")
            ])
        XCTAssertEqual(ImportedRecord.sleep(wake: nil, bed: nil, day: day), [])
    }
}
