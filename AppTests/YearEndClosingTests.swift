import Core
import CoreData
import XCTest
@testable import SlowRich

/// **한 해 결산 · 새해 계획** 의 앱 쪽 셈 (283번 · 2.0 ③). 날짜의 요일 · 주 수 · 금액 기댓값은 파이썬
/// (`datetime` · `Decimal`, 은행가 반올림)으로 따로 셌다 — 2026-09-05 · 09-19 · 10-03 · 12-26 은 모두 토요일이다.
@MainActor
final class YearEndClosingTests: XCTestCase {

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        Calendar.app.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private var thisYear: Int { Calendar.app.component(.year, from: .now) }

    private func snapshot(_ context: NSManagedObjectContext, _ date: Date, _ netWorth: Int) -> Snapshot {
        Snapshot(context: context, weekAnchor: date, netWorthMinor: netWorth, investableMinor: 0, liabilitiesMinor: 0)
    }

    private func session(_ context: NSManagedObjectContext, _ anchor: Date, done: Bool = true) -> ReviewSession {
        let session = ReviewSession(context: context, weekAnchor: anchor, totalCount: 3)
        if done { session.completedAt = anchor.addingTimeInterval(36_000) }
        return session
    }

    private func log(_ context: NSManagedObjectContext, _ kind: ChangeKind, _ summary: String, at: Date) -> ChangeLog {
        let log = ChangeLog(context: context, kind: kind, subject: "계획", summary: summary)
        log.at = at
        return log
    }

    // MARK: - 언제 · 어느 해

    /// 결산 창은 그해의 마지막 점검 주(토요일)에 열린다 — 2026년은 12월 26일, 12월 31일이 토요일인 2022년은 그날.
    func testWindowOpensOnTheLastReviewWeek() {
        XCTAssertEqual(YearEndClosing.windowStart(of: 2026), day(2026, 12, 26))
        XCTAssertEqual(YearEndClosing.windowStart(of: 2027), day(2027, 12, 25))
        XCTAssertEqual(YearEndClosing.windowStart(of: 2022), day(2022, 12, 31))
    }

    /// 12월은 그해의 마지막 점검을 **끝낸** 뒤부터, 1월은 한 달 내내 지난해. 2월 1일에 닫힌다.
    func testClosingYearFollowsTheLastReview() {
        let context = Persistence.makeEmptyContainer().viewContext
        let early = session(context, day(2026, 12, 19))
        let noon = day(2026, 12, 27, hour: 12)
        XCTAssertNil(YearEndClosing.closingYear(sessions: [early], asOf: noon))
        // 시작만 하고 안 끝낸 점검은 세지 않는다.
        let last = session(context, day(2026, 12, 26), done: false)
        XCTAssertNil(YearEndClosing.closingYear(sessions: [early, last], asOf: noon))
        last.completedAt = day(2026, 12, 27, hour: 9)
        XCTAssertEqual(YearEndClosing.closingYear(sessions: [early, last], asOf: noon), 2026)
        XCTAssertEqual(YearEndClosing.closingYear(sessions: [], asOf: day(2027, 1, 31, hour: 23)), 2026)
        XCTAssertNil(YearEndClosing.closingYear(sessions: [early, last], asOf: day(2027, 2, 1)))
        XCTAssertNil(YearEndClosing.closingYear(sessions: [early, last], asOf: day(2026, 11, 30, hour: 12)))
    }

    /// 넘겨 볼 숫자가 있는 해 — 앞 기록이 있거나, 그해에 두 번 이상 적었거나.
    func testHasFigures() {
        let context = Persistence.makeEmptyContainer().viewContext
        let first = snapshot(context, day(2026, 9, 5), 300_000_000)
        XCTAssertFalse(YearEndClosing.hasFigures(year: 2026, snapshots: [first]), "한 번만 적은 해는 견줄 것이 없다")
        let second = snapshot(context, day(2026, 9, 12), 302_000_000)
        XCTAssertTrue(YearEndClosing.hasFigures(year: 2026, snapshots: [second, first]))
        XCTAssertFalse(YearEndClosing.hasFigures(year: 2025, snapshots: [first, second]))
        XCTAssertFalse(YearEndClosing.hasFigures(year: 2027, snapshots: [first, second]), "앞 기록은 있어도 그해에 적은 것이 없다")
        let next = snapshot(context, day(2027, 1, 2), 310_000_000)
        XCTAssertTrue(YearEndClosing.hasFigures(year: 2027, snapshots: [first, second, next]),
                      "앞 기록이 있으면 한 번만 적어도 증감이 난다")
    }

    func testSeenIsPerYear() {
        XCTAssertFalse(YearEndSeen.isSeen(0, year: 2026))
        XCTAssertFalse(YearEndSeen.isSeen(2025, year: 2026))
        XCTAssertTrue(YearEndSeen.isSeen(2026, year: 2026))
        XCTAssertTrue(YearEndSeen.isSeen(2027, year: 2026))
    }

    // MARK: - 매월 적립 올리기

    /// 410만 × 1.03 = 422.3만 → 422만. 구성원별로 나눠 넣는 계획 · 증가율 0 인 계획에는 권하지 않는다.
    func testRaiseOffer() {
        let context = Persistence.makeEmptyContainer().viewContext
        let plan = Plan(context: context)
        plan.monthlyContributionMinor = 4_100_000
        plan.contributionGrowthBP = 300
        XCTAssertEqual(YearEndClosing.raiseOffer(plan: plan, year: 2026, logs: [])?.minorUnits, 4_220_000)
        plan.usesMemberContributions = true
        XCTAssertNil(YearEndClosing.raiseOffer(plan: plan, year: 2026, logs: []))
        plan.usesMemberContributions = false
        plan.contributionGrowthBP = 0
        XCTAssertNil(YearEndClosing.raiseOffer(plan: plan, year: 2026, logs: []))
    }

    /// 결산 창 안에서 `월 적립` 을 고쳤나 — 변경 이력의 이름으로 읽는다. 창 앞의 것 · 다른 칸만 고친 것 · 다른 종류의 줄은 아니다.
    func testContributionChangeInsideTheWindow() {
        let context = Persistence.makeEmptyContainer().viewContext
        let before = log(context, .planValue, "고친 것 — 월 적립", at: day(2026, 12, 25, hour: 23))
        XCTAssertNil(YearEndClosing.contributionChangedAt(inWindowOf: 2026, logs: [before]))
        let other = log(context, .planValue, "고친 것 — 연 기대수익률 · 적립 증가율", at: day(2026, 12, 28, hour: 9))
        let note = log(context, .other, "월 적립", at: day(2026, 12, 28, hour: 10))
        XCTAssertNil(YearEndClosing.contributionChangedAt(inWindowOf: 2026, logs: [before, other, note]))
        let inside = log(context, .planValue, "고친 것 — 연 기대수익률 · 월 적립", at: day(2027, 1, 3, hour: 9))
        XCTAssertEqual(YearEndClosing.contributionChangedAt(inWindowOf: 2026, logs: [before, other, note, inside]),
                       day(2027, 1, 3, hour: 9))
        // 창이 열리는 순간(12월 26일 0시)에 고친 것은 창 안이다.
        let edge = log(context, .planValue, "고친 것 — 월 적립", at: day(2026, 12, 26))
        XCTAssertEqual(YearEndClosing.contributionChangedAt(inWindowOf: 2026, logs: [edge]), day(2026, 12, 26))

        // 이미 고쳤으면 올리기를 권하지 않는다.
        let plan = Plan(context: context)
        plan.monthlyContributionMinor = 4_100_000
        plan.contributionGrowthBP = 300
        XCTAssertNil(YearEndClosing.raiseOffer(plan: plan, year: 2026, logs: [inside]))
        XCTAssertNotNil(YearEndClosing.raiseOffer(plan: plan, year: 2026, logs: [before, other, note]))
    }

    /// `…으로 올리기` — 금액을 올리고, `계획` 탭에서 손으로 고친 것과 같은 자국(마지막 수정 · 변경 이력의 `월 적립`)을 남긴다.
    /// 올린 뒤에는 다시 권하지 않는다 — 누를 때마다 3% 씩 오르지 않게.
    func testRaiseLeavesTheSameTraceAsEditing() {
        let context = Persistence.makeEmptyContainer().viewContext
        let plan = Plan(context: context)
        plan.monthlyContributionMinor = 4_100_000
        plan.contributionGrowthBP = 300
        // 지난해를 닫는 창은 지금 열려 있다(창의 시작 ≤ 오늘) — 시험을 언제 돌려도 같다.
        let closing = thisYear - 1
        guard let offer = YearEndClosing.raiseOffer(plan: plan, year: closing, logs: []) else {
            return XCTFail("권할 금액이 있어야 한다")
        }
        YearEndClosing.raise(plan, to: offer, in: context)
        XCTAssertEqual(plan.monthlyContributionMinor, 4_220_000)
        XCTAssertNotNil(plan.updatedAt)

        let logs = context.all(ChangeLog.self)
        XCTAssertEqual(logs.count, 1)
        XCTAssertEqual(logs.first?.kind, .planValue)
        XCTAssertEqual(logs.first?.summary, "고친 것 — 월 적립")
        XCTAssertNotNil(YearEndClosing.contributionChangedAt(inWindowOf: closing, logs: logs))
        XCTAssertNil(YearEndClosing.raiseOffer(plan: plan, year: closing, logs: logs))

        // 낮추는 값은 받지 않는다.
        YearEndClosing.raise(plan, to: Money(minorUnits: 1_000_000, currency: .krw), in: context)
        XCTAssertEqual(plan.monthlyContributionMinor, 4_220_000)
        XCTAssertEqual(context.all(ChangeLog.self).count, 1)
    }

    // MARK: - 이 계획으로 갑니다

    /// 값은 그대로 두고 계획의 `마지막 수정` 을 오늘로 찍고, 변경 이력에 한 줄을 남긴다. 그 줄이 "확인했다" 는 기록이다.
    func testConfirmWritesOneLineAndStampsThePlan() {
        let context = Persistence.makeEmptyContainer().viewContext
        let plan = Plan(context: context)
        let fingerprint = plan.editFingerprint
        let closing = thisYear - 1
        XCTAssertEqual(YearEndClosing.confirmSummary(closing: 2026), "2027년에도 이 계획으로 갑니다")
        XCTAssertNil(YearEndClosing.confirmation(of: closing, logs: []))

        YearEndClosing.confirm(plan, closing: closing, in: context)
        let logs = context.all(ChangeLog.self)
        XCTAssertEqual(logs.map(\.summary), [YearEndClosing.confirmSummary(closing: closing)])
        XCTAssertEqual(logs.first?.kind, .other)
        XCTAssertEqual(logs.first?.subject, "계획")
        XCTAssertNotNil(plan.updatedAt)
        XCTAssertEqual(plan.editFingerprint, fingerprint, "계획의 값은 그대로다")
        XCTAssertNotNil(YearEndClosing.confirmation(of: closing, logs: logs))
        // 1년 넘게 안 고친 계획에 뜨는 `계획 다시 보기` 도 함께 꺼진다.
        XCTAssertNil(PlanTrack.yearsSincePlanReview(plan))
        // 다른 해의 결산에는 쓰이지 않는다 — 글에 해가 들어 있다.
        XCTAssertNil(YearEndClosing.confirmation(of: closing - 1, logs: logs))
        // `월 적립` 을 고친 것으로 읽히지도 않는다.
        XCTAssertNil(YearEndClosing.contributionChangedAt(inWindowOf: closing, logs: logs))
    }

    // MARK: - 쓰기 시작한 해 · 달의 회고

    /// 앞 기록이 없는 해는 **그해의 첫 기록부터** 잰다 — 증감이 나오고, 주간 점검도 첫 기록의 주부터 센다.
    /// 9월 5일에 시작해 10월 3일 낮에 본 2026년: 토요일은 9/5 · 12 · 19 · 26 · 10/3 다섯 번.
    func testFirstYearIsMeasuredFromTheFirstRecord() {
        let context = Persistence.makeEmptyContainer().viewContext
        let snapshots = [snapshot(context, day(2026, 9, 5), 300_000_000),
                         snapshot(context, day(2026, 9, 12), 302_000_000),
                         snapshot(context, day(2026, 9, 19), 305_000_000)]
        let sessions = [session(context, day(2026, 9, 5)), session(context, day(2026, 9, 19)),
                        session(context, day(2026, 9, 12), done: false)]
        let summary = Retrospective.summarize(
            period: YearEndClosing.period(of: 2026), snapshots: snapshots, sessions: sessions,
            members: [], plan: nil, cashEvents: [], incomes: [], diary: [], logs: [],
            planProjection: .some(nil), asOf: day(2026, 10, 3, hour: 12))

        XCTAssertEqual(summary.firstRecord, day(2026, 9, 5))
        XCTAssertTrue(summary.measuredFromFirstRecord)
        XCTAssertEqual(summary.baseTotal?.minorUnits, 300_000_000)
        XCTAssertEqual(summary.endTotal?.minorUnits, 305_000_000)
        XCTAssertEqual(summary.weeksInPeriod, 5)
        XCTAssertEqual(summary.reviewedWeeks, 2)
        XCTAssertEqual(summary.reviewText, "2 / 5주 · 첫 기록부터")
        // 계획이 없으면 넣은 돈 · 자란 돈으로 나누지 못한다 — 증감은 두 끝의 차로 낸다.
        XCTAssertNil(summary.attribution)
    }

    /// 계획이 있으면 첫 기록부터의 날수로 넣은 돈을 어림한다.
    /// 월 3,043,750원 = 하루 10만원(한 달 30.4375일) × 14일 = 140만. 증감 500만 − 140만 = 자란 돈 360만.
    func testFirstYearAttributionCountsDaysFromTheFirstRecord() {
        let context = Persistence.makeEmptyContainer().viewContext
        let snapshots = [snapshot(context, day(2026, 9, 5), 300_000_000),
                         snapshot(context, day(2026, 9, 19), 305_000_000)]
        let plan = Plan(context: context)
        plan.monthlyContributionMinor = 3_043_750
        let summary = Retrospective.summarize(
            period: YearEndClosing.period(of: 2026), snapshots: snapshots, sessions: [],
            members: [], plan: plan, cashEvents: [], incomes: [], diary: [], logs: [],
            planProjection: .some(nil), asOf: day(2026, 10, 3, hour: 12))
        XCTAssertEqual(summary.attribution?.change.minorUnits, 5_000_000)
        XCTAssertEqual(summary.attribution?.contributed.minorUnits, 1_400_000)
        XCTAssertEqual(summary.attribution?.gained.minorUnits, 3_600_000)
    }

    /// 앞 기록이 있는 해는 예전 그대로다 — 기준은 앞 해의 마지막 기록, 주는 1월 첫 토요일부터(10월 3일까지 40번).
    func testYearWithEarlierRecordsIsUnchanged() {
        let context = Persistence.makeEmptyContainer().viewContext
        let snapshots = [snapshot(context, day(2025, 12, 27), 290_000_000),
                         snapshot(context, day(2026, 9, 5), 300_000_000),
                         snapshot(context, day(2026, 9, 19), 305_000_000)]
        let summary = Retrospective.summarize(
            period: YearEndClosing.period(of: 2026), snapshots: snapshots,
            sessions: [session(context, day(2026, 9, 5))],
            members: [], plan: nil, cashEvents: [], incomes: [], diary: [], logs: [],
            planProjection: .some(nil), asOf: day(2026, 10, 3, hour: 12))
        XCTAssertNil(summary.firstRecord)
        XCTAssertFalse(summary.measuredFromFirstRecord)
        XCTAssertEqual(summary.baseTotal?.minorUnits, 290_000_000)
        XCTAssertEqual(summary.endTotal?.minorUnits, 305_000_000)
        XCTAssertEqual(summary.weeksInPeriod, 40)
        XCTAssertEqual(summary.reviewText, "1 / 40주")
    }

    /// 쓰기 시작한 **달**도 같다(9월: 토요일 5 · 12 · 19 · 26 네 번). 한 번만 적은 달은 견줄 것이 없고,
    /// 다음 달은 앞 달의 마지막 기록이 기준이라 `첫 기록부터` 가 아니다.
    func testFirstMonth() {
        let context = Persistence.makeEmptyContainer().viewContext
        let snapshots = [snapshot(context, day(2026, 9, 5), 300_000_000),
                         snapshot(context, day(2026, 9, 19), 305_000_000),
                         snapshot(context, day(2026, 10, 3), 306_000_000)]
        let sessions = [session(context, day(2026, 9, 5)), session(context, day(2026, 9, 19))]
        func summarize(_ period: Retrospective.Period, _ snapshots: [Snapshot]) -> Retrospective.Summary {
            Retrospective.summarize(period: period, snapshots: snapshots, sessions: sessions,
                                    members: [], plan: nil, cashEvents: [], incomes: [], diary: [], logs: [],
                                    planProjection: .some(nil), asOf: day(2026, 10, 3, hour: 12))
        }
        let september = Retrospective.Period.containing(day(2026, 9, 15), scope: .month)
        let first = summarize(september, snapshots)
        XCTAssertEqual(first.firstRecord, day(2026, 9, 5))
        XCTAssertEqual(first.baseTotal?.minorUnits, 300_000_000)
        XCTAssertEqual(first.endTotal?.minorUnits, 305_000_000)
        XCTAssertEqual(first.reviewText, "2 / 4주 · 첫 기록부터")

        // 그 달에 한 번만 적었다 — 첫 기록이지만 견줄 것이 없다.
        let single = summarize(september, [snapshots[0]])
        XCTAssertEqual(single.firstRecord, day(2026, 9, 5))
        XCTAssertNil(single.baseTotal)
        XCTAssertFalse(single.measuredFromFirstRecord)
        XCTAssertTrue(single.hasRecords)

        let october = Retrospective.Period.containing(day(2026, 10, 3), scope: .month)
        let second = summarize(october, snapshots)
        XCTAssertNil(second.firstRecord)
        XCTAssertEqual(second.baseTotal?.minorUnits, 305_000_000)
        XCTAssertEqual(second.endTotal?.minorUnits, 306_000_000)
    }
}
