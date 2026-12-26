import Foundation

/// 開始と終了のある時間（睡眠の1区間など）
public struct TimeSpan: Equatable, Sendable {
    public var start: Date
    public var end: Date
    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }
    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// Apple Watch の睡眠記録（細切れの「睡眠中」区間）から起床・就寝時刻を求める。
public enum SleepAnalyzer {
    /// 間隔が maxGap 以下の区間をつないで、ひと続きの睡眠にまとめる。
    public static func sessions(_ intervals: [TimeSpan], maxGap: TimeInterval = 60 * 60) -> [TimeSpan] {
        let sorted = intervals.sorted { $0.start < $1.start }
        var result: [TimeSpan] = []
        for iv in sorted {
            if var last = result.last, iv.start.timeIntervalSince(last.end) <= maxGap {
                last.end = max(last.end, iv.end)
                result[result.count - 1] = last
            } else {
                result.append(iv)
            }
        }
        return result
    }

    /// その日の就寝と起床。長さや時刻で選ばず、すべての睡眠を、起きた日・寝た日にそれぞれ入れる。
    public static func records(
        sessions: [TimeSpan],
        day: DiaryDay,
        boundaryHour: Int = 4,
        calendar: Calendar = DoseiFormatter.diaryCalendar
    ) -> [ImportedRecord] {
        let start = day.start(boundaryHour: boundaryHour, calendar: calendar)
        let range = start..<day.end(boundaryHour: boundaryHour, calendar: calendar)
        let wakes = sessions.map(\.end).filter(range.contains).enumerated().map {
            ImportedRecord(
                sourceID: SourceID.wake(day, number: $0.offset + 1), kind: .wake, start: $0.element, text: "起床")
        }
        let beds = sessions.map(\.start).filter(range.contains).enumerated().map {
            ImportedRecord(
                sourceID: SourceID.bed(day, number: $0.offset + 1), kind: .sleep, start: $0.element, text: "就寝")
        }
        return wakes + beds
    }
}
