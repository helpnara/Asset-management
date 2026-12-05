import CoreData
import SwiftUI

/// 운용 원칙 — 1페이지 D블록을 채우는 곳.
///
/// 원칙은 사람이 쓰는 문장이라 앱이 지어낼 수 없다. 담을 곳만 만든다
/// (docs/08-feedback.md 10번).
///
/// 자산 진단(여섯 가지)과는 다른 것이다. 진단은 계산으로 판정할 수 있는 것을
/// 보고, 여기는 **"하락장에도 멈추지 않는다"** 처럼 계산으로는 못 보는 것을
/// 글로 남긴다.
struct PrincipleListView: View {
    @Environment(\.managedObjectContext) private var context
    // 원칙은 1페이지에 실려 가족 밖으로도 나가는 문서다 — 관리자만 고친다.
    @Environment(\.canManageHousehold) private var canManageHousehold
    @Fetched(sort: \Principle.order) private var principles: [Principle]
    /// 고치는 것은 시트에서 한다 (152번 2-1). 목록에 입력칸을 늘어놓으면
    /// **목록이 아니라 편집 폼**으로 보이고, 적지 않은 `부연 설명` ·
    /// `점검 주기` 빈 칸이 열여섯 줄 내내 따라다녀 길이가 두 배가 된다.
    /// 마일스톤 · 할 일 · 일기가 전부 "누르면 시트" 라 꼴도 여기만 달랐다.
    @State private var editing: Principle?
    /// 방금 만든 것 — 시트에서 `취소` 하면 지운다 (104번과 같은 꼴).
    @State private var newIDs: Set<UUID> = []

    /// 지우기를 기다리는 원칙 (181번).
    @State private var pendingDelete = PendingDelete<Principle>()

    /// `새 기본 원칙으로 바꾸기` 확인 창 (233번).
    @State private var confirmsReplace = false

    var body: some View {
        list
            .confirmsDelete(pendingDelete, title: "이 원칙을 삭제할까요?",
                            message: { _ in "1페이지 계획서의 원칙 칸에서도 사라집니다. 되돌릴 수 없습니다." },
                            perform: remove)
            .readableWidth()
            .navigationTitle("운용 원칙")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .overlay { emptyNote }
            .alert("새 기본 원칙으로 바꿀까요?", isPresented: $confirmsReplace) {
                Button("바꾸기", role: .destructive) { replaceLegacy() }
                Button("그만두기", role: .cancel) {}
            } message: {
                Text(replaceMessage)
            }
            .sheet(item: $editing, onDismiss: { newIDs.removeAll() }) { principle in
                PrincipleEditView(principle: principle,
                                  isNew: !principle.isGone && newIDs.contains(principle.id),
                                  onDelete: { remove(principle) })
                    .saveFailureBand()
            }
    }

    /// **툴바를 따로 뽑는다.** `.toolbar { ... }` 는 `ViewBuilder` 판과
    /// `ToolbarContentBuilder` 판이 둘 다 있어서, 안이 조금만 복잡해지면
    /// 어느 쪽인지 못 골라 `ambiguous use of 'toolbar(content:)'` 로 막힌다.
    /// 반환 타입을 `some ToolbarContent` 로 적어 두면 고를 것이 없다.
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if canManageHousehold { EditButton() }
        }
    }

    private var list: some View {
        List {
            Section {
            ForEach(principles) { principle in
                // 보기 전용이면 버튼으로 두지 않는다 — 눌러도 아무 일이 없는
                // 버튼은 잠긴 화면이 아니라 고장 난 화면으로 읽힌다.
                if canManageHousehold {
                    Button { editing = principle } label: { PrincipleRow(principle: principle) }
                        .buttonStyle(.plain)
                        // 밀어 지우기 (180 · 181번). 확인 창은 화면에 한 장.
                        .swipeDelete { pendingDelete.item = principle }
                } else {
                    PrincipleRow(principle: principle)
                }
            }
            .onMove(perform: canManageHousehold
                    ? { (offsets: IndexSet, destination: Int) in
                        move(offsets, to: destination)
                    } : nil)

            if canManageHousehold {
                Button {
                    add()
                } label: {
                    Label("원칙 추가", systemImage: "plus")
                        .font(.scaled(13))
                }
            }
            } footer: {
                // 사용자 목록의 `※` 줄 (233번). 원칙이 있을 때만 — 빈 화면 안내와 겹치지 않게.
                if !principles.isEmpty {
                    Text("※ " + DefaultPrinciples.disclaimer)
                }
            }

            // 옛 기본 원칙(211번 스물여섯)이 남아 있으면 넣기 대신 바꾸기 (233번).
            // 넣기만 두면 같은 뜻의 원칙이 옛 말투 · 새 말투로 두 벌이 된다.
            if !legacyDefaults.isEmpty && canManageHousehold {
                Section {
                    Button {
                        confirmsReplace = true
                    } label: {
                        Label("새 기본 원칙으로 바꾸기 (\(DefaultPrinciples.items.count)개)",
                              systemImage: "arrow.triangle.2.circlepath")
                            .font(.scaled(13))
                    }
                } footer: {
                    Text("예전 기본 원칙 \(legacyDefaults.count)개를 말투를 맞추고 중요한 순서로 다시 정리한 \(DefaultPrinciples.items.count)개로 바꿉니다. 직접 적은 원칙은 그대로 뒤에 둡니다.")
                }
            } else if !missingDefaults.isEmpty && canManageHousehold {
            // 기본값을 첫 실행 때 심지 않는 이유는 `DefaultPrinciples` 에 적어 두었다.
            // 이미 쓰고 있는 사람에게도 와야 해서 버튼으로 둔다.
                Section {
                    Button {
                        addDefaults()
                    } label: {
                        Label("기본 원칙 넣기 (\(missingDefaults.count)개)",
                              systemImage: "text.badge.plus")
                            .font(.scaled(13))
                    }
                } footer: {
                    // 처음이면 전부, 이미 쓰고 있으면 새로 더해진 것만 (256번 — 한 개가 맨 뒤에 붙는다).
                    Text(missingDefaults.count == DefaultPrinciples.items.count
                         ? "투자 원칙 \(DefaultPrinciples.items.count)개를 설명까지 넣습니다. 넣은 뒤에 고치고 지울 수 있고, 이미 적어 둔 것과 같은 문장은 건너뜁니다."
                         : "새로 더해진 기본 원칙 \(missingDefaults.count)개를 맨 뒤에 넣습니다. 이미 있는 원칙 중 설명이 빈 것은 기본 설명으로 채웁니다. 적어 둔 순서와 문장은 그대로입니다.")
                }
            }
        }
    }

    @ViewBuilder
    private var emptyNote: some View {
        if principles.isEmpty {
            VStack(spacing: 10) {
                Text("아직 적은 원칙이 없습니다")
                    .font(.scaled(14, weight: .semibold))
                    .foregroundStyle(Color.ink)
                Text("\"동결 종목에는 신규 자금을 넣지 않는다\" 처럼\n지키기로 한 것을 적어 두면 1페이지에 함께 나갑니다.\n\n위의 기본 원칙 넣기 를 누르면 \(DefaultPrinciples.items.count)개로 시작할 수 있습니다.")
                    .font(.scaled(12))
                    .foregroundStyle(Color.muted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }
            .padding(30)
            // 비어 있을 때 뜨는 안내가 아래 버튼을 가로채면 안 된다.
            .allowsHitTesting(false)
        }
    }

    /// 만들자마자 시트를 연다 — 빈 줄만 하나 생기고 어디에 적는지 모르는 것이
    /// 이 화면의 원래 문제였다.
    private func add() {
        let principle = Principle(context: context, order: principles.count + 1)
        newIDs.insert(principle.id)
        editing = principle
    }

    /// 시트 안에서 지울 때. 번호를 다시 매긴다.
    private func remove(_ principle: Principle) {
        context.delete(principle)
        renumber()
    }

    /// 아직 없는 기본 원칙들. 전부 있으면 버튼 자체가 사라진다.
    private var missingDefaults: [DefaultPrinciples.Item] {
        DefaultPrinciples.missing(from: principles)
    }

    /// 기기에 남은 옛 기본 원칙 (233번).
    private var legacyDefaults: [Principle] {
        DefaultPrinciples.legacy(in: principles)
    }

    private var replaceMessage: String {
        let own = principles.count - legacyDefaults.count
        let ownText = own > 0 ? " 직접 적은 원칙 \(own)개는 그 뒤에 그대로 둡니다." : ""
        return "예전 기본 원칙 \(legacyDefaults.count)개를 지우고, 새 기본 원칙 \(DefaultPrinciples.items.count)개를 1번부터 넣습니다.\(ownText) 1페이지와 가족 기기에도 같이 바뀝니다."
    }

    /// 옛 기본 원칙을 지우고 새 기본 원칙을 맨 앞에, 직접 적은 것은 적어 둔 순서대로 그 뒤에 (233번).
    /// 새 기본과 같은 제목이 이미 있으면 그것을 새 자리로 옮긴다 — 두 벌이 되지 않게.
    private func replaceLegacy() {
        let current = principles
        for principle in current where DefaultPrinciples.isLegacy(principle.title) {
            context.delete(principle)
        }
        let kept = current.filter { !DefaultPrinciples.isLegacy($0.title) }
        let keptByTitle = Dictionary(kept.map { ($0.title.trimmingCharacters(in: .whitespacesAndNewlines), $0) },
                                     uniquingKeysWith: { first, _ in first })
        var order = 0
        var used: Set<UUID> = []
        for item in DefaultPrinciples.items {
            order += 1
            if let same = keptByTitle[item.title], !used.contains(same.id) {
                same.order = order
                used.insert(same.id)
            } else {
                _ = Principle(context: context, order: order, title: item.title, detail: item.detail)
            }
        }
        for principle in kept where !used.contains(principle.id) {
            order += 1
            principle.order = order
        }
        // 새 원칙을 가구에 매단 뒤 바로 저장 — 가족 기기로 같이 간다 (Autosave 의 `saveNow` 와 같은 순서).
        Household.attachNew(in: context)
        Autosave.shared.save(context)
    }

    /// 있는 것 뒤에 이어 붙인다. 적어 둔 순서를 흔들지 않는다.
    private func addDefaults() {
        var order = principles.count
        for item in missingDefaults {
            order += 1
            _ = Principle(context: context, order: order, title: item.title, detail: item.detail)
        }
        // 기본에 새로 생긴 설명을 빈 칸에만 채운다 (256번).
        for (principle, detail) in DefaultPrinciples.blankDetails(in: principles) {
            principle.detail = detail
        }
    }

    private func move(_ offsets: IndexSet, to destination: Int) {
        var items = principles
        items.move(fromOffsets: offsets, toOffset: destination)
        for (index, item) in items.enumerated() { item.order = index + 1 }
    }

    /// 번호는 1페이지에 그대로 찍히므로 빈 번호를 남기지 않는다.
    private func renumber() {
        for (index, item) in principles.enumerated() where item.order != index + 1 {
            item.order = index + 1
        }
    }
}

/// 한 줄. 번호 · 제목, 적어 둔 것이 있으면 부연과 점검 주기까지 **작게** 곁들인다.
/// 적지 않은 칸은 줄에 자리를 차지하지 않는다 (152번 2-1).
///
/// 관리 객체를 그리는 줄이라 `@ObservedObject` 로 받는다 — 시트에서 고치고
/// 닫았을 때 목록이 그대로이던 것(150번)과 같은 이유다.
private struct PrincipleRow: View {
    @ObservedObject var principle: Principle

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "\(principle.order).")
                .font(.figure(13, weight: .semibold))
                .foregroundStyle(Color.faint)
            VStack(alignment: .leading, spacing: 3) {
                Text(principle.title.isEmpty ? "이름 없음" : principle.title)
                    .font(.scaled(14, weight: .medium))
                    .foregroundStyle(principle.title.isEmpty ? Color.faint : Color.ink)
                    .multilineTextAlignment(.leading)
                if !principle.detail.isEmpty {
                    Text(principle.detail)
                        .font(.scaled(11.5))
                        .foregroundStyle(Color.muted)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                if !principle.reviewNote.isEmpty {
                    Text(principle.reviewNote)
                        .font(.scaled(11))
                        .foregroundStyle(Color.faint)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

/// 원칙 하나를 고치는 시트 (152번 2-1). 다른 목록(마일스톤 · 할 일)과 같은 꼴이다.
struct PrincipleEditView: View {
    @ObservedObject var principle: Principle
    /// 방금 만든 것인가 — 취소하면 지운다 (104번).
    var isNew = false
    var onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    @State private var snapshot: EditSnapshot?

    var body: some View {
        // 지운 객체를 시트가 내려가며 한 번 더 그리다 죽지 않게 (189번).
        if principle.isGone {
            Color.clear
        } else {
            editor
        }
    }

    @ViewBuilder private var editor: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("한 줄 제목 (하락을 두려워하지 마라 …)", text: $principle.title,
                              axis: .vertical)
                        .lineLimit(1...3)
                } footer: {
                    Text("1페이지에 이 문장이 그대로 실립니다. 앱이 문장을 다듬지 않습니다.")
                }

                Section("부연") {
                    MultilineField(placeholder: "자세한 내용", text: $principle.detail, maxLines: 5)
                }

                Section {
                    TextField("점검 주기 (분기 1회 …)", text: $principle.reviewNote)
                } header: {
                    Text("점검 주기")
                } footer: {
                    Text("언제 돌아볼지를 스스로 적어 두는 칸입니다. 앱이 이 주기로 부르지는 않습니다.")
                }

                if !isNew {
                    Section {
                        DeleteButton("이 원칙을 삭제할까요?",
                                     consequence: "1페이지 계획서의 원칙 칸에서도 사라집니다. 되돌릴 수 없습니다.") {
                            onDelete()
                            dismiss()
                        }
                    }
                }
            }
            .readableWidth()
            .navigationTitle(isNew ? "원칙 추가" : "운용 원칙")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") {
                        if isNew { context.delete(principle) } else { snapshot?.restore(to: principle) }
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }.fontWeight(.semibold)
                }
            }
            .onAppear { if snapshot == nil { snapshot = EditSnapshot(of: principle) } }
        }
    }
}
