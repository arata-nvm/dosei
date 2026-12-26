import Foundation

/// 「その日の日記」が扱う時間帯。深夜の就寝を前日扱いにするため、
/// 区切りを午前0時ではなく boundaryHour（既定は午前4時）に置く。
public struct DiaryDay: Hashable, Sendable {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// date がどの日記の日に属するか。
    /// 時計の上の時で比べる（4時間を引くと、夏時間の切り替わる日に1時間ずれる）。
    public init(containing date: Date, boundaryHour: Int = 4, calendar: Calendar = DoseiFormatter.diaryCalendar) {
        let c = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        let day = DiaryDay(year: c.year!, month: c.month!, day: c.day!)
        self = c.hour! < boundaryHour ? day.adding(days: -1, calendar: calendar) : day
    }

    /// 区切りを過ぎてから寝ても、この時間までは前の日の「就寝」にする（既定で午前10時まで）
    public static let lateBedHours = 6

    /// 記録が入る日記の日。就寝だけは、区切りを少し過ぎても前の日に入る。
    public init(
        containing date: Date, kind: RecordKind, boundaryHour: Int = 4,
        calendar: Calendar = DoseiFormatter.diaryCalendar
    ) {
        let day = DiaryDay(containing: date, boundaryHour: boundaryHour, calendar: calendar)
        let hour = calendar.component(.hour, from: date)
        let isLateBed = kind == .sleep && hour >= boundaryHour && hour < boundaryHour + Self.lateBedHours
        self = isLateBed ? day.adding(days: -1, calendar: calendar) : day
    }

    /// date の暦の上の日付（区切りは関係なく、午前0時で変わる）
    public init(calendarDayOf date: Date, calendar: Calendar = DoseiFormatter.diaryCalendar) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    public func start(boundaryHour: Int = 4, calendar: Calendar = DoseiFormatter.diaryCalendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: boundaryHour))!
    }

    public func end(boundaryHour: Int = 4, calendar: Calendar = DoseiFormatter.diaryCalendar) -> Date {
        calendar.date(byAdding: .day, value: 1, to: start(boundaryHour: boundaryHour, calendar: calendar))!
    }

    public func adding(days: Int, calendar: Calendar = DoseiFormatter.diaryCalendar) -> DiaryDay {
        let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        let moved = calendar.date(byAdding: .day, value: days, to: noon)!
        let c = calendar.dateComponents([.year, .month, .day], from: moved)
        return DiaryDay(year: c.year!, month: c.month!, day: c.day!)
    }

    /// other まで何日あるか（other が先なら正、前なら負）
    public func days(to other: DiaryDay, calendar: Calendar = DoseiFormatter.diaryCalendar) -> Int {
        let from = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        let to = calendar.date(from: DateComponents(year: other.year, month: other.month, day: other.day, hour: 12))!
        return calendar.dateComponents([.day], from: from, to: to).day!
    }

    /// その日の日記の中での「時:分」の日時。区切りより前の時刻（深夜）は、暦の上では翌日になる。
    public func date(
        hour: Int, minute: Int, boundaryHour: Int = 4,
        calendar: Calendar = DoseiFormatter.diaryCalendar
    ) -> Date {
        let calendarDay = hour < boundaryHour ? adding(days: 1, calendar: calendar) : self
        return calendar.date(
            from: DateComponents(
                year: calendarDay.year, month: calendarDay.month, day: calendarDay.day, hour: hour, minute: minute))!
    }

    /// 「11月3日（火）」
    public func title(calendar: Calendar = DoseiFormatter.diaryCalendar) -> String {
        let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        let weekday = calendar.component(.weekday, from: noon)
        let names = ["日", "月", "火", "水", "木", "金", "土"]
        return "\(month)月\(day)日（\(names[weekday - 1])）"
    }

    /// Swarm や HealthKit の取り込みで使う識別子用（"2026-11-03"）
    public var key: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }
}
