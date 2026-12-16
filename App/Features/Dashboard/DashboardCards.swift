import SwiftUI

/// **현황판 카드의 순서와 표시 여부** (docs/08-feedback.md 83번, C6).
///
/// 목·실·감 카드가 맨 위에 못 박혀 있었다. 가족 총자산을 먼저 보고 싶은 사람도
/// 있다 — 순서는 사람마다 다르니 기기에 둔다 (`UserDefaults`, 동기화 안 함).
/// 총자산 카드는 끌 수 없다. 그것이 없는 현황판은 현황판이 아니다.
enum DashboardCard: String, CaseIterable, Identifiable {
    // 선언 순서가 기본 순서다 (2026-09-11 사용자, 106번): 오늘의 원칙 →
    // 목·실·감 → 지금 할 일 → 로드맵 → 총자산 → 넣은 돈·자란 돈 → 나머지.
    // 원칙 한 줄을 맨 위에 둔 것은 148번 — 현황판을 열면 먼저 읽고 시작한다.
    case principle
    case diary
    /// **지금 할 일** (282번) — 예전 `이번 주 점검` 과 `챙길 것`(172번) 카드를 한 장으로. 저장된 이름은 `weekly` 그대로라
    /// 순서를 바꿔 둔 기기에서는 이번 주 점검이 있던 자리에 온다. 옛 이름 `todos` 는 모르는 이름이 되어 읽을 때 버려진다.
    case weekly
    case roadmap
    case hero
    case attribution
    case monthly
    case lifeEvents
    case trajectory
    case diagnostics
    case members
    case totals

    var id: String { rawValue }

    var label: String {
        switch self {
        case .principle: return "오늘의 운용 원칙"
        case .diary: return "오늘의 목 · 실 · 감"
        case .hero: return "가족 총자산"
        case .weekly: return "지금 할 일"
        case .attribution: return "얼마 넣어서 얼마 자랐나"
        case .monthly: return "지난달 회고"
        case .roadmap: return "전체 자산 로드맵"
        case .lifeEvents: return "인생 이벤트"
        case .trajectory: return "순자산 궤적"
        case .diagnostics: return "자산 진단"
        case .members: return "구성원"
        case .totals: return "자산 · 부채 나눠 보기"
        }
    }

    /// 끌 수 없는 카드.
    var isRequired: Bool { self == .hero }

    static let orderKey = "dashboard.cardOrder"
    static let hiddenKey = "dashboard.hiddenCards"

    /// 저장된 순서를 읽는다. 모르는 이름은 버리고, 빠진 카드(나중에 생긴 것)는
    /// 기본 순서의 자리에 끼워 넣는다 — 새 카드가 설정 때문에 영영 안 보이면 안 된다.
    static func order(from raw: String) -> [DashboardCard] {
        let saved = raw.split(separator: ",").compactMap { DashboardCard(rawValue: String($0)) }
        guard !saved.isEmpty else { return allCases }
        var result = saved
        for (index, card) in allCases.enumerated() where !result.contains(card) {
            let anchor = allCases[..<index].last { result.contains($0) }
            if let anchor, let at = result.firstIndex(of: anchor) {
                result.insert(card, at: at + 1)
            } else {
                result.insert(card, at: 0)
            }
        }
        return result
    }

    static func hidden(from raw: String) -> Set<DashboardCard> {
        Set(raw.split(separator: ",").compactMap { DashboardCard(rawValue: String($0)) })
            .subtracting(allCases.filter(\.isRequired))
    }

    static func encode(_ cards: [DashboardCard]) -> String {
        cards.map(\.rawValue).joined(separator: ",")
    }

    static func encode(_ cards: Set<DashboardCard>) -> String {
        encode(allCases.filter { cards.contains($0) })
    }

    static let nowCardMigratedKey = "dashboard.nowCardMigrated"

    /// **카드 둘이 하나가 된 날 한 번** (282번). 순서는 손댈 것이 없다 — `weekly` 가 제자리를 지킨다.
    /// 숨김만 한 가지 본다: **`이번 주 점검` 만 끄고 `챙길 것` 은 켜 둔 기기.** 그대로 두면 합친 카드가 숨겨져
    /// 보고 있던 챙길 것까지 함께 사라진다 — 한 번 다시 켠다. 둘 다 껐으면 그대로 숨긴다.
    /// 앱이 뜰 때 부른다. 두 번째부터는 아무 일도 하지 않는다.
    static func migrateNowCard(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: nowCardMigratedKey) else { return }
        defaults.set(true, forKey: nowCardMigratedKey)
        let hidden = Set((defaults.string(forKey: hiddenKey) ?? "").split(separator: ",").map(String.init))
        guard hidden.contains(DashboardCard.weekly.rawValue), !hidden.contains("todos") else { return }
        defaults.set(hidden.subtracting([DashboardCard.weekly.rawValue]).sorted().joined(separator: ","),
                     forKey: hiddenKey)
    }
}

/// 설정 → 현황판 카드 순서.
struct DashboardCardsView: View {
    @AppStorage(DashboardCard.orderKey) private var orderRaw = ""
    @AppStorage(DashboardCard.hiddenKey) private var hiddenRaw = ""

    private var order: [DashboardCard] { DashboardCard.order(from: orderRaw) }
    private var hidden: Set<DashboardCard> { DashboardCard.hidden(from: hiddenRaw) }

    var body: some View {
        List {
            Section {
                ForEach(order) { card in
                    Toggle(isOn: Binding(
                        get: { !hidden.contains(card) },
                        set: { on in
                            var next = hidden
                            if on { next.remove(card) } else if !card.isRequired { next.insert(card) }
                            hiddenRaw = DashboardCard.encode(next)
                        }
                    )) {
                        Text(card.label)
                            .foregroundStyle(hidden.contains(card) ? Color.muted : Color.ink)
                    }
                    .disabled(card.isRequired)
                }
                .onMove { source, destination in
                    var next = order
                    next.move(fromOffsets: source, toOffset: destination)
                    orderRaw = DashboardCard.encode(next)
                }
            } footer: {
                Text("끌어서 순서를 바꾸고, 스위치로 카드를 숨깁니다. 가족 총자산은 숨길 수 없습니다. 이 기기에만 적용됩니다.")
            }

            Section {
                Button("기본 순서로 되돌리기") {
                    orderRaw = ""
                    hiddenRaw = ""
                }
                .disabled(orderRaw.isEmpty && hiddenRaw.isEmpty)
            }
        }
        // 손잡이가 늘 보이게 — 편집 버튼을 찾아 누르게 하지 않는다.
        .environment(\.editMode, .constant(.active))
        .readableWidth()
        .navigationTitle("현황판 카드 순서")
        .navigationBarTitleDisplayMode(.inline)
    }
}
