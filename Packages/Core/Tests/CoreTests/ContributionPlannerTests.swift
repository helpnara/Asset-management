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
