import Foundation
import Testing
@testable import Core

/// 한 해 결산 · 새해 계획의 셈 (283번). 날짜의 요일과 시각, 금액 기댓값은 파이썬(`datetime` · `Decimal`,
/// 은행가 반올림)으로 따로 셌다 — 2026-12-26 · 2027-12-25 · 2028-01-01 은 모두 토요일이다.
@Suite("YearEnd — 결산을 올리는 때 · 새해 월 적립 · 가장 자란 달")
struct YearEndTests {
    private var seoul: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }
    private func at(_ y: Int, _ m: Int, _ d: Int, hour: Int = 0) -> Date {
        seoul.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }
    private func won(_ v: Int) -> Money { Money(minorUnits: v, currency: .krw) }

    // MARK: 그해의 마지막 점검 주

    @Test("2026년의 마지막 점검 주는 12월 26일(토)의 주다 — 그 앞 주 · 새해 첫 주는 아니다")
    func closingWeekOf2026() {
        #expect(YearEnd.isClosingWeek(at(2026, 12, 26)))
        #expect(YearEnd.closedYear(byWeek: at(2026, 12, 26)) == 2026)
        #expect(!YearEnd.isClosingWeek(at(2026, 12, 19)))
        #expect(YearEnd.closedYear(byWeek: at(2026, 12, 19)) == nil)
        #expect(!YearEnd.isClosingWeek(at(2027, 1, 2)))
    }

    @Test("12월 31일이 토요일인 해(2022) — 그 주가 마지막이다")
    func closingWeekWhenYearEndsOnSaturday() {
        #expect(YearEnd.closedYear(byWeek: at(2022, 12, 31)) == 2022)
        #expect(!YearEnd.isClosingWeek(at(2022, 12, 24)))
    }

    /// 토요일 자정을 +09 · +01 · −10 · +13 시간대에서 잰 시각. 기기 달력으로 그대로 읽으면 유럽 기기에서
    /// 한국의 2028-01-01(토) 기준일이 2027-12-31 오후가 되어 해가 갈린다.
    @Test("1월 1일이 토요일인 해(2028) — 어느 시간대에서 적었어도 2027년의 마지막 주는 12월 25일이다")
    func closingWeekAcrossTimeZones() {
        let dec25: [TimeInterval] = [1_829_660_400, 1_829_689_200, 1_829_728_800, 1_829_646_000]
        let jan1: [TimeInterval] = [1_830_265_200, 1_830_294_000, 1_830_333_600, 1_830_250_800]
        for stamp in dec25 {
            #expect(YearEnd.closedYear(byWeek: Date(timeIntervalSince1970: stamp)) == 2027)
        }
        for stamp in jan1 {
            #expect(YearEnd.closedYear(byWeek: Date(timeIntervalSince1970: stamp)) == nil)
            #expect(YearEnd.year(ofAnchor: Date(timeIntervalSince1970: stamp)) == 2028)
        }
        // 2026-12-26(토) 도 네 시간대 모두 2026년의 마지막 주.
        for stamp: TimeInterval in [1_798_210_800, 1_798_239_600, 1_798_279_200, 1_798_196_400] {
            #expect(YearEnd.closedYear(byWeek: Date(timeIntervalSince1970: stamp)) == 2026)
        }
    }

    // MARK: 지금 닫을 해

    @Test("12월 — 그해 마지막 점검을 끝내기 전에는 없고, 끝내면 그해")
    func decemberOpensAfterLastReview() {
        let before = [at(2026, 12, 12), at(2026, 12, 19)]
        #expect(YearEnd.closingYear(asOf: at(2026, 12, 20, hour: 12), completedAnchors: before, calendar: seoul) == nil)
        // 마지막 주가 왔어도 아직 안 끝냈으면 없다.
        #expect(YearEnd.closingYear(asOf: at(2026, 12, 27, hour: 10), completedAnchors: before, calendar: seoul) == nil)
        let after = before + [at(2026, 12, 26)]
        #expect(YearEnd.closingYear(asOf: at(2026, 12, 27, hour: 10), completedAnchors: after, calendar: seoul) == 2026)
        #expect(YearEnd.closingYear(asOf: at(2026, 12, 31, hour: 23), completedAnchors: after, calendar: seoul) == 2026)
    }

    @Test("1월은 한 달 내내 지난해 — 마지막 점검을 걸렀어도. 2월 1일에 닫힌다")
    func januaryIsLastYear() {
        #expect(YearEnd.closingYear(asOf: at(2027, 1, 1, hour: 9), completedAnchors: [], calendar: seoul) == 2026)
        #expect(YearEnd.closingYear(asOf: at(2027, 1, 31, hour: 23), completedAnchors: [at(2026, 12, 26)],
                                    calendar: seoul) == 2026)
        #expect(YearEnd.closingYear(asOf: at(2027, 2, 1), completedAnchors: [at(2026, 12, 26)],
                                    calendar: seoul) == nil)
    }

    @Test("그 밖의 달에는 없다 · 지난해의 마지막 주는 올해 것으로 치지 않는다")
    func otherMonthsAndOtherYears() {
        let done = [at(2026, 12, 26), at(2027, 12, 18)]
        #expect(YearEnd.closingYear(asOf: at(2026, 11, 30, hour: 12), completedAnchors: done, calendar: seoul) == nil)
        #expect(YearEnd.closingYear(asOf: at(2027, 6, 15), completedAnchors: done, calendar: seoul) == nil)
        // 2027년 12월 — 2026년의 마지막 주를 끝낸 것으로는 열리지 않는다.
        #expect(YearEnd.closingYear(asOf: at(2027, 12, 26, hour: 10), completedAnchors: done, calendar: seoul) == nil)
        #expect(YearEnd.closingYear(asOf: at(2027, 12, 26, hour: 10), completedAnchors: done + [at(2027, 12, 25)],
                                    calendar: seoul) == 2027)
    }

    // MARK: 새해 월 적립

    @Test("412만 × 1.03 = 424.36만 → 424만")
    func raisesToTheNearestTenThousand() {
        #expect(YearEnd.raisedContribution(won(4_120_000), growth: Ratio(basisPoints: 300)) == won(4_240_000))
        #expect(YearEnd.raisedContribution(won(1_000_000), growth: Ratio(basisPoints: 1_000)) == won(1_100_000))
        // 3,333,333 × 1.025 = 3,416,666.3… → 341.67만 → 342만
        #expect(YearEnd.raisedContribution(won(3_333_333), growth: Ratio(basisPoints: 250)) == won(3_420_000))
    }

    @Test("딱 절반은 짝수 쪽으로 — 262.5만 → 262만, 367.5만 → 368만 (은행가 반올림)")
    func bankersRounding() {
        #expect(YearEnd.raisedContribution(won(2_500_000), growth: Ratio(basisPoints: 500)) == won(2_620_000))
        #expect(YearEnd.raisedContribution(won(3_500_000), growth: Ratio(basisPoints: 500)) == won(3_680_000))
        // 5만 × 1.10 = 5.5만 → 6만, 15만 × 1.10 = 16.5만 → 16만
        #expect(YearEnd.raisedContribution(won(50_000), growth: Ratio(basisPoints: 1_000)) == won(60_000))
        #expect(YearEnd.raisedContribution(won(150_000), growth: Ratio(basisPoints: 1_000)) == won(160_000))
    }

    @Test("올릴 것이 없으면 nil — 증가율 0 · 적립 0 · 만원 단위로 맞추니 그대로")
    func nothingToRaise() {
        #expect(YearEnd.raisedContribution(won(4_120_000), growth: .zero) == nil)
        #expect(YearEnd.raisedContribution(won(0), growth: Ratio(basisPoints: 300)) == nil)
        // 10만 × 1.03 = 10.3만 → 10만 — 지금과 같다.
        #expect(YearEnd.raisedContribution(won(100_000), growth: Ratio(basisPoints: 300)) == nil)
        #expect(YearEnd.raisedContribution(won(4_120_000), growth: Ratio(basisPoints: -300)) == nil)
    }

    // MARK: 가장 많이 자란 달 · 줄어든 달

    private func bar(_ month: Int, gained: Int?) -> MonthBar {
        MonthBar(monthStart: at(2026, month, 1), endValue: won(100_000_000),
                 attribution: gained.map {
                     ChangeAttribution(change: won($0 + 1_000_000), contributed: won(1_000_000), gained: won($0))
                 },
                 low: won(100_000_000), high: won(100_000_000), weeks: 4, lumpSum: won(0))
    }

    @Test("자란 돈이 가장 큰 달과 가장 많이 줄어든 달 — 값이 같으면 앞선 달")
    func picksBestAndWorst() {
        let bars = [bar(11, gained: 900_000), bar(9, gained: 900_000), bar(10, gained: -400_000),
                    bar(12, gained: -400_000), bar(8, gained: nil)]
        let picked = YearEnd.extremes(of: bars)
        #expect(picked.best?.monthStart == at(2026, 9, 1))
        #expect(picked.worst?.monthStart == at(2026, 10, 1))
    }

    @Test("줄어든 달이 없으면 worst 가 없고, 자란 달이 없으면 best 가 없다")
    func oneSided() {
        let up = YearEnd.extremes(of: [bar(9, gained: 100), bar(10, gained: 300), bar(11, gained: 0)])
        #expect(up.best?.monthStart == at(2026, 10, 1))
        #expect(up.worst == nil)
        let down = YearEnd.extremes(of: [bar(9, gained: -100), bar(10, gained: -300)])
        #expect(down.best == nil)
        #expect(down.worst?.monthStart == at(2026, 10, 1))
    }

    @Test("잴 수 있는 달이 하나뿐이면 견줄 것이 없다")
    func needsTwoMeasuredMonths() {
        let picked = YearEnd.extremes(of: [bar(9, gained: nil), bar(10, gained: 500_000)])
        #expect(picked.best == nil)
        #expect(picked.worst == nil)
        #expect(YearEnd.extremes(of: []).best == nil)
    }
}

/// 기간의 증감을 재는 두 끝 (283번) — 앞 기록이 없는 첫 달 · 첫 해는 기간 안의 첫 기록에서 잰다.
@Suite("PeriodEnds — 첫 달 · 첫 해는 첫 기록부터")
struct PeriodEndsTests {
    private let calendar = Calendar.app
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }
    private func ends(_ days: [Date]) -> PeriodEnds.Ends<Date> {
        PeriodEnds.find(in: days, from: day(2026, 1, 1), to: day(2027, 1, 1)) { $0 }
    }

    @Test("앞 기록이 있으면 그것이 기준이다 — 순서가 섞여 있어도")
    func usesTheRecordBefore() {
        let found = ends([day(2026, 3, 7), day(2025, 12, 27), day(2026, 12, 26), day(2025, 12, 20)])
        #expect(found.base == day(2025, 12, 27))
        #expect(found.last == day(2026, 12, 26))
        #expect(!found.startsInside)
    }

    @Test("앞 기록이 없고 둘 이상 적혔으면 기간 안의 첫 기록이 기준이다")
    func fallsBackToTheFirstInside() {
        let found = ends([day(2026, 10, 31), day(2026, 9, 5), day(2026, 12, 26)])
        #expect(found.base == day(2026, 9, 5))
        #expect(found.last == day(2026, 12, 26))
        #expect(found.startsInside)
    }

    @Test("하나뿐이면 견줄 것이 없다")
    func singleRecordHasNoBase() {
        let found = ends([day(2026, 9, 5)])
        #expect(found.base == nil)
        #expect(found.last == day(2026, 9, 5))
        #expect(!found.startsInside)
    }

    @Test("기간 안에 기록이 없으면 마지막이 없다 · 빈 목록")
    func nothingInside() {
        let found = ends([day(2025, 12, 27)])
        #expect(found.base == day(2025, 12, 27))
        #expect(found.last == nil)
        let empty = ends([])
        #expect(empty.base == nil)
        #expect(empty.last == nil)
        #expect(!empty.startsInside)
    }

    @Test("시작일은 기간 안, 끝일은 기간 밖")
    func boundaries() {
        let found = ends([day(2026, 1, 1), day(2026, 6, 6), day(2027, 1, 1)])
        #expect(found.base == day(2026, 1, 1))
        #expect(found.last == day(2026, 6, 6))
        #expect(found.startsInside)
    }
}
