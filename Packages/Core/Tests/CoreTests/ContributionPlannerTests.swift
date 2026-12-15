import Foundation
import Testing
@testable import Core

/// 이번 달 적립 나누기 (278번). 기댓값은 파이썬으로 따로 셌다 —
/// 500,000 × 740,000 ÷ 26,370,000 = 14,031.09… → 14,031 · 500,000 × 25,630,000 ÷ 26,370,000 = 485,968.9… → 485,968 (+ 잔돈 1).
@Suite("ContributionPlanner — 적립중 종목끼리 나눈다")
struct ContributionPlannerTests {
    private func won(_ v: Int) -> Money { Money(minorUnits: v, currency: .krw) }
    private func holding(_ label: String, _ amount: Int, _ target: Int?, active: Bool = true) -> ContributionPlanner.Holding {
        .init(label: label, amount: won(amount), targetBP: target, isActive: active)
    }
    private let stockID = UUID()
    private let goldID = UUID()

    private func accounts(goldActive: Bool) -> [ContributionPlanner.Account] {
        [
            .init(id: stockID, name: "일반적립", holdings: [
                holding("로봇주", 4_190_000, 5_000, active: false),   // 동결 — 계좌 전체에는 세고 돈은 안 받는다
                holding("전자우", 740_000, 5_000),
            ]),
            .init(id: goldID, name: "금투자", holdings: [holding("금", 25_630_000, nil, active: goldActive)]),
        ]
    }

    @Test("계좌 몫은 적립중 종목 금액 비율 — 합은 월 적립과 같다(잔돈은 큰 계좌에)")
    func accountShares() {
        let plan = ContributionPlanner.plan(monthly: won(500_000), accounts: accounts(goldActive: true))
        #expect(plan.map(\.name) == ["일반적립", "금투자"])
        #expect(plan[0].amount == won(14_031))
        #expect(plan[1].amount == won(485_969))
        #expect(plan.reduce(0) { $0 + $1.amount.minorUnits } == 500_000)
    }

    @Test("동결 종목에는 넣지 않는다 — 모자란 적립중 종목이 다 받는다")
    func frozenGetsNothing() {
        let plan = ContributionPlanner.plan(monthly: won(500_000), accounts: accounts(goldActive: true))
        #expect(plan[0].lines == [ContributionPlanner.Line(label: "전자우", amount: won(14_031))])
    }

    @Test("목표가 없는 계좌는 계좌 금액만 — 종목으로 나누지 않는다")
    func noTargets() {
        let plan = ContributionPlanner.plan(monthly: won(500_000), accounts: accounts(goldActive: true))
        #expect(plan[1].lines.isEmpty)
        #expect(plan[1].hasTargets == false)
        #expect(plan[0].hasTargets)
    }

    @Test("다른 계좌가 다 동결이면 이 계좌가 전부 받는다 — 엄마 50만원")
    func othersFrozen() {
        let plan = ContributionPlanner.plan(monthly: won(500_000), accounts: accounts(goldActive: false))
        #expect(plan.count == 1)
        #expect(plan[0].amount == won(500_000))
        #expect(plan[0].lines == [ContributionPlanner.Line(label: "전자우", amount: won(500_000))])
    }

    @Test("계좌 안은 모자란 만큼에 비례 — 50/25/25 목표에 100만씩 있고 300만을 넣으면 200 · 50 · 50")
    func proportionalToShortfall() {
        let plan = ContributionPlanner.plan(monthly: won(3_000_000), accounts: [
            .init(id: stockID, name: "위탁", holdings: [
                holding("A", 1_000_000, 5_000), holding("B", 1_000_000, 2_500), holding("C", 1_000_000, 2_500),
            ]),
        ])
        #expect(plan[0].lines.map(\.amount) == [won(2_000_000), won(500_000), won(500_000)])
    }

    @Test("적립중 종목이 다 목표를 넘겼으면 목표 비중대로 넣는다")
    func allOverTarget() {
        let plan = ContributionPlanner.plan(monthly: won(100_000), accounts: [
            .init(id: stockID, name: "위탁", holdings: [
                holding("넘친 종목", 8_500_000, 5_000),
                holding("동결 종목", 1_500_000, 5_000, active: false),
            ]),
        ])
        #expect(plan[0].lines == [ContributionPlanner.Line(label: "넘친 종목", amount: won(100_000))])
    }

    @Test("적립중 종목이 없거나 월 적립이 0 이면 빈 목록")
    func nothingToDo() {
        let frozenOnly = [ContributionPlanner.Account(id: stockID, name: "위탁",
                                                      holdings: [holding("A", 1_000_000, 10_000, active: false)])]
        #expect(ContributionPlanner.plan(monthly: won(500_000), accounts: frozenOnly).isEmpty)
        #expect(ContributionPlanner.plan(monthly: won(0), accounts: accounts(goldActive: true)).isEmpty)
    }

    @Test("상태 — 적립중과 옛 신규만 받는다 · 고르기는 둘")
    func statuses() {
        #expect(HoldingStatus.accumulating.receivesContribution)
        #expect(HoldingStatus.new.receivesContribution)
        #expect(!HoldingStatus.frozen.receivesContribution)
        #expect(!HoldingStatus.closed.receivesContribution)
        #expect(HoldingStatus.choices == [.accumulating, .frozen])
    }
}

/// 세제혜택 고려 (279번). 기댓값은 손과 파이썬으로 따로 셌다 —
/// 모자란 금액 300,000 · 100,000 에 500,000 을 나누면 375,000 · 125,000.
@Suite("ContributionPlanner — 세제혜택 먼저 / 모자란 종목 먼저")
struct ContributionTaxModeTests {
    private func won(_ v: Int) -> Money { Money(minorUnits: v, currency: .krw) }
    private func holding(_ label: String, _ amount: Int, _ target: Int?, active: Bool = true) -> ContributionPlanner.Holding {
        .init(label: label, amount: won(amount), targetBP: target, isActive: active)
    }
    private func account(_ name: String, _ holdings: [ContributionPlanner.Holding],
                         rank: Int? = nil, room: Int? = nil) -> ContributionPlanner.Account {
        .init(id: UUID(), name: name, holdings: holdings, taxRank: rank, remainingLimit: room)
    }
    /// 일반 계좌 — A 가 120만 모자라다(전체 400만 · 목표 반반).
    private var general: ContributionPlanner.Account {
        account("위탁", [holding("A", 1_000_000, 5_000), holding("B", 3_000_000, 5_000)])
    }

    @Test("세제혜택 먼저 — 순서대로 남은 한도까지 채우고 넘긴다")
    func taxFirstFillsInOrder() {
        let result = ContributionPlanner.plan(monthly: won(500_000), accounts: [
            general,
            account("ISA", [holding("I", 1_000_000, 10_000)], rank: 1, room: 1_000_000),
            account("IRP", [holding("P", 1_000_000, 10_000)], rank: 0, room: 200_000),
        ], mode: .taxFirst)
        #expect(result.accounts.map(\.name) == ["ISA", "IRP"])
        #expect(result.accounts.map(\.amount) == [won(300_000), won(200_000)])
        #expect(result.unallocated == won(0))
        #expect(result.accounts.map(\.isTaxAdvantaged) == [true, true])
    }

    @Test("세제혜택 먼저 — 다 채운 계좌는 빠지고, 남는 돈은 일반 계좌의 모자란 종목으로")
    func taxFirstSkipsFilled() {
        let result = ContributionPlanner.plan(monthly: won(500_000), accounts: [
            account("IRP", [holding("P", 1_000_000, 10_000)], rank: 0, room: 0),
            account("ISA", [holding("I", 1_000_000, 10_000)], rank: 1, room: 100_000),
            general,
        ], mode: .taxFirst)
        #expect(result.filled == ["IRP"])
        #expect(result.accounts.map(\.name) == ["ISA", "위탁"])
        #expect(result.accounts.map(\.amount) == [won(100_000), won(400_000)])
        #expect(result.accounts[1].lines == [ContributionPlanner.Line(label: "A", amount: won(400_000))])
    }

    @Test("세제혜택 먼저 — 받을 곳이 없으면 남는 돈으로 알린다")
    func taxFirstLeftover() {
        let result = ContributionPlanner.plan(monthly: won(500_000), accounts: [
            account("ISA", [holding("I", 1_000_000, 10_000)], rank: 0, room: 100_000),
        ], mode: .taxFirst)
        #expect(result.accounts.map(\.amount) == [won(100_000)])
        #expect(result.unallocated == won(400_000))
    }

    @Test("세제혜택 먼저 — 한도를 안 적은 계좌는 한도 없이 받는다 · 적립중 종목이 없으면 건너뛴다")
    func taxFirstNoLimit() {
        let result = ContributionPlanner.plan(monthly: won(500_000), accounts: [
            account("IRP", [holding("P", 1_000_000, 10_000, active: false)], rank: 0, room: 9_000_000),
            account("연금저축", [holding("S", 1_000_000, nil)], rank: 1),
            general,
        ], mode: .taxFirst)
        #expect(result.accounts.map(\.name) == ["연금저축"])
        #expect(result.accounts[0].amount == won(500_000))
    }

    @Test("모자란 종목 먼저 — 계좌 종류를 가리지 않고 모자란 금액 비율로")
    func shortfallAcrossAccounts() {
        let result = ContributionPlanner.plan(monthly: won(500_000), accounts: [
            account("ISA", [holding("A", 700_000, 5_000), holding("B", 1_300_000, 5_000)], rank: 0, room: 5_000_000),
            account("위탁", [holding("C", 400_000, 5_000), holding("D", 600_000, 5_000)]),
        ], mode: .shortfall)
        #expect(result.accounts.map(\.amount) == [won(375_000), won(125_000)])
        #expect(result.accounts[0].lines == [ContributionPlanner.Line(label: "A", amount: won(375_000))])
        #expect(result.accounts[1].lines == [ContributionPlanner.Line(label: "C", amount: won(125_000))])
    }

    @Test("모자란 종목 먼저 — 남은 한도는 넘기지 않고, 다 채운 계좌는 빠진다")
    func shortfallRespectsLimit() {
        let capped = ContributionPlanner.plan(monthly: won(500_000), accounts: [
            account("ISA", [holding("A", 700_000, 5_000), holding("B", 1_300_000, 5_000)], rank: 0, room: 100_000),
            account("위탁", [holding("C", 400_000, 5_000), holding("D", 600_000, 5_000)]),
        ], mode: .shortfall)
        #expect(capped.accounts.map(\.amount) == [won(100_000), won(400_000)])

        let filled = ContributionPlanner.plan(monthly: won(500_000), accounts: [
            account("ISA", [holding("A", 700_000, 5_000), holding("B", 1_300_000, 5_000)], rank: 0, room: 0),
            account("위탁", [holding("C", 400_000, 5_000), holding("D", 600_000, 5_000)]),
        ], mode: .shortfall)
        #expect(filled.accounts.map(\.name) == ["위탁"])
        #expect(filled.accounts[0].amount == won(500_000))
        #expect(filled.filled == ["ISA"])
    }

    @Test("모자란 종목 먼저 — 목표가 없는 계좌는 모자란 곳이 있는 동안 받지 않는다")
    func shortfallSkipsTargetless() {
        let result = ContributionPlanner.plan(monthly: won(500_000), accounts: [
            account("위탁", [holding("로봇주", 4_190_000, 5_000, active: false), holding("전자우", 740_000, 5_000)]),
            account("금투자", [holding("금", 25_630_000, nil)]),
        ], mode: .shortfall)
        #expect(result.accounts.map(\.name) == ["위탁"])
        #expect(result.accounts[0].lines == [ContributionPlanner.Line(label: "전자우", amount: won(500_000))])
    }

    @Test("모자란 종목 먼저 — 모자란 곳이 하나도 없으면 적립중 금액 비율로(278번과 같은 숫자)")
    func shortfallFallsBack() {
        let result = ContributionPlanner.plan(monthly: won(500_000), accounts: [
            account("위탁", [holding("전자우", 740_000, nil)]),
            account("금투자", [holding("금", 25_630_000, nil)]),
        ], mode: .shortfall)
        #expect(result.accounts.map(\.amount) == [won(14_031), won(485_969)])
        #expect(result.unallocated == won(0))
    }

    @Test("월 적립이 0 이면 빈 결과")
    func zeroMonthly() {
        let result = ContributionPlanner.plan(monthly: won(0), accounts: [general], mode: .taxFirst)
        #expect(result.accounts.isEmpty)
        #expect(result.unallocated == won(0))
    }
}

