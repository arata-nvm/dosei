import DoseiCore
import SwiftUI

/// 投稿の前に、どの日の何が送られるかを確かめる画面
struct NikkyPostView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: NikkySync.Draft?
    @State private var plan: NikkyPublisher.Plan?
    @State private var message: String?
    @State private var working = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let status {
                        Text(status)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let draft {
                        Text(draft.text)
                            .textSelection(.enabled)
                    }
                    if working {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("\((draft?.day ?? NikkyDate.day(for: Date())).title())の日記")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: send) {
                    Text(isUpdate ? "更新する" : "公開で投稿")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canSend)
                .padding()
            }
        }
        .task { await load() }
    }

    private var isUpdate: Bool {
        if case .update = plan { true } else { false }
    }

    private var canSend: Bool {
        guard !working, let plan else { return false }
        if case .skip = plan { return false }
        return true
    }

    private var status: String? {
        if let message { return message }
        switch plan {
        case .create: return "未投稿"
        case .update: return "投稿済み。更新するとタイムラインの一番上に出ます"
        case .skip(let reason): return reason.errorDescription
        case nil: return nil
        }
    }

    private func load() async {
        do {
            let draft = try await NikkySync.draft()
            self.draft = draft
            plan = try await NikkySync.plan(for: draft)
        } catch {
            message = error.localizedDescription
        }
        working = false
    }

    private func send() {
        guard let draft else { return }
        working = true
        message = nil
        Task {
            do {
                try await NikkySync.send(draft)
                message = isUpdate ? "更新しました" : "投稿しました"
                plan = nil
            } catch {
                message = error.localizedDescription
            }
            working = false
        }
    }
}
