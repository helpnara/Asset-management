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

    @Test("기록이 없으면 빈 목록")
    func empty() {
        #expect(PeriodBars.months(from: day(2026, 1, 1), to: day(2027, 1, 1), points: [],
                                  monthlyContribution: won(0), calendar: calendar).isEmpty)
    }
}
