import Foundation
import Testing
@testable import Core

/// **적립 금액 이력** (288번) — 저장 꼴 · 적는 규칙 · 계획선이 읽는 꼴. 기댓값은 손으로 셌다.
@Suite("ContributionSteps — 적립 금액을 고친 날")
struct ContributionStepsTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func step(_ date: Date, _ amount: Int) -> ContributionStep {
        ContributionStep(date: date, monthly: Money(amount, currency: .krw))
    }

    private func won(_ amount: Int) -> Money { Money(amount, currency: .krw) }

    @Test("적은 것을 그대로 읽는다 — 날짜 순으로, 못 읽는 토막은 건너뛴다")
    func roundTrip() {
        let steps = [step(day(2026, 9, 19), 4_120_000), step(day(2027, 1, 5), 4_240_000)]
        let raw = ContributionSteps.encode(steps, calendar: calendar)
        #expect(raw == "2026-09-19=4120000;2027-01-05=4240000")
        #expect(ContributionSteps.parse(raw, calendar: calendar) == steps)
        #expect(ContributionSteps.parse("", calendar: calendar).isEmpty)
        // 순서가 뒤집혀 있어도 · 쓰레기가 끼어 있어도
        #expect(ContributionSteps.parse("2027-01-05=4240000;엉터리;2026-09-19=4120000;2026-13=1;=5;2026-10-01=-3",
                                        calendar: calendar) == steps)
    }

    @Test("처음 적을 때는 기준 날짜로 — 이 금액은 처음부터라는 뜻이다")
    func firstRecordUsesTheBaseline() {
        let seeded = ContributionSteps.recording([], monthly: won(4_120_000), on: day(2026, 12, 18),
                                                 baseline: day(2026, 9, 1), calendar: calendar)
        #expect(seeded == [step(day(2026, 9, 1), 4_120_000)])
        // 기준 날짜가 오늘보다 뒤일 수는 없다 — 오늘로 당긴다.
        let clamped = ContributionSteps.recording([], monthly: won(4_120_000), on: day(2026, 12, 18),
                                                  baseline: day(2027, 3, 1), calendar: calendar)
        #expect(clamped == [step(day(2026, 12, 18), 4_120_000)])
    }

    @Test("금액이 같으면 그대로, 다르면 오늘 날짜로 한 줄")
    func appendsOnChange() {
        let base = [step(day(2026, 9, 1), 4_120_000)]
        #expect(ContributionSteps.recording(base, monthly: won(4_120_000), on: day(2027, 1, 5),
                                            baseline: day(2026, 9, 1), calendar: calendar) == base)
        #expect(ContributionSteps.recording(base, monthly: won(4_240_000), on: day(2027, 1, 5),
                                            baseline: day(2026, 9, 1), calendar: calendar)
            == base + [step(day(2027, 1, 5), 4_240_000)])
    }

    @Test("하루에 여러 번 고치면 한 줄 — 도로 내리면 그 줄이 없어진다")
    func sameDayOverwrites() {
        let raised = [step(day(2026, 9, 1), 4_120_000), step(day(2027, 1, 5), 4_240_000)]
        #expect(ContributionSteps.recording(raised, monthly: won(4_300_000), on: day(2027, 1, 5),
                                            baseline: day(2026, 9, 1), calendar: calendar)
            == [step(day(2026, 9, 1), 4_120_000), step(day(2027, 1, 5), 4_300_000)])
        #expect(ContributionSteps.recording(raised, monthly: won(4_120_000), on: day(2027, 1, 5),
                                            baseline: day(2026, 9, 1), calendar: calendar)
            == [step(day(2026, 9, 1), 4_120_000)])
        // 첫 줄뿐인 날(계획을 만든 날)에 고치면 그 줄이 바뀐다.
        #expect(ContributionSteps.recording([step(day(2026, 9, 1), 0)], monthly: won(3_000_000),
                                            on: day(2026, 9, 1), baseline: day(2026, 9, 1), calendar: calendar)
            == [step(day(2026, 9, 1), 3_000_000)])
    }

    @Test("계획선은 출발일까지의 마지막 줄에서 출발하고, 그 뒤의 줄만 고친 날로 센다")
    func scheduleSplitsAtTheStart() {
        let steps = [step(day(2026, 9, 1), 3_000_000), step(day(2026, 9, 10), 4_120_000),
                     step(day(2027, 1, 5), 4_240_000)]
        let fromAnchor = ContributionSteps.schedule(steps, from: day(2026, 9, 19), fallback: won(1),
                                                    calendar: calendar)
        #expect(fromAnchor.initial == won(4_120_000))
        #expect(fromAnchor.later == [step(day(2027, 1, 5), 4_240_000)])
        // 출발일 당일에 고친 것은 출발 금액이다.
        let sameDay = ContributionSteps.schedule(steps, from: day(2026, 9, 10), fallback: won(1), calendar: calendar)
        #expect(sameDay.initial == won(4_120_000))
        #expect(sameDay.later.count == 1)
    }

    @Test("첫 줄이 출발일보다 뒤면 첫 줄이 출발 금액 — 고친 날로 세지 않는다")
    func scheduleTreatsTheFirstLineAsTheBaseline() {
        // 이 칸이 없던 자료를 올린 날 적힌 첫 줄(12-18)이 출발(09-19)보다 뒤다.
        let steps = [step(day(2026, 12, 18), 4_120_000), step(day(2027, 1, 5), 4_240_000)]
        let result = ContributionSteps.schedule(steps, from: day(2026, 9, 19), fallback: won(1), calendar: calendar)
        #expect(result.initial == won(4_120_000))
        #expect(result.later == [step(day(2027, 1, 5), 4_240_000)])
        // 이력이 비었으면 넘겨받은 금액.
        let empty = ContributionSteps.schedule([], from: day(2026, 9, 19), fallback: won(4_120_000),
                                               calendar: calendar)
        #expect(empty.initial == won(4_120_000))
        #expect(empty.later.isEmpty)
    }
}
