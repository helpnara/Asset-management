import CoreData
import SwiftUI

/// **원칙대로 했나요?** — 회고 아래 한 줄 (256번 B, 2026-12-06 사용자).
///
/// 강의(장사건물주 강호동)의 "기다림은 방치가 아니다 — 원칙대로 했는지 점검하고,
/// 안 된 것은 왜인지 돌아봐 고친다" 를 회고에 붙였다. 숫자(넣은 돈 · 자란 돈)는
/// 시간이 하는 일이고, 여기는 **내가 한 일**을 적는 자리다.
///
/// 목 · 실 · 감 카드와 같은 꼴이다 — 보기가 기본, `쓰기` · `편집` 으로 열고 `완료` 로 닫는다.
/// 저장은 `Autosave` 가 한다. 가족이 함께 쓰는 한 줄이라 마지막에 고친 사람이 아래에 남는다.
struct RetroNoteCard: View {
    let period: Retrospective.Period

    @Environment(\.managedObjectContext) private var context
    @Fetched(sort: \RetroNote.updatedAt, order: .reverse) private var notes: [RetroNote]

    @State private var body_ = ""
    @State private var loaded: Retrospective.Period?
    @State private var isEditing = false
    @FocusState private var focused: Bool

    private var note: RetroNote? { RetroNote.find(period, in: notes) }

    /// 다른 기기에서 고친 것이 내려오면 다시 읽는다 (목 · 실 · 감 147번과 같은 까닭).
    private var noteText: String {
        guard let note else { return "" }
        return "\(note.keptRaw)\u{1F}\(note.body)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("원칙대로 했나요?")
                    .font(.scaled(13, weight: .semibold))
                    .foregroundStyle(Color.ink)
                Spacer(minLength: 0)
                if isEditing {
                    Button("완료") { finish() }
                        .font(.scaled(12, weight: .semibold))
                        .foregroundStyle(Color.ink)
                } else {
                    Button(note == nil ? "쓰기" : "편집") { begin() }
                        .font(.scaled(12, weight: .semibold))
                        .foregroundStyle(Color.ink)
                }
            }

            Picker("원칙대로 했나요?", selection: keptBinding) {
                ForEach(RetroNote.Kept.choices) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)

            if isEditing {
                MultilineField(placeholder: "안 된 것 · 왜 · 다음엔", text: $body_, maxLines: 5)
                    .font(.scaled(13))
                    .foregroundStyle(Color.ink)
                    .focused($focused)
            } else {
                Text(body_.isEmpty ? "안 된 것 · 왜 · 다음엔 — 아직 안 적음" : body_)
                    .font(.scaled(13))
                    .foregroundStyle(body_.isEmpty ? Color.muted.opacity(0.6) : Color.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { begin() }
            }

            if let note {
                Text(note.stamp)
                    .font(.figure(11))
                    .foregroundStyle(Color.muted)
            }
            Text("넣은 돈 · 자란 돈은 시간이 하는 일입니다. 여기에는 우리가 한 일을 적습니다 — 원칙대로 넣고 기다렸는지, 안 됐다면 왜인지.")
                .font(.scaled(11))
                .foregroundStyle(Color.faint)
                .lineSpacing(3)
        }
        .padding(16)
        // 위 회고 카드와 같은 폭 · 모서리 — 화면이 이미 양옆 16 을 띄우므로 `cardSurface` 의 바깥 여백을 또 쓰지 않는다
        // (CI 386 스크린샷에서 이 카드만 좁았다).
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onAppear(perform: load)
        .onChange(of: period) { _, _ in
            if isEditing { finish() }
            load()
        }
        .onChange(of: noteText) { _, _ in
            guard !isEditing else { return }
            body_ = note?.body ?? ""
        }
        .onChange(of: body_) { _, value in
            guard isEditing, loaded == period else { return }
            RetroNote.write(period, body: value, existing: notes, in: context)
        }
        // 입력칸이 사라질 때도 쓴다 (199 A2) — 위 onChange 가 이미 썼으면 아무 일 없다.
        .onDisappear {
            guard isEditing, loaded == period else { return }
            RetroNote.write(period, body: body_, existing: notes, in: context)
        }
    }

    /// 고르면 바로 적는다. 글을 안 써도 "지켰다" 하나로 충분한 달이 있다.
    private var keptBinding: Binding<RetroNote.Kept> {
        Binding(
            get: { note?.kept ?? .unset },
            set: { RetroNote.write(period, kept: $0, existing: notes, in: context) }
        )
    }

    private func load() {
        loaded = period
        body_ = note?.body ?? ""
    }

    private func begin() {
        isEditing = true
        Task { @MainActor in focused = true }
    }

    private func finish() {
        focused = false
        isEditing = false
    }
}
