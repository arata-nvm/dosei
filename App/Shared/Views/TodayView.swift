import DoseiCore
import SwiftData
import SwiftUI

/// メイン画面。その日の記録の一覧と入力欄。左右のスワイプで日付を変える。
struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
    @Environment(\.openURL) private var openURL
    @AppStorage(AppSettings.Key.nikkyID) private var nikkyID = ""
    #endif
    /// 起動した日を基準に、何日前を見ているか（0 = 今日、-1 = 昨日）
    @State private var baseDay = AppSettings.today
    @State private var offset = 0
    @State private var draft = ""
    @State private var importing = false
    @State private var importErrors: [String] = []
    @State private var editing: Entry?
    @State private var showSettings = false
    #if os(iOS)
    @State private var confirmingPost = false
    @State private var postResult: String?
    @State private var posting = false
    #endif
    @FocusState private var inputFocused: Bool

    /// さかのぼれる日数
    private static let maxDaysBack = 3650
    /// 先に進める日数（間違えて先の日に入れてしまった記録を見られるように）
    private static let maxDaysAhead = 7

    private var day: DiaryDay { baseDay.adding(days: offset) }
    private var isToday: Bool { day == AppSettings.today }

    var body: some View {
        VStack(spacing: 0) {
            pages
            inputBar
        }
        .navigationTitle(day.title())
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { toolbar }
        .sheet(item: $editing) { entry in EntryEditor(entry: entry, onSave: { show($0) }) }
        #if os(iOS)
        .sheet(isPresented: $showSettings) { NavigationStack { SettingsView() } }
        #endif
        .alert("取り込めませんでした", isPresented: .constant(!importErrors.isEmpty)) {
            Button("OK") { importErrors = [] }
        } message: {
            Text(importErrors.joined(separator: "\n"))
        }
        #if os(iOS)
        .confirmationDialog(
            "\(NikkyDate.day(for: Date()).title())の日記を公開で投稿しますか？", isPresented: $confirmingPost,
            titleVisibility: .visible
        ) {
            Button("投稿・更新") {
                Task {
                    posting = true
                    postResult = await NikkySync.post()
                    posting = false
                }
            }
        }
        .alert(postResult ?? "", isPresented: .constant(postResult != nil)) {
            Button("OK") { postResult = nil }
        }
        #endif
        .task(id: day) {
            // スワイプで日付を次々に変えている間は取り込まない
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await runImport(force: false)
        }
        .refreshable { await runImport() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { followToday() }
        }
    }

    /// 開いたままで日付が変わった（区切りの時刻を過ぎた、タイムゾーンが変わった）とき、
    /// 今日を見ていたなら新しい今日に移る。前の日を見ていたならそのまま。
    private func followToday() {
        let today = AppSettings.today
        guard offset == 0, baseDay != today else { return }
        baseDay = today
    }

    // MARK: - 日付のページ

    @ViewBuilder
    private var pages: some View {
        #if os(iOS)
        DayPager(offset: $offset, range: -Self.maxDaysBack...Self.maxDaysAhead) { i in
            // ページは UIKit 側で作られ、SwiftUI の環境を引き継がないので、保存先と引っぱって更新を渡す
            DayEntriesList(day: baseDay.adding(days: i), editing: $editing)
                .modelContext(context)
                .refreshable { await runImport() }
        }
        // 基準の日が変わったら、前後のページも作り直す
        .id(baseDay)
        #else
        DayEntriesList(day: day, editing: $editing)
            .onTrackpadSwipe(isEnabled: editing == nil) { direction in
                switch direction {
                case .right: goBack()
                case .left: goForward()
                }
            }
        #endif
    }

    /// 記録が入っている日記の日のページに移る（編集で別の日に動かしたとき）
    private func show(_ entry: Entry) {
        let target = DiaryDay(containing: entry.start, boundaryHour: AppSettings.boundaryHour)
        let newOffset = baseDay.days(to: target)
        if (-Self.maxDaysBack...Self.maxDaysAhead).contains(newOffset) {
            offset = newOffset
        }
    }

    private func goBack() {
        if offset > -Self.maxDaysBack { offset -= 1 }
    }

    private func goForward() {
        if offset < Self.maxDaysAhead { offset += 1 }
    }

    // MARK: - 入力欄

    private var inputBar: some View {
        HStack(spacing: 8) {
            // 長い文は折り返して縦に広がる。改行は使わないので、return は記録の合図にする
            TextField("やったこと", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.roundedBorder)
                .focused($inputFocused)
                .onSubmit(add)
                .submitLabel(.done)
                .onChange(of: draft) { _, text in
                    if text.contains(where: \.isNewline) {
                        draft = text.filter { !$0.isNewline }
                        add()
                    }
                }
            Button(action: add) {
                Label("記録", systemImage: "arrow.up.circle.fill")
                    .labelStyle(.iconOnly)
                    .font(.title2)
            }
            .buttonStyle(.plain)
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(12)
        .background(.bar)
    }

    private func add() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // 今日なら今の時刻。過去の日なら正午ごろに置いて、編集画面で直してもらう。
        let start = isToday ? Date() : day.startDate.addingTimeInterval(8 * 3600)
        let entry = Entry(start: start, text: text)
        context.insert(entry)
        try? context.save()
        clearDraft(refocus: isToday)
        if !isToday { editing = entry }
    }

    /// 入力欄を空にする。変換中の文字が残ったまま ↑ を押すと、空にしたあとで
    /// 入力欄がその文字を確定して書き戻してしまうので、先にフォーカスを外して確定させてから空にする。
    private func clearDraft(refocus: Bool) {
        let wasFocused = inputFocused
        inputFocused = false
        Task { @MainActor in
            draft = ""
            if wasFocused && refocus { inputFocused = true }
        }
    }

    private func runImport(force: Bool = true) async {
        importing = true
        let errors = await Importer.importDay(day, into: context, force: force)
        importing = false
        guard !Task.isCancelled else { return }
        importErrors = errors
    }

    #if os(macOS)
    /// その日の記録を首相動静の文体にしてコピーし、Nikky の投稿画面を開く
    private func copyAndOpenNikky() {
        let descriptor = FetchDescriptor<Entry>(
            predicate: Entry.on(day, includeHidden: false),
            sortBy: [SortDescriptor(\.start)])
        let entries = (try? context.fetch(descriptor)) ?? []
        Pasteboard.copy(DoseiFormatter().format(entries.map(\.timelineItem)))
        openURL(AppSettings.nikkyNewPostURL(id: nikkyID))
    }
    #endif

    // MARK: - ツールバー

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        #if os(macOS)
        // iPhone はスワイプで変えるので矢印を出さない（バーが狭く、日付が隠れるため）
        ToolbarItemGroup(placement: .navigation) {
            Button("前の日", systemImage: "chevron.left") { withAnimation { goBack() } }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(offset <= -Self.maxDaysBack)
            Button("次の日", systemImage: "chevron.right") { withAnimation { goForward() } }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(offset >= Self.maxDaysAhead)
        }
        #endif
        ToolbarItemGroup(placement: .primaryAction) {
            #if os(macOS)
            // iPhone は下に引っぱって取り込む（バーが狭いので出さない）
            if importing {
                ProgressView().controlSize(.small)
            } else {
                Button("取り込む", systemImage: "arrow.triangle.2.circlepath") {
                    Task { await runImport() }
                }
            }
            Button("コピーしてNikkyを開く", systemImage: "arrow.up.forward.app", action: copyAndOpenNikky)
            #endif
            #if os(iOS)
            if posting {
                ProgressView()
            } else {
                Button("Nikky に投稿", systemImage: "paperplane") {
                    if NikkyAccount.cookie == nil {
                        postResult = "設定から Nikky にログインしてください"
                    } else {
                        confirmingPost = true
                    }
                }
            }
            Button("設定", systemImage: "gearshape") { showSettings = true }
            #endif
        }
    }
}
