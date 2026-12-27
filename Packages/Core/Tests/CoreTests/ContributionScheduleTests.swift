import Foundation
import Testing
@testable import Core

/// **계획 금액과 실제 넣는 금액** (292번). 금액 기댓값은 파이썬으로 따로 셌다 —
/// `금액 × 날수 ÷ 30.4375` 를 구간마다 은행가 반올림해 더한 값.
@Suite("ContributionSchedule — 계획은 그대로, 실제는 따로")
struct ContributionScheduleTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func won(_ amount: Int) -> Money { Money(amount, currency: .krw) }
    private func plan(_ date: Date, _ amount: Int) -> ContributionStep { ContributionStep(date: date, monthly: won(amount)) }
    private func paid(_ date: Date, _ amount: Int?) -> ActualStep { ActualStep(date: date, monthly: amount.map(won)) }

    // MARK: - 저장 꼴

    @Test("적은 것을 그대로 읽는다 — 계획대로는 p, 못 읽는 토막은 건너뛴다")
    func roundTrip() {
        let steps = [paid(day(2026, 9, 1), 2_000_000), paid(day(2026, 12, 1), nil)]
        let raw = ActualSteps.encode(steps, calendar: calendar)
        #expect(raw == "2026-09-01=2000000;2026-12-01=p")
        #expect(ActualSteps.parse(raw, calendar: calendar) == steps)
        #expect(ActualSteps.parse("", calendar: calendar).isEmpty)
        #expect(ActualSteps.parse("2026-12-01=p;엉터리;2026-09-01=2000000;2026-13=1;=5;2026-10-01=-3;2026-10-02=x",
                                  calendar: calendar) == steps)
    }

    @Test("군더더기는 뺀다 — 맨 앞의 계획대로 · 앞줄과 같은 금액 · 같은 날 두 줄")
    func normalizes() {
        let steps = [
            paid(day(2026, 3, 1), nil),            // 맨 앞의 계획대로 — 적지 않은 것과 같다
            paid(day(2026, 9, 1), 1_000_000),
            paid(day(2026, 9, 1), 2_000_000),      // 같은 날 — 뒤의 것
            paid(day(2026, 10, 1), 2_000_000),     // 앞줄과 같다
            paid(day(2026, 12, 1), nil),
            paid(day(2027, 1, 1), nil),            // 앞줄과 같다
        ]
        #expect(ActualSteps.normalized(steps) == [paid(day(2026, 9, 1), 2_000_000), paid(day(2026, 12, 1), nil)])
    }

    @Test("적고 · 덮어쓰고 · 지운다")
    func edits() {
        var steps = ActualSteps.setting([], monthly: won(2_000_000), from: day(2026, 9, 1), calendar: calendar)
        #expect(steps == [paid(day(2026, 9, 1), 2_000_000)])
        // 같은 날 다시 적으면 덮어쓴다
        steps = ActualSteps.setting(steps, monthly: won(1_800_000), from: day(2026, 9, 1), calendar: calendar)
        #expect(steps == [paid(day(2026, 9, 1), 1_800_000)])
        // 다시 계획대로
        steps = ActualSteps.setting(steps, monthly: nil, from: day(2026, 12, 1), calendar: calendar)
        #expect(steps == [paid(day(2026, 9, 1), 1_800_000), paid(day(2026, 12, 1), nil)])
        // 금액 줄을 지우면 남은 계획대로 줄도 뜻이 없어 함께 사라진다
        #expect(ActualSteps.removing(steps, at: day(2026, 9, 1)).isEmpty)
        // 아무것도 없는데 계획대로를 적어도 빈 채다
        #expect(ActualSteps.setting([], monthly: nil, from: day(2026, 12, 1), calendar: calendar).isEmpty)
    }

    // MARK: - 그날의 금액

    @Test("계획 금액은 고친 날부터 — 첫 줄보다 앞은 첫 줄의 금액")
    func plannedOnADay() {
        let schedule = ContributionSchedule(plan: [plan(day(2026, 9, 1), 2_000_000), plan(day(2026, 12, 20), 2_500_000)],
                                            fallback: won(2_500_000))
        #expect(schedule.planned(on: day(2026, 1, 1)) == won(2_000_000))
        #expect(schedule.planned(on: day(2026, 12, 19)) == won(2_000_000))
        #expect(schedule.planned(on: day(2026, 12, 20)) == won(2_500_000))
        // 이력이 비었으면 지금 금액
        #expect(ContributionSchedule(fallback: won(1_000_000)).planned(on: day(2026, 1, 1)) == won(1_000_000))
    }

    @Test("실제 금액은 적은 줄부터 — 그 앞과 계획대로 줄 뒤는 계획 금액")
    func paidOnADay() {
        let schedule = ContributionSchedule(plan: [plan(day(2026, 9, 1), 2_500_000)],
                                            actual: [paid(day(2026, 9, 1), 2_000_000), paid(day(2026, 12, 1), nil)],
                                            fallback: won(2_500_000))
        #expect(schedule.paid(on: day(2026, 8, 31)) == won(2_500_000))
        #expect(schedule.paid(on: day(2026, 9, 1)) == won(2_000_000))
        #expect(schedule.paid(on: day(2026, 11, 30)) == won(2_000_000))
        #expect(schedule.paid(on: day(2026, 12, 1)) == won(2_500_000))
    }

    // MARK: - 기간의 합

    @Test("금액이 안 바뀌는 기간은 예전 셈과 같다")
    func singleSegmentMatchesTheOldEstimate() {
        let schedule = ContributionSchedule(fallback: won(2_000_000))
        let got = schedule.contributed(from: day(2026, 10, 31), to: day(2026, 11, 28), calendar: calendar)
        #expect(got == won(1_839_836))
        let old = ChangeAttribution.estimate(from: won(0), to: won(0), monthlyContribution: won(2_000_000), days: 28)
        #expect(got == old.contributed)
        // 거꾸로 된 기간 · 같은 날은 0
        #expect(schedule.contributed(from: day(2026, 11, 28), to: day(2026, 10, 31), calendar: calendar) == won(0))
        #expect(schedule.contributed(from: day(2026, 11, 28), to: day(2026, 11, 28), calendar: calendar) == won(0))
    }

    @Test("계획 금액을 올려도 올리기 전의 넣은 돈은 그때 금액으로 센다")
    func raisingThePlanKeepsThePast() {
        // 2025-12-27 → 2026-12-26 = 364일. 12-20 에 200만 → 250만: 358일은 200만, 6일은 250만.
        let schedule = ContributionSchedule(plan: [plan(day(2026, 9, 1), 2_000_000), plan(day(2026, 12, 20), 2_500_000)],
                                            fallback: won(2_500_000))
        let got = schedule.contributed(from: day(2025, 12, 27), to: day(2026, 12, 26), calendar: calendar)
        #expect(got == won(24_016_427))
        // 예전에는 한 해 내내 250만으로 셌다
        #expect(ChangeAttribution.estimate(from: won(0), to: won(0), monthlyContribution: won(2_500_000), days: 364)
            .contributed == won(29_897_331))
    }

    @Test("실제 넣는 금액을 적은 구간은 그 금액으로 — 계획과의 차이가 덜 넣은 몫이다")
    func actualRowsAreCounted() {
        // 계획: 처음부터 200만 · 12-20 부터 250만. 실제: 1-1 ~ 8-31 은 150만, 9-1 부터 다시 계획대로.
        // 구간 5일(200만) · 243일(150만) · 110일(200만) · 6일(250만).
        let schedule = ContributionSchedule(plan: [plan(day(2026, 9, 1), 2_000_000), plan(day(2026, 12, 20), 2_500_000)],
                                            actual: [paid(day(2026, 1, 1), 1_500_000), paid(day(2026, 9, 1), nil)],
                                            fallback: won(2_500_000))
        let from = day(2025, 12, 27), to = day(2026, 12, 26)
        #expect(schedule.contributed(from: from, to: to, calendar: calendar) == won(20_024_640))
        // 실제를 적어도 계획 쪽 합은 그대로다
        #expect(schedule.plannedContribution(from: from, to: to, calendar: calendar) == won(24_016_427))
        #expect(schedule.shortfall(from: from, to: to, calendar: calendar) == won(-3_991_787))
    }

    @Test("증감 나누기 — 일정으로 어림한 넣은 돈에 목돈을 더하고 나머지가 자란 돈")
    func attributionWithSchedule() {
        // 10-31 → 11-28 (28일). 계획 250만, 11-15 부터 실제 200만: 15일 × 250만 + 13일 × 200만 = 2,086,242.
        let schedule = ContributionSchedule(actual: [paid(day(2026, 11, 15), 2_000_000)], fallback: won(2_500_000))
        let split = ChangeAttribution.estimate(from: won(100_000_000), to: won(103_000_000), schedule: schedule,
                                               since: day(2026, 10, 31), until: day(2026, 11, 28),
                                               lumpSums: won(500_000), calendar: calendar)
        #expect(split.change == won(3_000_000))
        #expect(split.contributed == won(2_586_242))
        #expect(split.gained == won(413_758))
    }

    @Test("달 막대도 같은 일정을 읽는다")
    func monthBarsReadTheSchedule() {
        let schedule = ContributionSchedule(actual: [paid(day(2026, 11, 15), 2_000_000)], fallback: won(2_500_000))
        let points = [WeeklyValue(date: day(2026, 10, 31), value: won(100_000_000)),
                      WeeklyValue(date: day(2026, 11, 28), value: won(103_000_000))]
        let bars = PeriodBars.months(from: day(2026, 11, 1), to: day(2026, 12, 1), points: points,
                                     monthlyContribution: won(2_500_000), schedule: schedule, calendar: calendar)
        #expect(bars.count == 1)
        #expect(bars.first?.attribution?.contributed == won(2_086_242))
        #expect(bars.first?.attribution?.gained == won(913_758))
        // 일정을 안 주면 예전처럼 금액 하나로 — 250만 × 28일
        let plain = PeriodBars.months(from: day(2026, 11, 1), to: day(2026, 12, 1), points: points,
                                      monthlyContribution: won(2_500_000), calendar: calendar)
        #expect(plain.first?.attribution?.contributed
            == ChangeAttribution.estimate(from: won(0), to: won(0), monthlyContribution: won(2_500_000), days: 28).contributed)
    }

    // MARK: - 계획을 따라가고 있나

    @Test("계획대로면 어긋남이 없다")
    func noDeviationWhenFollowingThePlan() {
        #expect(ContributionSchedule(fallback: won(2_500_000)).deviation(asOf: day(2027, 1, 10), calendar: calendar) == nil)
        // 다시 계획대로 돌아온 뒤에도 없다
        let back = ContributionSchedule(actual: [paid(day(2026, 9, 1), 2_000_000), paid(day(2026, 12, 1), nil)],
                                        fallback: won(2_500_000))
        #expect(back.deviation(asOf: day(2027, 1, 10), calendar: calendar) == nil)
        // 아직 오지 않은 날짜의 줄은 세지 않는다
        let later = ContributionSchedule(actual: [paid(day(2027, 3, 1), 2_000_000)], fallback: won(2_500_000))
        #expect(later.deviation(asOf: day(2027, 1, 10), calendar: calendar) == nil)
    }

    @Test("덜 넣는 중 — 언제부터 몇 달째인지, 여섯 달이면 묻는다")
    func underContributing() throws {
        let schedule = ContributionSchedule(plan: [plan(day(2026, 6, 1), 2_500_000)],
                                            actual: [paid(day(2026, 9, 1), 2_000_000)], fallback: won(2_500_000))
        let fourth = try #require(schedule.deviation(asOf: day(2027, 1, 10), calendar: calendar))
        #expect(fourth.planned == won(2_500_000))
        #expect(fourth.paid == won(2_000_000))
        #expect(fourth.delta == won(-500_000))
        #expect(fourth.isUnder)
        #expect(fourth.since == day(2026, 9, 1))
        #expect(fourth.months == 4)
        #expect(!fourth.needsReview)
        let sixth = try #require(schedule.deviation(asOf: day(2027, 3, 1), calendar: calendar))
        #expect(sixth.months == 6)
        #expect(sixth.needsReview)
        // 덜 넣은 몫 — 2026-09-05 → 2027-01-09 (126일): 200만 쪽 8,279,261 − 250만 쪽 10,349,076
        #expect(schedule.shortfall(from: day(2026, 9, 5), to: day(2027, 1, 9), calendar: calendar) == won(-2_069_815))
    }

    @Test("어긋난 채로 금액이 바뀌어도 처음 어긋난 날부터 센다 — 더 넣는 중이면 양수")
    func deviationSpansChanges() throws {
        // 9-1 부터 200만(계획 250만), 11-1 에 계획을 300만으로 올림(여전히 다르다), 12-1 부터 실제 350만.
        let schedule = ContributionSchedule(plan: [plan(day(2026, 6, 1), 2_500_000), plan(day(2026, 11, 1), 3_000_000)],
                                            actual: [paid(day(2026, 9, 1), 2_000_000), paid(day(2026, 12, 1), 3_500_000)],
                                            fallback: won(3_000_000))
        let now = try #require(schedule.deviation(asOf: day(2027, 1, 10), calendar: calendar))
        #expect(now.since == day(2026, 9, 1))
        #expect(now.delta == won(500_000))
        #expect(!now.isUnder)
    }
}
