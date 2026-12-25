import Foundation
import Testing
@testable import Core

/// **시간 축의 눈금 고르기** (docs/08-feedback.md 290번). 기댓값은 같은 규칙을 파이썬으로 따로 짜서 대조했다
/// (서울 시간대 · 2026-12-26).
@Suite("TimeAxisTicks — 해 · 달 눈금 고르기")
struct TimeAxisTicksTests {

    typealias Tick = TimeAxisTicks.Tick

    /// 시험은 기기 시간대와 상관없이 서울의 달력으로 센다.
    var seoul: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .gmt
        return calendar
    }

    func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        seoul.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    /// 글씨 하나의 폭을 시간으로 — `글씨 폭 ÷ 그림 폭 × 기간`.
    func labelSpan(_ label: Double, width: Double, from first: Date, to last: Date) -> TimeInterval {
        label / width * last.timeIntervalSince(first)
    }

    func years(_ ticks: [Tick]) -> [Int] { ticks.map { seoul.component(.year, from: $0.date) } }

    // MARK: 간격

    @Test("한 칸이 글씨와 틈보다 넓어지는 가장 촘촘한 간격을 고른다")
    func stride() {
        let yearly = [1, 2, 5, 10, 20]
        // 9.2년을 300pt 에 — 한 해가 32.6pt 라 40pt 를 못 채운다 → 2년.
        #expect(TimeAxisTicks.stride(units: 9.2, width: 300, minSpacing: 40, candidates: yearly) == 2)
        // 크게 보기(340pt · 틈을 덜 준다) — 한 해 36.96pt ≥ 35 → 해마다.
        #expect(TimeAxisTicks.stride(units: 9.2, width: 340, minSpacing: 35, candidates: yearly) == 1)
        #expect(TimeAxisTicks.stride(units: 27.2, width: 300, minSpacing: 40, candidates: yearly) == 5)
        #expect(TimeAxisTicks.stride(units: 54, width: 300, minSpacing: 40, candidates: yearly) == 10)
        // 어느 간격도 안 되면 가장 성긴 것.
        #expect(TimeAxisTicks.stride(units: 200, width: 300, minSpacing: 40, candidates: yearly) == 20)

        let monthly = [1, 2, 3, 6]
        // 두 해(24달)를 300pt 에 — 두 달 25pt < 28, 석 달 37.5pt → 석 달.
        #expect(TimeAxisTicks.stride(units: 24, width: 300, minSpacing: 28, candidates: monthly) == 3)
        // 여섯 달로 좁혀 보면 달마다.
        #expect(TimeAxisTicks.stride(units: 6, width: 340, minSpacing: 40, candidates: monthly) == 1)
    }

    @Test("망가진 값이면 가장 성긴 간격 — 눈금이 쏟아지지 않게")
    func strideIgnoresBrokenInput() {
        #expect(TimeAxisTicks.stride(units: 0, width: 300, minSpacing: 40, candidates: [1, 2, 5]) == 5)
        #expect(TimeAxisTicks.stride(units: 9, width: .nan, minSpacing: 40, candidates: [1, 2, 5]) == 5)
        #expect(TimeAxisTicks.stride(units: .infinity, width: 300, minSpacing: 40, candidates: [1, 2, 5]) == 5)
        #expect(TimeAxisTicks.stride(units: 9, width: 300, minSpacing: 40, candidates: []) == 1)
    }

    @Test("두 해 남짓 안이면 달 눈금")
    func prefersMonths() {
        #expect(TimeAxisTicks.prefersMonths(from: day(2025, 12, 27), to: day(2027, 12, 26)))
        #expect(!TimeAxisTicks.prefersMonths(from: day(2025, 12, 27), to: day(2028, 2, 1)))
        #expect(!TimeAxisTicks.prefersMonths(from: day(2026, 1, 1), to: day(2026, 1, 1)))
    }

    // MARK: 해 눈금

    @Test("5년 보기 · 기록이 오래된 집 — 2년마다 (예전에는 양 끝 해뿐이었다)")
    func oldRecordsFiveYearCard() {
        let first = day(2022, 10, 1), last = day(2031, 12, 26)
        let ticks = TimeAxisTicks.yearTicks(from: first, to: last, step: 2,
                                        labelSpan: labelSpan(20, width: 300, from: first, to: last),
                                        calendar: seoul)
        #expect(years(ticks) == [2022, 2024, 2026, 2028, 2030, 2031])
        #expect(ticks.first == Tick(date: first, kind: .start))
        #expect(ticks.last == Tick(date: last, kind: .end))
        #expect(ticks.dropFirst().dropLast().allSatisfy { $0.kind == .inner })
    }

    @Test("같은 기간을 해마다 — 첫 글씨와 포개지는 2023 은 빼고, 끝 해는 1월 1일 자리에")
    func oldRecordsFiveYearLarge() {
        let first = day(2022, 10, 1), last = day(2031, 12, 26)
        let ticks = TimeAxisTicks.yearTicks(from: first, to: last, step: 1,
                                        labelSpan: labelSpan(26, width: 340, from: first, to: last),
                                        calendar: seoul)
        #expect(years(ticks) == [2022, 2024, 2025, 2026, 2027, 2028, 2029, 2030, 2031])
        // 끝 해가 제자리에 섰으니 끝 점에는 또 적지 않는다.
        #expect(ticks.last == Tick(date: day(2031, 1, 1), kind: .inner))
    }

    @Test("5년 간격이어도 안쪽 눈금이 남는다 — 290번에서 사라졌던 2025 · 2030")
    func fiveYearStepKeepsInnerTicks() {
        let first = day(2022, 10, 1), last = day(2031, 12, 26)
        let ticks = TimeAxisTicks.yearTicks(from: first, to: last, step: 5,
                                        labelSpan: labelSpan(20, width: 300, from: first, to: last),
                                        calendar: seoul)
        #expect(years(ticks) == [2022, 2025, 2030, 2031])
        #expect(ticks.last?.kind == .end)
    }

    @Test("올해 시작한 집의 5년 보기 — 해마다, 첫 글씨에 붙는 2027 은 뺀다")
    func newRecordsFiveYear() {
        let first = day(2026, 9, 5), last = day(2031, 12, 26)
        let ticks = TimeAxisTicks.yearTicks(from: first, to: last, step: 1,
                                        labelSpan: labelSpan(20, width: 300, from: first, to: last),
                                        calendar: seoul)
        #expect(years(ticks) == [2026, 2028, 2029, 2030, 2031])
        #expect(ticks.last == Tick(date: day(2031, 1, 1), kind: .inner))
    }

    @Test("은퇴까지 — 5년마다, 끝 해는 끝 점에")
    func untilRetirement() {
        let first = day(2026, 9, 5), last = day(2049, 12, 31)
        let ticks = TimeAxisTicks.yearTicks(from: first, to: last, step: 5,
                                        labelSpan: labelSpan(20, width: 300, from: first, to: last),
                                        calendar: seoul)
        #expect(years(ticks) == [2026, 2030, 2035, 2040, 2045, 2049])
        #expect(ticks.last == Tick(date: last, kind: .end))
    }

    @Test("끝 글씨와 포개지는 안쪽 눈금은 뺀다 — 서로 마주 보고 뻗으니 글씨 둘과 틈")
    func innerTickTooCloseToTheEndLabel() {
        // 2030-01-01 은 끝에서 545일 — 글씨 하나가 212.9일이라 둘과 틈(553.6일)에 못 미친다.
        let first = day(2022, 10, 1), last = day(2031, 6, 30)
        let ticks = TimeAxisTicks.yearTicks(from: first, to: last, step: 2,
                                        labelSpan: labelSpan(20, width: 300, from: first, to: last),
                                        calendar: seoul)
        #expect(years(ticks) == [2022, 2024, 2026, 2028, 2031])
        #expect(ticks.last == Tick(date: last, kind: .end))
    }

    @Test("끝 해의 1월 1일 뒤에 글씨 하나 들어갈 자리가 없으면 끝 점에 적는다")
    func endYearTooCloseToTheEdge() {
        let first = day(2026, 9, 5), last = day(2031, 1, 20)
        let ticks = TimeAxisTicks.yearTicks(from: first, to: last, step: 1,
                                        labelSpan: 109.6 * 86_400, calendar: seoul)
        #expect(years(ticks) == [2026, 2028, 2029, 2030, 2031])
        #expect(ticks.last == Tick(date: last, kind: .end))
    }

    @Test("한 해 안이면 첫 점뿐 · 거꾸로 된 구간은 눈금이 없다")
    func degenerateYearSpans() {
        let within = TimeAxisTicks.yearTicks(from: day(2026, 3, 1), to: day(2026, 11, 1), step: 1,
                                         labelSpan: 30 * 86_400, calendar: seoul)
        #expect(within == [Tick(date: day(2026, 3, 1), kind: .start)])
        #expect(TimeAxisTicks.yearTicks(from: day(2027, 1, 1), to: day(2026, 1, 1), step: 1,
                                    labelSpan: 0, calendar: seoul).isEmpty)
    }

    // MARK: 달 눈금

    @Test("1년 보기 — 석 달마다 1 · 4 · 7 · 10월")
    func oneYearQuarters() {
        let first = day(2025, 12, 27), last = day(2027, 12, 26)
        let ticks = TimeAxisTicks.monthTicks(from: first, to: last, step: 3,
                                         trailingGap: labelSpan(20, width: 300, from: first, to: last),
                                         wideTrailingGap: labelSpan(33, width: 300, from: first, to: last),
                                         calendar: seoul)
        #expect(ticks == [day(2026, 1, 1), day(2026, 4, 1), day(2026, 7, 1), day(2026, 10, 1),
                          day(2027, 1, 1), day(2027, 4, 1), day(2027, 7, 1), day(2027, 10, 1)])
    }

    @Test("여섯 달로 좁혀 보면 달마다 — 끝에서 26일 남은 3월도 글씨가 들어간다")
    func zoomedMonths() {
        let first = day(2026, 9, 26), last = day(2027, 3, 27)
        let monthly = TimeAxisTicks.monthTicks(from: first, to: last, step: 1,
                                           trailingGap: 13 * 86_400, wideTrailingGap: 30 * 86_400,
                                           calendar: seoul)
        #expect(monthly == [day(2026, 10, 1), day(2026, 11, 1), day(2026, 12, 1),
                            day(2027, 1, 1), day(2027, 2, 1), day(2027, 3, 1)])
        // 두 달 간격은 1월에서 센다 — 1 · 3 · 5 · 7 · 9 · 11월.
        let everyOther = TimeAxisTicks.monthTicks(from: first, to: last, step: 2,
                                              trailingGap: 0, wideTrailingGap: 0, calendar: seoul)
        #expect(everyOther == [day(2026, 11, 1), day(2027, 1, 1), day(2027, 3, 1)])
    }

    @Test("해를 함께 적는 긴 글씨(1월 · 첫 눈금)는 끝에서 자리를 더 본다")
    func wideLabelsNeedMoreRoom() {
        // 2027-01-01 은 끝에서 19일 — 짧은 글씨 자리(15일)는 되지만 긴 글씨 자리(25일)는 안 된다.
        let first = day(2026, 2, 10), last = day(2027, 1, 20)
        let dropped = TimeAxisTicks.monthTicks(from: first, to: last, step: 2,
                                           trailingGap: 15 * 86_400, wideTrailingGap: 25 * 86_400,
                                           calendar: seoul)
        #expect(dropped == [day(2026, 3, 1), day(2026, 5, 1), day(2026, 7, 1), day(2026, 9, 1), day(2026, 11, 1)])
        let kept = TimeAxisTicks.monthTicks(from: first, to: last, step: 2,
                                        trailingGap: 15 * 86_400, wideTrailingGap: 19 * 86_400,
                                        calendar: seoul)
        #expect(kept.last == day(2027, 1, 1))
        // 눈금이 하나뿐이면 그것이 첫 눈금이라 해를 함께 적는다 — 긴 글씨 자리를 본다.
        let alone = TimeAxisTicks.monthTicks(from: day(2026, 11, 20), to: day(2026, 12, 20), step: 1,
                                         trailingGap: 5 * 86_400, wideTrailingGap: 25 * 86_400,
                                         calendar: seoul)
        #expect(alone.isEmpty)
    }
}
