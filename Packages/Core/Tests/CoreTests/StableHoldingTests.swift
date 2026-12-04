import Foundation
import Testing
@testable import Core

@Suite("StableHolding — 오래 안 바뀐 매주 종목 (237번)")
struct StableHoldingTests {

    @Test("끝에서부터 같은 값이 몇 주째인가")
    func unchangedWeeks() {
        #expect(StableHolding.unchangedWeeks([]) == 0)
        #expect(StableHolding.unchangedWeeks([5]) == 1)
        #expect(StableHolding.unchangedWeeks([1, 2, 2, 2]) == 3)
        #expect(StableHolding.unchangedWeeks([3, 3, 1]) == 1)
    }

    @Test("10주 연달아 같고 지금도 그대로일 때만 묻는다")
    func suggestsMonthly() {
        let ten = Array(repeating: 1_000_000, count: 10)
        #expect(StableHolding.suggestsMonthly(ten, current: 1_000_000))
        // 9주뿐이면 아직
        #expect(!StableHolding.suggestsMonthly(Array(ten.dropFirst()), current: 1_000_000))
        // 이번 주에 바뀌었으면 묻지 않는다
        #expect(!StableHolding.suggestsMonthly(ten, current: 1_000_001))
        // 중간에 한 번 바뀌었으면 묻지 않는다
        var changed = ten
        changed[4] = 999_000
        #expect(!StableHolding.suggestsMonthly(changed, current: 1_000_000))
    }
}
