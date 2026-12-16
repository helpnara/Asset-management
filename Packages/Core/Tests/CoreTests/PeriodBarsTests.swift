import Foundation
import Testing
@testable import Core

/// 회고의 달별 막대 (276번). 기댓값은 파이썬 `Decimal` 로 따로 셌다 — 3,000,000 × 35 ÷ 30.4375 = 3,449,691.99… → 3,449,692.
@Suite("PeriodBars — 월 · 연 단위로 묶어 보기")
struct PeriodBarsTests {
    private let calendar = Calendar.app
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }
    private func won(_ v: Int) -> Money { Money(minorUnits: v, currency: .krw) }

    private var bars: [MonthBar] {
        PeriodBars.months(
            from: day(2026, 1, 1), to: day(2027, 1, 1),
            points: [
                WeeklyValue(date: day(2026, 10, 31), value: won(104_000_000)),   // 순서를 섞어도 된다
                WeeklyValue(date: day(2026, 9, 26), value: won(100_000_000)),
                WeeklyValue(date: day(2026, 10, 3), value: won(101_000_000)),
                WeeklyValue(date: day(2026, 10, 10), value: won(99_000_000)),
            ],
            monthlyContribution: won(3_000_000),
            lumps: [DatedAmount(date: day(2026, 10, 15), amount: won(1_000_000))],
            calendar: calendar)
    }

    @Test("기록이 있는 달만 막대가 된다 — 9월 · 10월")
    func onlyRecordedMonths() {
        #expect(bars.map(\.monthStart) == [day(2026, 9, 1), day(2026, 10, 1)])
    }

    @Test("첫 달은 앞 기록이 없어 증감을 나누지 않는다")
    func firstMonthHasNoAttribution() {
        let sept = bars[0]
        #expect(sept.attribution == nil)
        #expect(sept.endValue == won(100_000_000))
        #expect(sept.low == sept.high)
        #expect(sept.weeks == 1)
    }

    @Test("10월 — 증감 400만 = 넣은 돈(월 적립 35일치 + 목돈) + 자란 돈, 최저 · 최고")
    func octoberSplit() {
        let oct = bars[1]
        #expect(oct.endValue == won(104_000_000))
        #expect(oct.attribution?.change == won(4_000_000))
        #expect(oct.attribution?.contributed == won(4_449_692))
        #expect(oct.attribution?.gained == won(-449_692))
        #expect(oct.low == won(99_000_000))
        #expect(oct.high == won(104_000_000))
        #expect(oct.weeks == 3)
    }

    /// 기댓값은 파이썬 `Decimal` 로 따로 셌다 — 9월: 3,000,000 × 21 ÷ 30.4375 = 2,069,815.19… → 2,069,815, 목돈 50만을 더해
    /// 2,569,815. 10월: 35일치 3,449,692.
    private var firstMonthBars: [MonthBar] {
        PeriodBars.months(
            from: day(2026, 1, 1), to: day(2027, 1, 1),
            points: [
                WeeklyValue(date: day(2026, 9, 5), value: won(100_000_000)),
                WeeklyValue(date: day(2026, 9, 26), value: won(103_000_000)),
                WeeklyValue(date: day(2026, 10, 31), value: won(104_000_000)),
            ],
            monthlyContribution: won(3_000_000),
            lumps: [DatedAmount(date: day(2026, 9, 5), amount: won(200_000)),     // 기준일 당일 — 이미 그 값에 들어 있다
                    DatedAmount(date: day(2026, 9, 10), amount: won(500_000))],
            calendar: calendar)
    }

    @Test("첫 달에 둘 이상 적혔으면 그 달의 첫 기록부터 잰다 (283번) — 21일치 적립 + 목돈")
    func firstMonthMeasuresFromItsFirstRecord() {
        let sept = firstMonthBars[0]
        #expect(sept.monthStart == day(2026, 9, 1))
        #expect(sept.attribution?.change == won(3_000_000))
        #expect(sept.attribution?.contributed == won(2_569_815))
        #expect(sept.attribution?.gained == won(430_185))
        #expect(sept.weeks == 2)
    }

    @Test("달 막대의 증감을 더하면 첫 기록부터 마지막 기록까지의 증감이다")
    func monthlyChangesAddUp() {
        let bars = firstMonthBars
        #expect(bars.count == 2)
        #expect(bars[1].attribution?.change == won(1_000_000))
        #expect(bars[1].attribution?.contributed == won(3_449_692))
        #expect(bars[1].attribution?.gained == won(-2_449_692))
        let total = bars.reduce(0) { $0 + ($1.attribution?.change.minorUnits ?? 0) }
        #expect(total == 104_000_000 - 100_000_000)
    }

    @Test("기록이 없으면 빈 목록")
    func empty() {
        #expect(PeriodBars.months(from: day(2026, 1, 1), to: day(2027, 1, 1), points: [],
                                  monthlyContribution: won(0), calendar: calendar).isEmpty)
    }
}
