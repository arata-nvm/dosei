import XCTest

@testable import DoseiCore

final class DoseiFormatterTests: XCTestCase {
    let cal = DoseiFormatter.diaryCalendar

    func t(_ h: Int, _ m: Int, day: Int = 2) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: h, minute: m))!
    }

    /// 首相動静の文体の規則をひととおり確かめる（架空の1日）
    func testShushoDoseiRules() {
        let items: [TimelineItem] = [
            .init(start: t(8, 52), text: "自宅発"),
            .init(start: t(8, 53), text: "駅着"),  // 時が同じ → 同５３分
            .init(start: t(8, 59), end: t(9, 4), text: "電車"),  // 「から」は時を省かない、「まで」は時が変われば書く
            .init(start: t(9, 5), end: t(9, 6), text: "乗り換え"),  // 1分後に続く「から」は時を省く
            .init(start: t(9, 7), end: t(9, 8), text: "バス"),
            .init(start: t(9, 9), end: t(9, 15), text: "コンビニ"),
            .init(start: t(11, 30), end: t(11, 42), text: "打ち合わせ"),
            .init(start: t(11, 43), end: t(11, 48), text: "片付け"),
            .init(start: t(13, 47), text: "大学発"),  // 午前 → 午後で書き直す
            .init(start: t(13, 55), text: "図書館着"),
            .init(start: t(14, 37), text: "図書館発"),
            .init(start: t(14, 47), text: "研究室着"),
            .init(start: t(15, 49), end: t(15, 54), text: "電話"),
            .init(start: t(16, 25), text: "研究室発"),
            .init(start: t(16, 27), text: "カフェ着"),
            .init(start: t(16, 41), text: "同所発"),
            .init(start: t(16, 42), text: "研究室着"),
            .init(start: t(16, 52), end: t(17, 12), text: "ゼミ"),  // 時が同じでも「から」は時を書く
            .init(start: t(17, 17), end: t(17, 31), text: "雑談"),
            .init(start: t(18, 1), text: "研究室発"),
            .init(start: t(18, 2), text: "自宅着"),
        ]
        let expected =
            "\u{3000}"
            + "午前８時５２分、自宅発。同５３分、駅着。同８時５９分から同９時４分まで、電車。"
            + "同５分から同６分まで、乗り換え。同７分から同８分まで、バス。"
            + "同９分から同１５分まで、コンビニ。同１１時３０分から同４２分まで、打ち合わせ。"
            + "同４３分から同４８分まで、片付け。午後１時４７分、大学発。同５５分、図書館着。"
            + "同２時３７分、図書館発。同４７分、研究室着。同３時４９分から同５４分まで、電話。"
            + "同４時２５分、研究室発。同２７分、カフェ着。同４１分、同所発。同４２分、研究室着。"
            + "同４時５２分から同５時１２分まで、ゼミ。同５時１７分から同３１分まで、雑談。"
            + "同６時１分、研究室発。同２分、自宅着。"
        XCTAssertEqual(DoseiFormatter().format(items), expected)
    }

    func testExactHours() {
        let items: [TimelineItem] = [
            .init(start: t(9, 0), text: "大学着"),
            .init(start: t(10, 0), end: t(12, 0), text: "講義"),
            .init(start: t(12, 30), text: "昼食。"),
        ]
        XCTAssertEqual(
            DoseiFormatter().format(items),
            "\u{3000}午前９時、大学着。同１０時から午後０時まで、講義。同３０分、昼食。"
        )
    }

    func testAfterMidnightRestatesMeridiem() {
        let items: [TimelineItem] = [
            .init(start: t(23, 10), text: "帰宅"),
            .init(start: t(1, 30, day: 3), text: "就寝"),
        ]
        XCTAssertEqual(DoseiFormatter().format(items), "\u{3000}午後１１時１０分、帰宅。午前１時３０分、就寝。")
    }

    func testEmptyAndBlankItems() {
        XCTAssertEqual(DoseiFormatter().format([]), "")
        XCTAssertEqual(DoseiFormatter().format([.init(start: t(9, 0), text: "  ")]), "")
    }

    /// URL の直後の日本語までリンクにならないよう、URL の前後に半角スペースを入れる
    func testSpaceAroundURLs() {
        let items: [TimelineItem] = [
            .init(start: t(9, 0), text: "記事https://example.com/a?b=1を読む"),
            .init(start: t(9, 5), text: "動画 https://example.com/v を見る"),
            .init(start: t(9, 10), text: "https://example.com/x"),
        ]
        XCTAssertEqual(
            DoseiFormatter().format(items),
            "\u{3000}午前９時、記事 https://example.com/a?b=1 を読む。同５分、動画 https://example.com/v を見る。"
                + "同１０分、 https://example.com/x 。")
    }

    func testDiaryDayBoundary() {
        let d = DiaryDay(containing: t(2, 0, day: 3))
        XCTAssertEqual(d, DiaryDay(year: 2026, month: 11, day: 2))
        XCTAssertEqual(DiaryDay(containing: t(4, 0, day: 3)), DiaryDay(year: 2026, month: 11, day: 3))
        XCTAssertEqual(DiaryDay(year: 2026, month: 11, day: 3).title(), "11月3日（火）")
        XCTAssertEqual(
            DiaryDay(year: 2026, month: 11, day: 30).adding(days: 1), DiaryDay(year: 2026, month: 12, day: 1))
    }

    func testDateWithinDiaryDay() {
        let day = DiaryDay(year: 2026, month: 11, day: 30)
        XCTAssertEqual(day.date(hour: 9, minute: 15), t(9, 15, day: 30))
        XCTAssertEqual(day.date(hour: 4, minute: 0), t(4, 0, day: 30))
        // 区切り（午前4時）より前は、その日の深夜 = 暦の上では翌日（月をまたいでも）
        let cal = DoseiFormatter.diaryCalendar
        XCTAssertEqual(
            day.date(hour: 1, minute: 30),
            cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 1, minute: 30)))
        XCTAssertEqual(DiaryDay(containing: day.date(hour: 3, minute: 59)), day)
    }

    func testSleep() {
        let raw: [TimeSpan] = [
            .init(start: t(0, 40), end: t(3, 0)),
            .init(start: t(3, 20), end: t(7, 40)),  // 20分の中途覚醒はつなぐ
            .init(start: t(14, 0), end: t(14, 30)),  // 昼寝
            .init(start: t(23, 50), end: t(6, 0, day: 3)),
        ]
        let sessions = SleepAnalyzer.sessions(raw)
        XCTAssertEqual(sessions.count, 3)
        let day = DiaryDay(year: 2026, month: 11, day: 2)
        let records = SleepAnalyzer.records(sessions: sessions, day: day)
        // 0:40 に寝たのは前の日。昼寝も入る。翌朝6時の起床は次の日
        XCTAssertEqual(records.map(\.start), [t(7, 40), t(14, 30), t(14, 0), t(23, 50)])
        XCTAssertEqual(
            records.map(\.sourceID),
            ["hk-wake-2026-11-02", "hk-wake-2026-11-02-2", "hk-bed-2026-11-02", "hk-bed-2026-11-02-2"])
    }

    /// 同じ時刻でも、どのタイムゾーンで書くかで本文が変わる（海外では現地時間で書く）
    func testTimeZone() {
        func calendar(_ id: String) -> Calendar {
            var c = DoseiFormatter.diaryCalendar
            c.timeZone = TimeZone(identifier: id)!
            return c
        }
        let instant = ISO8601DateFormatter().date(from: "2026-11-02T10:00:00Z")!
        let items: [TimelineItem] = [.init(start: instant, text: "会議")]
        XCTAssertEqual(DoseiFormatter(calendar: calendar("Asia/Tokyo")).format(items), "\u{3000}午後７時、会議。")
        XCTAssertEqual(DoseiFormatter(calendar: calendar("Europe/London")).format(items), "\u{3000}午前１０時、会議。")
        // ロサンゼルスでは 11月2日の午前2時 = 区切り（午前4時）より前なので 11月1日の日記
        XCTAssertEqual(
            DiaryDay(containing: instant, calendar: calendar("America/Los_Angeles")),
            DiaryDay(year: 2026, month: 11, day: 1))
    }

    /// 夏時間の切り替わる日も、日の区切りは時計の上の午前4時
    func testDiaryDayAcrossDaylightSaving() {
        var cal = DoseiFormatter.diaryCalendar
        cal.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        func at(_ iso: String) -> DiaryDay {
            DiaryDay(containing: ISO8601DateFormatter().date(from: iso)!, calendar: cal)
        }
        // 2027年3月28日に夏時間が始まる。02:30Z = 現地の午前4時30分 → その日
        XCTAssertEqual(at("2027-03-28T02:30:00Z"), DiaryDay(year: 2027, month: 3, day: 28))
        XCTAssertEqual(at("2027-03-28T01:30:00Z"), DiaryDay(year: 2027, month: 3, day: 27))
        // 2026年10月25日に夏時間が終わる。02:30Z = 現地の午前3時30分 → 前の日
        XCTAssertEqual(at("2026-10-25T02:30:00Z"), DiaryDay(year: 2026, month: 10, day: 24))
        XCTAssertEqual(at("2026-10-25T03:30:00Z"), DiaryDay(year: 2026, month: 10, day: 25))
        // 区切りの時刻が、その日の範囲の始まりと一致する
        let day = DiaryDay(year: 2027, month: 3, day: 28)
        XCTAssertEqual(DiaryDay(containing: day.start(calendar: cal), calendar: cal), day)
        XCTAssertEqual(
            DiaryDay(containing: day.end(calendar: cal).addingTimeInterval(-1), calendar: cal), day)
    }

    func testCalendarDayAndDistance() {
        // 午前2時は日記では前の日だが、暦の上ではその日
        XCTAssertEqual(DiaryDay(calendarDayOf: t(2, 0, day: 3)), DiaryDay(year: 2026, month: 11, day: 3))
        let day = DiaryDay(year: 2026, month: 11, day: 30)
        XCTAssertEqual(day.days(to: DiaryDay(year: 2026, month: 12, day: 2)), 2)
        XCTAssertEqual(day.days(to: DiaryDay(year: 2026, month: 11, day: 3)), -27)
        XCTAssertEqual(day.days(to: day), 0)
    }
}
