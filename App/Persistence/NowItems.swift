import Core
import CoreData
import Foundation

/// **이번 달 적립을 이 달에 열어 봤나** (282번 · K2). 현황판 `지금 할 일` 의 `이번 달 적립` 줄과 점검 완료의
/// `다음에 볼 것` 이 같은 기억을 쓴다 — 한 번 열어 보면 그 달에는 다시 부르지 않는다.
///
/// **이 기기에만 기억한다** (`UserDefaults`, 동기화 안 함 · 모델 그대로). 폰마다 따로 본다.
enum ContributionSeen {
    /// **이름에 점을 넣지 않는다.** 이 값은 `UserDefaults` 에 직접 쓰고 화면이 `@AppStorage` 로 지켜본다 —
    /// 점이 든 이름은 키 경로로 읽혀 밖에서 쓴 변화가 화면에 안 닿을 수 있다(`contributionTaxFirst` 와 같은 결).
    static let key = "contributionSeenMonth"

    /// `2026-12` 꼴 — 달이 바뀌면 값이 달라져 줄이 저절로 다시 뜬다.
    static func stamp(_ date: Date = .now, calendar: Calendar = .app) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)"
    }

    /// 화면은 `@AppStorage(key)` 로 값을 쥐고 이것으로 묻는다 — 그래야 열어 본 순간 줄이 사라진다.
    static func isSeen(_ stored: String, asOf date: Date = .now) -> Bool {
        stored == stamp(date)
    }

    static func markSeen() {
        // CI 스크린샷이 시트를 찍으려고 연 것(`-startContribution`)은 열어 본 것으로 치지 않는다 —
        // 시뮬레이터에 남아, 뒤에 찍는 현황판에서 `이번 달 적립` 줄이 사라진다.
        guard !ProcessInfo.processInfo.arguments.contains("-startContribution") else { return }
        UserDefaults.standard.set(stamp(), forKey: key)
    }
}

extension Account {
    /// 만기까지 남은 날 — 오늘이면 0, 지났으면 음수. 만기를 안 적었으면 nil.
    /// 챙길 것 목록 · 현황판 `지금 할 일` · 점검 완료가 **같은 셈**을 쓴다 (282번).
    var daysUntilMaturity: Int? {
        guard let date = maturesOn else { return nil }
        let calendar = Calendar.app
        return calendar.dateComponents([.day],
                                       from: calendar.startOfDay(for: .now),
                                       to: calendar.startOfDay(for: date)).day
    }

    /// `엄마 · ISA` — 누구의 어느 계좌인지. 챙길 것 목록의 만기 줄 · 점검 안 `종목 추가` 의 계좌 줄이 같은 말을 쓴다.
    var ownedTitle: String {
        let who = owner?.name ?? ""
        return who.isEmpty ? weightLabel : "\(who) · \(weightLabel)"
    }
}

extension Holding {
    /// **새 종목 한 줄.** 점검 주기 · 자산군 · 상품 종류의 처음 값은 계좌 종류가 정한다 — 새 종목이 무조건 `매주` 라서
    /// 전월세보증금까지 매주 물어봤고(08 의 Claude 질문 1), 전월세보증금 계좌의 새 종목이 `주식 · ETF / 개별주` 로 떴다(50번).
    /// 자산 탭의 `종목 추가` 와 주간 점검 안의 `종목 추가`(282번)가 **같은 것**을 만든다.
    static func makeNew(in account: Account, context: NSManagedObjectContext) -> Holding {
        let assetClass = account.kind.defaultAssetClass
        return Holding(context: context, name: "", assetClass: assetClass,
                       instrumentType: assetClass.defaultInstrumentType,
                       cadence: account.kind.defaultCadence,
                       account: account, sortIndex: account.sortedHoldings.count)
    }
}

/// **지금 챙길 것들** (282번) — 현황판의 `지금 할 일` 과 점검 완료의 `다음에 볼 것` 이 **같은 셈**을 쓴다.
///
/// 새로 적는 것은 없다. 이미 있는 것(챙길 것 · 계좌 만기 · 이번 달 적립)을 한 자리에서 읽을 뿐이다 —
/// 정하는 자리는 그대로 `계획 → 챙길 것`, 계좌 편집의 `만기`, `계획` 의 월 적립이다.
@MainActor
enum NowItems {
    /// 며칠 안의 것을 올리나. 챙길 것 카드가 쓰던 30일(172번)을 만기에도 쓴다.
    static let window = 30

    /// 기한이 있는 줄 하나 — 챙길 것과 계좌 만기를 날짜순으로 함께 세운다.
    struct Due: Identifiable {
        let id: String
        let icon: String
        let title: String
        /// 남은 날 — 지났으면 음수.
        let days: Int
        /// `26일 남음` · `오늘까지` · `3일 지남`.
        let text: String
        /// 계좌 만기인가 — 만기 줄은 자산 탭으로 간다(챙길 것은 챙길 것 목록).
        var isMaturity = false
        var isLate: Bool { days < 0 }
    }

    /// 이번 달 적립을 받는 사람과 그 몫.
    struct Share: Identifiable {
        let member: Member
        let monthly: Money
        var id: UUID { member.id }
    }

    /// 안 끝낸 챙길 것 중 기한이 30일 안이거나 지난 것, 그리고 만기가 30일 안이거나 지난 지 30일이 안 된 계좌 —
    /// 가까운 것부터. 지난 만기의 끝(30일)은 챙길 것 목록의 `다가오는 만기` 와 같다 — 목록에서 사라진 만기가 여기만 남지 않게.
    static func due(todos: [TodoItem], accounts: [Account]) -> [Due] {
        let fromTodos: [Due] = todos.compactMap { item in
            guard !item.isGone, !item.isDone, let days = item.daysRemaining, days <= window else { return nil }
            return Due(id: "todo-\(item.id.uuidString)", icon: "checklist",
                       title: item.title.isEmpty ? "이름 없음" : item.title,
                       days: days, text: item.dueText)
        }
        let fromAccounts: [Due] = accounts.compactMap { account in
            guard !account.isGone, !account.isArchived,
                  let days = account.daysUntilMaturity, days >= -window, days <= window else { return nil }
            return Due(id: "maturity-\(account.id.uuidString)", icon: "calendar.badge.exclamationmark",
                       title: "\(account.ownedTitle) 만기",
                       days: days, text: daysText(days), isMaturity: true)
        }
        return (fromTodos + fromAccounts).sorted {
            $0.days != $1.days ? $0.days < $1.days : $0.title < $1.title
        }
    }

    /// 남은 날을 한마디로 — 챙길 것의 `26일 남음` 과 같은 결.
    static func daysText(_ days: Int) -> String {
        if days < 0 { return "\(-days)일 지남" }
        if days == 0 { return "오늘" }
        return "\(days)일 남음"
    }

    /// 이번 달 적립을 받을 사람과 몫 — 자산 탭에 `이번 달 적립` 한 줄이 서는 사람만(받을 계좌가 있는 사람).
    static func shares(members: [Member], plan: Plan?, taxFirst: Bool) -> [Share] {
        members.compactMap { member in
            guard !member.isGone else { return nil }
            let result = member.contributionPlan(plan: plan, members: members, taxFirst: taxFirst)
            guard !result.accounts.isEmpty else { return nil }
            return Share(member: member, monthly: result.monthly)
        }
    }

    /// 받는 사람들 몫의 합.
    static func total(_ shares: [Share]) -> Money {
        Money(minorUnits: shares.reduce(0) { $0 + $1.monthly.minorUnits }, currency: .krw)
    }

    /// `80만원 — 아빠 50만 · 엄마 30만`. 한 사람이면 금액만, 셋부터는 큰 몫 둘과 `외 n`.
    /// 금액 가리기를 거친다(`Won`).
    static func shareText(_ shares: [Share]) -> String {
        let head = Won.abbreviated(total(shares), suffix: "원")
        guard shares.count > 1 else { return head }
        let sorted = shares.sorted { $0.monthly.minorUnits > $1.monthly.minorUnits }
        let shown = sorted.prefix(2)
            .map { "\($0.member.name.isEmpty ? "이름 없음" : $0.member.name) \(Won.abbreviated($0.monthly))" }
            .joined(separator: " · ")
        let more = sorted.count > 2 ? " 외 \(sorted.count - 2)" : ""
        return "\(head) — \(shown)\(more)"
    }
}
