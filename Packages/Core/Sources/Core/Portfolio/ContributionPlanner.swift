import Foundation

/// **이번 달 적립을 어디에 얼마씩** (278번, 12-15 사용자: *"실제로 엄마 월적립금은 50만원으로 계획에 들어가있는데 …
/// 더 이상해"* → *"상태가 적립중인 것들만 모으면 될 것 같은데?"* → *"구성원 아래에 적립 제안을 한줄 넣어서"*).
///
/// 예전 어림은 한 사람의 월 적립을 **그 사람 자산 전체**(보증금 · 청약 · 동결 종목까지)에서 이 계좌가 차지하는 몫으로
/// 나눴다 — 월 50만원인데 계좌 하나에 1만원이 나왔다. 이제 **`적립중` 인 종목만** 모은다:
///
/// 1. 계좌 몫 = 월 적립 × (그 계좌의 적립중 종목 합 ÷ 그 사람의 적립중 종목 합). 1원 잔돈은 가장 큰 계좌에.
/// 2. 계좌 안 = 넣고 난 뒤의 목표 금액(`(계좌 전체 + 몫) × 목표 비중`)에서 지금 금액을 뺀 **모자란 만큼**에 비례.
///    동결 종목은 계좌 전체에는 세되 돈은 받지 않는다. 적립중 종목이 다 목표를 넘겼으면 목표 비중대로 나눈다.
/// 3. 목표가 하나도 없는 계좌는 종목까지 나누지 않는다(`hasTargets == false`) — 계좌 금액만 말한다.
///
/// 파는 이야기는 하지 않는다(`Allocation.contributionSplit` 과 같은 생각). 금액은 전부 정수 · `Decimal`.
public enum ContributionPlanner {

    public struct Holding: Sendable, Hashable {
        public var label: String
        public var amount: Money
        /// 계좌 안 목표 비중(basis point). 없으면 nil.
        public var targetBP: Int?
        /// 이번 달 돈을 받는가 — 상태가 `적립중`(옛 `신규` 포함).
        public var isActive: Bool
        public init(label: String, amount: Money, targetBP: Int?, isActive: Bool) {
            self.label = label
            self.amount = amount
            self.targetBP = targetBP
            self.isActive = isActive
        }
    }

    public struct Account: Sendable, Hashable {
        public var id: UUID
        public var name: String
        public var holdings: [Holding]
        public init(id: UUID, name: String, holdings: [Holding]) {
            self.id = id
            self.name = name
            self.holdings = holdings
        }
    }

    public struct Line: Sendable, Hashable {
        public let label: String
        public let amount: Money
    }

    public struct AccountPlan: Sendable, Hashable, Identifiable {
        public let id: UUID
        public let name: String
        /// 이 계좌 몫.
        public let amount: Money
        /// 종목별 금액 — 목표가 없으면 비어 있다.
        public let lines: [Line]
        public let hasTargets: Bool
    }

    /// 계좌마다의 몫과 종목별 금액. 적립중 종목이 없거나 월 적립이 0 이면 빈 목록.
    public static func plan(monthly: Money, accounts: [Account]) -> [AccountPlan] {
        guard monthly.minorUnits > 0 else { return [] }
        let currency = monthly.currency
        let actives = accounts.map { account in
            account.holdings.filter(\.isActive).reduce(0) { $0 + max($1.amount.minorUnits, 0) }
        }
        let totalActive = actives.reduce(0, +)
        // 적립중 종목은 있는데 금액이 다 0 이면(이제 막 사려는 계좌) 적립중 종목이 있는 계좌끼리 똑같이 나눈다.
        let eligible = accounts.indices.filter { accounts[$0].holdings.contains(where: \.isActive) }
        guard !eligible.isEmpty else { return [] }

        var shares = [Int](repeating: 0, count: accounts.count)
        if totalActive > 0 {
            for index in eligible {
                shares[index] = SafeMath.share(monthly.minorUnits, times: actives[index], over: totalActive)
            }
        } else {
            for index in eligible { shares[index] = monthly.minorUnits / eligible.count }
        }
        // 버림으로 남은 잔돈은 가장 큰 몫에.
        let remainder = monthly.minorUnits - shares.reduce(0, +)
        if remainder != 0, let top = eligible.max(by: { shares[$0] < shares[$1] }) {
            shares[top] += remainder
        }

        return eligible.compactMap { index in
            let share = shares[index]
            guard share > 0 else { return nil }
            let account = accounts[index]
            let lines = split(share, in: account, currency: currency)
            return AccountPlan(id: account.id, name: account.name,
                               amount: Money(minorUnits: share, currency: currency),
                               lines: lines,
                               hasTargets: account.holdings.contains { $0.isActive && ($0.targetBP ?? 0) > 0 })
        }
    }

    /// 계좌 안에서 적립중 종목끼리 나눈다. 목표가 없으면 빈 목록.
    private static func split(_ share: Int, in account: Account, currency: CurrencyCode) -> [Line] {
        let active = account.holdings.filter { $0.isActive && ($0.targetBP ?? 0) > 0 }
        guard !active.isEmpty else { return [] }
        let total = account.holdings.reduce(0) { $0 + max($1.amount.minorUnits, 0) }
        let after = Decimal(total + share)

        var weights: [(String, Decimal)] = []
        for holding in active {
            let want = after * Decimal(holding.targetBP ?? 0) / 10_000
            let gap = want - Decimal(max(holding.amount.minorUnits, 0))
            if gap > 0 { weights.append((holding.label, gap)) }
        }
        // 적립중 종목이 다 목표를 넘겼다 — 돈은 어딘가 들어가야 하니 목표 비중대로.
        if weights.isEmpty {
            weights = active.map { ($0.label, Decimal($0.targetBP ?? 0)) }
        }
        let sum = weights.reduce(Decimal(0)) { $0 + $1.1 }
        guard sum > 0 else { return [] }

        var amounts = weights.map { Decimals.roundedInt(Decimal(share) * $0.1 / sum, rounding: .bankers) }
        let remainder = share - amounts.reduce(0, +)
        if remainder != 0, let top = weights.indices.max(by: { weights[$0].1 < weights[$1].1 }) {
            amounts[top] += remainder
        }
        return zip(weights, amounts)
            .filter { $0.1 > 0 }
            .map { Line(label: $0.0.0, amount: Money(minorUnits: $0.1, currency: currency)) }
    }
}

public extension HoldingStatus {
    /// **이번 달 적립을 받는 상태인가** (278번). `적립중` 과, 예전 값으로만 남은 `신규` 가 받는다.
    /// `동결` · `정리 완료` 는 갖고만 있거나 다 판 것이라 받지 않는다.
    var receivesContribution: Bool {
        self == .accumulating || self == .new
    }

    /// 상태를 고를 때 보여 주는 것 — 사용자가 실제로 쓰는 둘(12-15: 새 종목은 바로 적립, 다 팔면 삭제).
    static let choices: [HoldingStatus] = [.accumulating, .frozen]

    /// 상태 칸 아래 한 줄.
    var meaning: String {
        switch self {
        case .accumulating: return "적립중 — 매달 넣습니다. 이번 달 적립을 나눌 때 이 종목들끼리 나눕니다."
        case .frozen: return "동결 — 갖고만 있습니다. 이번 달 적립을 나눌 때 빠집니다."
        case .new: return "신규 — 예전 값입니다. 적립중과 같이 셉니다. 사서 넣기 시작했으면 적립중으로 바꾸세요."
        case .closed: return "정리 완료 — 예전 값입니다. 동결과 같이 셉니다. 다 팔았으면 종목을 삭제해도 됩니다."
        }
    }
}
