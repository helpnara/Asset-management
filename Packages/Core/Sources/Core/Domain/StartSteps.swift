import Foundation

/// **처음 쓰는 사람의 세 걸음** (285번 · K20).
///
/// 환영 화면을 지나면 빈 현황판이었다 — `구성원 추가하기` 단추 하나가 있었고, 구성원을 넣은 뒤로는
/// 계좌 · 종목 · 계획을 어디서 넣는지 화면이 말해 주지 않았다. 세 걸음을 한 장에 세우고 끝난 것을 지운다.
///
/// 새로 적는 값은 없다. 끝났는지는 **이미 있는 것**으로 본다 — 구성원 수 · 종목 수 · 계획의 월 적립과 월 생활비.
/// 첫 점검(또는 지난 기록)이 하나라도 있으면 "처음" 이 아니다 — 카드를 내지 않는다. 그래서 쓰던 집에는 안 뜬다.
public enum StartSteps {
    public enum Step: Int, CaseIterable, Sendable, Hashable {
        /// 구성원 — 한 명이면 된다.
        case member
        /// 계좌와 종목 — 종목이 하나라도 있으면 된다(종목은 계좌 안에만 있다).
        case holding
        /// 계획 — 월 적립과 은퇴 뒤 월 생활비. 은퇴 나이는 구성원을 만들 때 이미 들어간다.
        case plan
    }

    public struct Input: Sendable, Hashable {
        public var memberCount: Int
        public var holdingCount: Int
        /// 월 적립이 0 보다 큰가 — 구성원별로 적는 집이면 그 합.
        public var hasContribution: Bool
        /// 은퇴 뒤 월 생활비가 0 보다 큰가 — 목표 금액이 여기서 나온다.
        public var hasSpending: Bool
        /// 끝낸 점검이나 지난 기록이 하나라도 있는가.
        public var hasRecords: Bool

        public init(memberCount: Int, holdingCount: Int, hasContribution: Bool, hasSpending: Bool, hasRecords: Bool) {
            self.memberCount = memberCount
            self.holdingCount = holdingCount
            self.hasContribution = hasContribution
            self.hasSpending = hasSpending
            self.hasRecords = hasRecords
        }
    }

    public struct State: Sendable, Hashable {
        /// 끝난 걸음.
        public var done: Set<Step>
        /// 다음에 할 걸음 — 순서대로 첫 안 끝난 것. 셋 다 끝났으면 nil.
        public var next: Step?
        /// 카드를 내는가 — 기록이 하나도 없을 때만.
        public var isVisible: Bool

        /// 셋 다 끝나 첫 점검만 남았다.
        public var isReady: Bool { next == nil }
        /// `2 / 3`
        public var progress: String { "\(done.count) / \(Step.allCases.count)" }
    }

    public static func state(_ input: Input) -> State {
        var done: Set<Step> = []
        if input.memberCount > 0 { done.insert(.member) }
        if input.holdingCount > 0 { done.insert(.holding) }
        if input.hasContribution && input.hasSpending { done.insert(.plan) }
        let next = Step.allCases.first { !done.contains($0) }
        return State(done: done, next: next, isVisible: !input.hasRecords)
    }
}
