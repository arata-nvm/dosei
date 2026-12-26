import AppIntents

/// ショートカットのオートメーションから11時に呼ぶ。寝ていても（ロック中でも）投稿できるように
struct NikkyPostIntent: AppIntent {
    static var title: LocalizedStringResource = "Nikky に未投稿なら投稿"
    static var description = IntentDescription("11時台で、まだ投稿していなければ投稿する")

    @MainActor
    func perform() async throws -> some IntentResult {
        await NikkySync.autoPost()
        return .result()
    }
}
