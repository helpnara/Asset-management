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
        /// 세제혜택 계좌(IRP · 연금저축 · ISA)면 채우는 순서(0 이 먼저). 아니면 nil. (279번)
        public var taxRank: Int?
        /// 올해 남은 한도(원). 한도를 안 적었으면 nil(한도 없이 받는다), 다 채웠으면 0. (279번)
        public var remainingLimit: Int?
        public init(id: UUID, name: String, holdings: [Holding], taxRank: Int? = nil, remainingLimit: Int? = nil) {
            self.id = id
            self.name = name
            self.holdings = holdings
            self.taxRank = taxRank
            self.remainingLimit = remainingLimit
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
        /// 세제혜택 계좌인가 · 넣기 전 올해 남은 한도 (279번). 화면이 계좌 옆에 적는다.
        public var isTaxAdvantaged = false
        public var remainingLimit: Money?
    }

    /// 나누는 방식 (279번, 12-16 사용자: *"세제혜택 고려 체크박스를 둬서 …"*).
    public enum Mode: Sendable, Hashable {
        /// 세제혜택 계좌를 채우는 순서대로 남은 한도까지 먼저. 남는 돈은 나머지 계좌의 모자란 종목으로.
        case taxFirst
        /// 계좌 종류를 가리지 않고 목표 비중에 가장 모자란 종목부터.
        case shortfall
    }

    public struct Result: Sendable, Hashable {
        public let accounts: [AccountPlan]
        /// 넣을 곳을 못 찾은 돈 — 남은 한도가 월 적립보다 작고 다른 받을 계좌가 없을 때.
        public let unallocated: Money
        /// 올해 한도를 다 채워 빠진 계좌 이름.
        public let filled: [String]
    }

    /// **세제혜택을 고려해 나눈다** (279번). 두 방식 모두 —
    /// - 올해 한도를 다 채운 계좌(`remainingLimit == 0`)는 빠진다. 어떤 계좌도 남은 한도보다 많이 받지 않는다.
    /// - `적립중` 종목이 없는 계좌는 빠진다. 계좌 안 나누기는 278번 규칙 그대로다.
    ///
    /// `taxFirst`: 세제혜택 계좌를 `taxRank` 순서로 남은 한도(없으면 남은 돈 전부)까지 채우고, 남는 돈을 나머지 계좌에 `shortfall` 로.
    /// `shortfall`: 계좌마다 적립중 종목의 **모자란 금액**(`계좌 전체 × 목표 − 지금`, 0 아래는 0)을 더해 그 비율로 나눈다.
    /// 모자란 종목이 하나도 없으면(목표가 없거나 다 넘김) 278번처럼 적립중 종목 금액 비율로 나눈다.
    public static func plan(monthly: Money, accounts: [Account], mode: Mode) -> Result {
        let currency = monthly.currency
        let filled = accounts.filter { $0.remainingLimit.map { $0 <= 0 } ?? false }.map(\.name)
        guard monthly.minorUnits > 0 else {
            return Result(accounts: [], unallocated: .zero(currency), filled: filled)
        }
        let eligible = accounts.indices.filter {
            accounts[$0].holdings.contains(where: \.isActive) && (accounts[$0].remainingLimit ?? 1) > 0
        }
        var given = [Int](repeating: 0, count: accounts.count)
        var left = monthly.minorUnits

        var rest = eligible
        if mode == .taxFirst {
            let tax = eligible.filter { accounts[$0].taxRank != nil }
                .sorted { (accounts[$0].taxRank ?? 0, $0) < (accounts[$1].taxRank ?? 0, $1) }
            for index in tax where left > 0 {
                let give = min(left, accounts[index].remainingLimit ?? left)
                given[index] = give
                left -= give
            }
            rest = eligible.filter { accounts[$0].taxRank == nil }
        }
        if left > 0 {
            left = spread(left, over: rest, accounts: accounts, given: &given)
        }

        let plans: [AccountPlan] = accounts.indices.compactMap { index in
            let share = given[index]
            guard share > 0 else { return nil }
            let account = accounts[index]
            return AccountPlan(id: account.id, name: account.name,
                               amount: Money(minorUnits: share, currency: currency),
                               lines: split(share, in: account, currency: currency),
                               hasTargets: account.holdings.contains { $0.isActive && ($0.targetBP ?? 0) > 0 },
                               isTaxAdvantaged: account.taxRank != nil,
                               remainingLimit: account.remainingLimit.map { Money(minorUnits: $0, currency: currency) })
        }
        return Result(accounts: plans, unallocated: Money(minorUnits: left, currency: currency), filled: filled)
    }

    /// 모자란 금액 비율로, 모자란 곳이 없거나 한도에 막혀 남으면 적립중 금액 비율로, 그것도 0 이면 똑같이. 남은 돈을 돌려준다.
    private static func spread(_ money: Int, over indices: [Int], accounts: [Account], given: inout [Int]) -> Int {
        var left = money
        let gaps = indices.map { shortfall(of: accounts[$0]) }
        left = fill(left, indices: indices, weights: gaps, accounts: accounts, given: &given)
        if left > 0 {
            let amounts = indices.map { index in
                accounts[index].holdings.filter(\.isActive).reduce(0) { $0 + max($1.amount.minorUnits, 0) }
            }
            left = fill(left, indices: indices, weights: amounts, accounts: accounts, given: &given)
        }
        if left > 0 {
            left = fill(left, indices: indices, weights: indices.map { _ in 1 }, accounts: accounts, given: &given)
        }
        return left
    }

    /// 계좌의 적립중 종목이 목표에 모자란 금액의 합.
    static func shortfall(of account: Account) -> Int {
        let total = account.holdings.reduce(0) { $0 + max($1.amount.minorUnits, 0) }
        return account.holdings.filter(\.isActive).reduce(0) { sum, holding in
            guard let bp = holding.targetBP, bp > 0 else { return sum }
            let want = Decimals.roundedInt(Decimal(total) * Decimal(bp) / 10_000, rounding: .bankers)
            return sum + max(want - max(holding.amount.minorUnits, 0), 0)
        }
    }

    /// 무게 비율로 나누되 남은 한도를 넘기지 않는다 — 넘는 계좌는 한도까지만 주고 나머지끼리 다시 나눈다. 남은 돈을 돌려준다.
    private static func fill(_ money: Int, indices: [Int], weights: [Int], accounts: [Account], given: inout [Int]) -> Int {
        var left = money
        func room(_ index: Int) -> Int? { accounts[index].remainingLimit.map { max($0 - given[index], 0) } }
        var open = zip(indices, weights).filter { $0.1 > 0 && (room($0.0) ?? 1) > 0 }
        while left > 0, !open.isEmpty {
            let total = open.reduce(0) { $0 + $1.1 }
            var shares = open.map { SafeMath.share(left, times: $0.1, over: total) }
            // 버림 잔돈은 가장 무거운 곳에.
            if let top = open.indices.max(by: { open[$0].1 < open[$1].1 }) {
                shares[top] += left - shares.reduce(0, +)
            }
            let capped = open.indices.filter { position in room(open[position].0).map { shares[position] > $0 } ?? false }
            if capped.isEmpty {
                for position in open.indices { given[open[position].0] += shares[position] }
                return 0
            }
            for position in capped {
                let index = open[position].0
                let take = room(index) ?? 0
                given[index] += take
                left -= take
            }
            let done = Set(capped.map { open[$0].0 })
            open.removeAll { done.contains($0.0) }
        }
        return left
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
