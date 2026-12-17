import Core
import CoreData
import Foundation

/// **이번 달 적립 제안** (278번) — 관리 객체에서 값을 뽑아 `ContributionPlanner`(Core)에 넘기는 다리.
///
/// 자산 탭의 구성원 아래 한 줄, 그 자세히 보기, 계좌 목표 화면의 `이번 달 적립을 이렇게 나누면` 이 **같은 계산**을 쓴다 —
/// 세 곳의 숫자가 어긋나지 않게.
/// **세제혜택 고려** (279번) — 이번 달 적립을 나누는 방식. 이 기기에만 기억한다(모델 그대로).
/// 켜면 세제혜택 계좌를 채우는 순서대로 먼저, 끄면 계좌를 가리지 않고 모자란 종목부터.
enum ContributionMode {
    static let key = "contributionTaxFirst"
    static func mode(taxFirst: Bool) -> ContributionPlanner.Mode { taxFirst ? .taxFirst : .shortfall }
}

extension Member {
    /// 세제혜택 계좌(IRP · 연금저축 · ISA)가 있나 — 있어야 `세제혜택 고려` 를 고를 일이 있다.
    var hasTaxAdvantagedAccount: Bool {
        sortedAccounts.contains { !$0.isArchived && $0.kind.hasContributionLimit }
    }

    /// 이 사람 몫의 월 적립 — 구성원 궤적 · 1페이지와 같은 함수다(`Plan.memberMonthlyContributionMinor`).
    /// `구성원별로 나눠 넣기` 가 켜져 있으면 적은 값 + 회사 매칭, 아니면 가족 적립을 순자산 비중으로 나눈 몫.
    func monthlyContributionMinor(plan: Plan?, members: [Member]) -> Int {
        guard let plan else { return monthlyContributionMinor + employerMatchMinor }
        let family = Money(minorUnits: members.reduce(0) { $0 + $1.netTotalMinor }, currency: .krw)
        return plan.memberMonthlyContributionMinor(self, familyTotal: family, among: members)
    }

    /// 계좌마다의 몫과 종목별 금액. **적립중 종목만** 돈을 받는다 — 투자자산이 아닌 계좌(보증금 · 부동산 · 받을 돈)와
    /// 대출 · 보관한 계좌는 처음부터 빠진다.
    ///
    /// 세제혜택 계좌는 `진단 기준 → 세제혜택 계좌` 의 채우는 순서와 올해 남은 한도(`연간 한도 − 올해 넣은 돈`)를 함께 넘긴다 (279번).
    /// 다 채운 계좌는 어느 방식에서도 빠지고, 어떤 계좌도 남은 한도보다 많이 받지 않는다.
    func contributionPlan(plan: Plan?, members: [Member], taxFirst: Bool)
        -> (monthly: Money, accounts: [ContributionPlanner.AccountPlan], unallocated: Money, filled: [String]) {
        let monthly = Money(minorUnits: monthlyContributionMinor(plan: plan, members: members), currency: .krw)
        let order = plan?.contributionOrder ?? Diagnostics.defaultContributionOrder
        let year = Calendar.app.component(.year, from: .now)
        func rank(_ kind: AccountKind) -> Int? {
            guard kind.hasContributionLimit else { return nil }
            return order.firstIndex(of: kind) ?? order.count
        }
        let candidates = sortedAccounts
            .filter { !$0.isArchived && !$0.kind.isLiability && $0.kind.countsAsInvestable }
            .map { account in
                ContributionPlanner.Account(
                    id: account.id,
                    name: account.weightLabel,
                    holdings: account.sortedHoldings.map {
                        ContributionPlanner.Holding(label: $0.weightLabel, amount: $0.value,
                                                    targetBP: $0.targetWeightBP,
                                                    isActive: $0.status.receivesContribution)
                    },
                    taxRank: rank(account.kind),
                    remainingLimit: account.kind.hasContributionLimit && account.annualLimitMinor > 0
                        ? max(account.annualLimitMinor - account.contributedMinor(in: year), 0) : nil)
            }
        let result = ContributionPlanner.plan(monthly: monthly, accounts: candidates,
                                              mode: ContributionMode.mode(taxFirst: taxFirst))
        return (monthly, result.accounts, result.unallocated, result.filled)
    }

    /// 자산 탭 한 줄 — `이번 달 적립 50만원 → 전자우 30만 · 금투자 20만 외 1`. 줄 것이 없으면 nil.
    func contributionSummary(plan: Plan?, members: [Member], taxFirst: Bool) -> String? {
        let result = contributionPlan(plan: plan, members: members, taxFirst: taxFirst)
        guard !result.accounts.isEmpty else { return nil }
        // 종목까지 나눈 계좌는 종목으로, 목표가 없는 계좌는 계좌 이름으로 — 큰 금액부터.
        var parts: [(String, Money)] = []
        for account in result.accounts {
            if account.lines.isEmpty {
                parts.append((account.name, account.amount))
            } else {
                parts.append(contentsOf: account.lines.map { ($0.label, $0.amount) })
            }
        }
        parts.sort { $0.1.minorUnits > $1.1.minorUnits }
        let shown = parts.prefix(2).map { "\($0.0) \(Won.abbreviated($0.1))" }.joined(separator: " · ")
        let more = parts.count > 2 ? " 외 \(parts.count - 2)" : ""
        return "이번 달 적립 \(Won.abbreviated(result.monthly, suffix: "원")) → \(shown)\(more)"
    }
}
