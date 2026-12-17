import Core
import CoreData
import XCTest
@testable import SlowRich

/// **적립 금액 이력을 적고, 계획선이 읽는다** (288번 · 모델 7판).
///
/// 저장소는 인메모리 체험 자료다. 규칙 자체(같은 날 합치기 · 출발 금액 고르기 · 구간별로 굴리기)는 Core 시험
/// (`ContributionStepsTests` · `ProjectionTests`)이 본다 — 여기서는 계획이 그것을 제대로 잇는지만 본다.
@MainActor
final class PlanContributionStepsTests: XCTestCase {

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.app.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func makePlan() throws -> (plan: Plan, members: [Member], container: NSPersistentContainer) {
        let container = Persistence.makeTrialContainer()
        let context = container.viewContext
        let plan = try XCTUnwrap(Plan.primary(context.all(Plan.self)))
        // 계획의 한 칸을 쓰게 한다 — 구성원별 몫을 쓰면 합계가 체험 자료의 값이 된다.
        plan.usesMemberContributions = false
        plan.monthlyContributionMinor = 4_120_000
        plan.createdAt = day(2026, 9, 1)
        plan.updatedAt = day(2026, 9, 1)
        plan.contributionStepsRaw = ""
        return (plan, context.all(Member.self), container)
    }

    /// 처음에는 계획을 만든 날로, 금액이 달라지면 그날로 한 줄. 같으면 안 적는다.
    func testRecordSeedsThenAppends() throws {
        let (plan, members, container) = try makePlan()
        _ = container
        XCTAssertTrue(plan.recordContribution(members: members, now: day(2026, 12, 18)))
        XCTAssertEqual(plan.contributionStepsRaw, "2026-09-01=4120000")
        XCTAssertFalse(plan.recordContribution(members: members, now: day(2026, 12, 19)))

        plan.monthlyContributionMinor = 4_240_000
        XCTAssertTrue(plan.recordContribution(members: members, now: day(2027, 1, 5)))
        XCTAssertEqual(plan.contributionStepsRaw, "2026-09-01=4120000;2027-01-05=4240000")
        // 같은 날 다시 고치면 그 줄이 바뀌고, 도로 내리면 없어진다.
        plan.monthlyContributionMinor = 4_300_000
        XCTAssertTrue(plan.recordContribution(members: members, now: day(2027, 1, 5)))
        XCTAssertEqual(plan.contributionStepsRaw, "2026-09-01=4120000;2027-01-05=4300000")
        plan.monthlyContributionMinor = 4_120_000
        XCTAssertTrue(plan.recordContribution(members: members, now: day(2027, 1, 5)))
        XCTAssertEqual(plan.contributionStepsRaw, "2026-09-01=4120000")
    }

    /// 이력을 적는 일은 `마지막 수정` 을 안 찍고, 손댄 적 없는 계획에는 안 적는다.
    func testRecordLeavesTheEditStampAlone() throws {
        let (plan, members, container) = try makePlan()
        _ = container
        XCTAssertTrue(plan.recordContribution(members: members, now: day(2026, 12, 18)))
        XCTAssertEqual(plan.updatedAt, day(2026, 9, 1))

        plan.contributionStepsRaw = ""
        plan.updatedAt = nil
        XCTAssertFalse(plan.recordContribution(members: members, now: day(2026, 12, 18)))
        XCTAssertEqual(plan.contributionStepsRaw, "")
    }

    /// 계획선은 출발 때의 금액에서 출발해 고친 날을 넘겨받고, 지금에서 출발하는 궤적은 지금 금액 그대로다.
    func testPlanLineReadsTheSteps() throws {
        let (plan, members, container) = try makePlan()
        _ = container
        plan.monthlyContributionMinor = 4_240_000
        plan.contributionStepsRaw = "2026-09-01=4120000;2027-01-05=4240000"
        let balance = Money(minorUnits: 500_000_000, currency: .krw)

        let line = plan.projectionInput(from: balance, members: members, asOf: day(2026, 9, 19))
        XCTAssertEqual(line.monthlyContribution.minorUnits, 4_120_000)
        XCTAssertEqual(line.contributionSteps.map(\.monthly.minorUnits), [4_240_000])
        XCTAssertEqual(line.contributionSteps.map(\.date), [day(2027, 1, 5)])

        let forward = plan.projectionInput(from: balance, members: members)
        XCTAssertEqual(forward.monthlyContribution.minorUnits, 4_240_000)
        XCTAssertTrue(forward.contributionSteps.isEmpty)

        // 이력이 비었으면 예전 그대로 — 지금 금액으로 처음부터.
        plan.contributionStepsRaw = ""
        let old = plan.projectionInput(from: balance, members: members, asOf: day(2026, 9, 19))
        XCTAssertEqual(old.monthlyContribution.minorUnits, 4_240_000)
        XCTAssertTrue(old.contributionSteps.isEmpty)
    }

    /// 가족 적립을 몫으로 나눠도 합은 계획 금액이다 (288번) — 100만원이 99만원이 되지 않는다.
    func testMemberSharesSumToThePlanAmount() throws {
        let (plan, members, container) = try makePlan()
        _ = container
        plan.monthlyContributionMinor = 1_000_000
        let family = Money(minorUnits: members.reduce(0) { $0 + $1.netTotalMinor }, currency: .krw)
        let shares = members.map { plan.memberMonthlyContributionMinor($0, familyTotal: family, among: members) }
        XCTAssertEqual(shares.reduce(0, +), 1_000_000)
        // 만원 단위로 적은 금액은 몫도 만원 단위다.
        XCTAssertTrue(shares.allSatisfy { $0 % 10_000 == 0 })
    }
}
