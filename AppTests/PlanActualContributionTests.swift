import Core
import CoreData
import XCTest
@testable import SlowRich

/// **실제 넣는 금액을 적어도 계획은 움직이지 않는다** (292번 · 모델 8판).
///
/// 저장소는 인메모리 체험 자료다. 셈(구간별 합 · 어긋남 · 군더더기 빼기)은 Core 시험(`ContributionScheduleTests`)이
/// 본다 — 여기서는 계획이 그것을 제대로 잇는지, 그리고 계획 쪽 지문 · 이력이 그대로인지만 본다.
@MainActor
final class PlanActualContributionTests: XCTestCase {

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.app.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func won(_ amount: Int) -> Money { Money(minorUnits: amount, currency: .krw) }

    private func makePlan() throws -> (plan: Plan, members: [Member], container: NSPersistentContainer) {
        let container = Persistence.makeTrialContainer()
        let context = container.viewContext
        let plan = try XCTUnwrap(Plan.primary(context.all(Plan.self)))
        plan.usesMemberContributions = false
        plan.monthlyContributionMinor = 4_120_000
        plan.createdAt = day(2026, 9, 1)
        plan.updatedAt = day(2026, 9, 1)
        plan.contributionStepsRaw = ""
        plan.actualContributionStepsRaw = ""
        return (plan, context.all(Member.self), container)
    }

    /// 실제를 적으면 어긋남이 생기지만, 계획의 지문 · 계획선의 지문 · 계획 금액 이력은 한 글자도 안 바뀐다.
    func testActualDoesNotTouchThePlan() throws {
        let (plan, members, container) = try makePlan()
        _ = container
        XCTAssertTrue(plan.recordContribution(members: members, now: day(2026, 12, 18)))
        let edit = plan.editFingerprint
        let line = plan.lineFingerprint
        let steps = plan.contributionStepsRaw
        let touched = plan.updatedAt

        XCTAssertNil(plan.contributionSchedule(members: members, now: day(2027, 1, 10)).deviation(asOf: day(2027, 1, 10)))
        plan.setActualContribution(won(3_600_000), from: day(2026, 9, 1))
        XCTAssertEqual(plan.actualContributionStepsRaw, "2026-09-01=3600000")

        XCTAssertEqual(plan.editFingerprint, edit)
        XCTAssertEqual(plan.lineFingerprint, line)
        XCTAssertEqual(plan.contributionStepsRaw, steps)
        XCTAssertEqual(plan.updatedAt, touched)

        let schedule = plan.contributionSchedule(members: members, now: day(2027, 1, 10))
        let deviation = try XCTUnwrap(schedule.deviation(asOf: day(2027, 1, 10)))
        XCTAssertEqual(deviation.planned, won(4_120_000))
        XCTAssertEqual(deviation.paid, won(3_600_000))
        XCTAssertEqual(deviation.months, 4)
        XCTAssertTrue(deviation.isUnder)

        // 다시 계획대로 — 지난 줄은 남고 오늘부터는 어긋남이 없다.
        plan.setActualContribution(nil, from: day(2027, 1, 10))
        XCTAssertEqual(plan.actualContributionStepsRaw, "2026-09-01=3600000;2027-01-10=p")
        XCTAssertNil(plan.contributionSchedule(members: members, now: day(2027, 1, 10)).deviation(asOf: day(2027, 1, 10)))
        // 줄을 지우면 처음으로.
        plan.removeActualContribution(at: day(2026, 9, 1))
        XCTAssertEqual(plan.actualContributionStepsRaw, "")
    }

    /// 계획 금액을 고쳤는데 관리자 기기가 아직 이력에 적기 전이어도, 일정은 오늘 고친 것으로 읽는다.
    func testScheduleSeesAnUnrecordedPlanChange() throws {
        let (plan, members, container) = try makePlan()
        _ = container
        XCTAssertTrue(plan.recordContribution(members: members, now: day(2026, 12, 18)))
        plan.monthlyContributionMinor = 4_240_000
        let schedule = plan.contributionSchedule(members: members, now: day(2027, 1, 5))
        XCTAssertEqual(schedule.planned(on: day(2026, 12, 31)), won(4_120_000))
        XCTAssertEqual(schedule.planned(on: day(2027, 1, 5)), won(4_240_000))
        // 읽기만 했다 — 저장된 이력은 그대로다.
        XCTAssertEqual(plan.contributionStepsRaw, "2026-09-01=4120000")
        // 이력이 빈 계획은 지금 금액 하나로 센다(예전 그대로).
        plan.contributionStepsRaw = ""
        XCTAssertEqual(plan.contributionSchedule(members: members, now: day(2027, 1, 5)).planned(on: day(2026, 1, 1)),
                       won(4_240_000))
    }

    /// 지나온 계획선을 다시 그리는 고침만 얼마에서 얼마로 남긴다 — 금액 칸은 남기지 않는다.
    func testPlanLineChangesNameRatesAndTheStartDate() throws {
        let (plan, _, container) = try makePlan()
        _ = container
        plan.annualReturnBP = 800
        plan.startedOn = day(2026, 9, 1)

        var before = plan.editFingerprint
        plan.annualReturnBP = 700
        XCTAssertEqual(Plan.planLineChanges(from: before, to: plan.editFingerprint), ["연 기대수익률 8.0% → 7.0%"])

        before = plan.editFingerprint
        plan.annualReturnBP = 725
        XCTAssertEqual(Plan.planLineChanges(from: before, to: plan.editFingerprint), ["연 기대수익률 7.0% → 7.25%"])

        before = plan.editFingerprint
        plan.startedOn = day(2026, 12, 27)
        XCTAssertEqual(Plan.planLineChanges(from: before, to: plan.editFingerprint), ["수립일 2026.09.01 → 2026.12.27"])

        // 금액 · 물가 · 은퇴 후 수익률은 지나온 계획선을 다시 그리지 않거나(뒤의 둘) 이력에 금액을 남기지 않는다.
        before = plan.editFingerprint
        plan.monthlyContributionMinor = 5_000_000
        plan.inflationBP += 25
        plan.postRetirementReturnBP += 25
        XCTAssertEqual(Plan.planLineChanges(from: before, to: plan.editFingerprint), [])
    }
}
