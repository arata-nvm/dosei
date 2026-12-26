import Foundation

/// 日記の1行の種類。アプリの Entry に文字列で保存されるので、rawValue は変えない。
public enum RecordKind: String, CaseIterable, Sendable {
    case memo, wake, sleep, workout, checkin, music
}

/// Swarm やヘルスケアから取り込んだ1件。アプリはこれを Entry として保存する。
public struct ImportedRecord: Equatable, Sendable {
    /// 取り込み元での ID。同じ記録を何度取り込んでも1行にするために使う。
    public var sourceID: String
    public var kind: RecordKind
    public var start: Date
    public var end: Date?
    public var text: String

    public init(sourceID: String, kind: RecordKind, start: Date, end: Date? = nil, text: String) {
        self.sourceID = sourceID
        self.kind = kind
        self.start = start
        self.end = end
        self.text = text
    }
}

/// sourceID の付け方。保存済みのデータと対応しているので、形式は変えない。
public enum SourceID {
    public static func swarm(_ checkinID: String) -> String { "swarm-\(checkinID)" }
    /// number はその日の何回目の睡眠か。1回目は番号を付けない（以前からの形式）
    public static func wake(_ day: DiaryDay, number: Int = 1) -> String { "hk-wake-\(day.key)" + suffix(number) }
    public static func bed(_ day: DiaryDay, number: Int = 1) -> String { "hk-bed-\(day.key)" + suffix(number) }
    private static func suffix(_ number: Int) -> String { number == 1 ? "" : "-\(number)" }
    public static func workout(_ uuid: UUID) -> String { "hk-workout-\(uuid.uuidString)" }
    /// 同じ曲を一度外してまた追加したときも別の行にするため、追加した時刻も入れる
    public static func spotify(trackID: String, addedAt: Date) -> String {
        "spotify-\(trackID)-\(Int(addedAt.timeIntervalSince1970))"
    }

    /// 日記の下に並べるリンク（今は Spotify の曲だけ）。sourceID から作るので、保存する項目は増やさない
    public static func link(for sourceID: String?) -> String? {
        guard let sourceID, sourceID.hasPrefix("spotify-") else { return nil }
        let parts = sourceID.split(separator: "-")
        guard parts.count == 3 else { return nil }
        return "https://open.spotify.com/track/\(parts[1])"
    }
}
