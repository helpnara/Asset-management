import Core
import CoreData
import SwiftUI

/// **분류 한 번에 고치기** (274번, 12-14 사용자: *"한번에 분류 유형 변경, 유지 선택하는 형태"*).
///
/// 분류 점검이 짚은 곳을 한 줄씩 늘어놓고 곳마다 `바꾸기` · `유지` 를 고른다. 기본은 `바꾸기` — 맨 아래 단추
/// 한 번이면 끝난다. `유지` 는 이 기기에서 기억해 다시 묻지 않는다(`KeptClassifications`, 모델 그대로).
/// 목록은 연 순간의 것으로 고정한다 — 고르는 동안 줄이 사라지거나 순서가 바뀌면 엉뚱한 줄을 누른다.
struct ClassificationReviewView: View {
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.self) private var environment

    @State private var items: [ClassificationCheck.Item] = []
    @State private var kept: Set<String> = []
    @State private var loaded = false

    /// 고칠 수 있는 사람의 것만 — 보기 전용 구성원의 계좌는 목록에 안 나온다.
    private var editable: [ClassificationCheck.Item] {
        items.filter { environment.mayEdit($0.account.owner) && !$0.account.isGone && !($0.holding?.isGone ?? false) }
    }

    private var toChange: [ClassificationCheck.Item] {
        editable.filter { !kept.contains($0.id) && $0.canApply }
    }

    var body: some View {
        NavigationStack {
            List {
                if editable.isEmpty {
                    Text(loaded ? "고칠 곳이 없습니다." : "")
                        .font(.scaled(13))
                        .foregroundStyle(Color.muted)
                }
                Section {
                    ForEach(editable) { item in
                        row(item)
                    }
                } footer: {
                    Text("이름만 보고 한 짐작입니다. 일부러 그렇게 적은 곳은 `유지` 로 두세요 — 이 기기에서 기억해 다시 묻지 않습니다(이름을 바꾸거나 제안이 달라지면 다시 묻습니다). 혼합형 주식 비중은 숫자를 직접 적어야 해서 종목 편집에서 고칩니다.")
                }
            }
            .navigationTitle("분류 한 번에 고치기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(toChange.isEmpty ? "유지만 저장" : "\(toChange.count)곳 바꾸기") { commit() }
                        .fontWeight(.semibold)
                        .disabled(editable.isEmpty)
                }
            }
            .onAppear {
                guard !loaded else { return }
                items = ClassificationCheck.items(members).items
                loaded = true
            }
        }
    }

    private func row(_ item: ClassificationCheck.Item) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(place(item))
                .font(.scaled(13, weight: .semibold))
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(item.mismatches.enumerated()), id: \.offset) { _, m in
                Text(describe(m))
                    .font(.scaled(12))
                    .foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Picker("", selection: Binding(
                get: { kept.contains(item.id) },
                set: { keep in
                    if keep { kept.insert(item.id) } else { kept.remove(item.id) }
                }
            )) {
                Text(item.canApply ? "바꾸기" : "나중에").tag(false)
                Text("유지").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.vertical, 2)
    }

    private func place(_ item: ClassificationCheck.Item) -> String {
        let owner = item.account.owner?.name ?? ""
        let account = item.account.name.isEmpty ? item.account.kind.label : item.account.name
        var parts = [owner, account]
        if let holding = item.holding { parts.append(holding.name.isEmpty ? "이름 없음" : holding.name) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func describe(_ m: NameClassifier.Mismatch) -> String {
        switch m.field {
        case .assetClass: return "자산군 \(m.current) → \(m.suggested)"
        case .instrumentType: return "상품 종류 \(m.current) → \(m.suggested)"
        case .country: return "상장 국가 \(m.current) → \(m.suggested)"
        case .investmentCountry: return "투자 국가 \(m.current) → \(m.suggested)"
        case .accountKind: return "계좌 종류 \(m.current) → \(m.suggested)"
        case .equityShare: return "혼합형 주식 비중을 안 적음 — 종목 편집에서 적습니다"
        }
    }

    private func commit() {
        KeptClassifications.keep(editable.filter { kept.contains($0.id) }.map(\.id))
        if ClassificationCheck.apply(toChange, in: context) > 0 {
            Autosave.shared.save(context)
        }
        dismiss()
    }
}
