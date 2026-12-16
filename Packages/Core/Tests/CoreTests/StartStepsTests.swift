import Testing
@testable import Core

@Suite("처음 쓰는 사람의 세 걸음 (285번)")
struct StartStepsTests {
    private func state(members: Int = 0, holdings: Int = 0, contribution: Bool = false, spending: Bool = false,
                       records: Bool = false) -> StartSteps.State {
        StartSteps.state(.init(memberCount: members, holdingCount: holdings, hasContribution: contribution,
                               hasSpending: spending, hasRecords: records))
    }

    @Test("빈 저장소 — 첫 걸음은 구성원")
    func empty() {
        let s = state()
        #expect(s.done.isEmpty)
        #expect(s.next == .member)
        #expect(s.isVisible)
        #expect(!s.isReady)
        #expect(s.progress == "0 / 3")
    }

    @Test("구성원만 — 다음은 계좌 · 종목")
    func memberOnly() {
        let s = state(members: 1)
        #expect(s.done == [.member])
        #expect(s.next == .holding)
        #expect(s.progress == "1 / 3")
    }

    @Test("종목까지 — 다음은 계획")
    func holdings() {
        let s = state(members: 2, holdings: 3)
        #expect(s.done == [.member, .holding])
        #expect(s.next == .plan)
        #expect(s.progress == "2 / 3")
    }

    @Test("계획은 월 적립과 월 생활비 둘 다 있어야 끝난다")
    func planNeedsBoth() {
        #expect(state(members: 1, holdings: 1, contribution: true).next == .plan)
        #expect(state(members: 1, holdings: 1, spending: true).next == .plan)
        let s = state(members: 1, holdings: 1, contribution: true, spending: true)
        #expect(s.next == nil)
        #expect(s.isReady)
        #expect(s.isVisible)
        #expect(s.progress == "3 / 3")
    }

    @Test("순서를 건너뛰어 계획부터 해도 다음 걸음은 앞에서부터")
    func outOfOrder() {
        let s = state(members: 1, contribution: true, spending: true)
        #expect(s.done == [.member, .plan])
        #expect(s.next == .holding)
        #expect(!s.isReady)
    }

    @Test("기록이 하나라도 있으면 카드를 내지 않는다 — 쓰던 집")
    func hiddenWithRecords() {
        #expect(!state(members: 4, holdings: 17, contribution: true, spending: true, records: true).isVisible)
        // 걸음이 남아 있어도 기록이 있으면 처음이 아니다.
        #expect(!state(members: 1, holdings: 1, records: true).isVisible)
    }
}
