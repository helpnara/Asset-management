import CoreData
import XCTest
@testable import SlowRich

/// **계획을 고치면 변경 이력에 적히는 이름** (283번).
///
/// `Plan.editFingerprint` 의 칸 순서와 `Plan.fieldLabels` 의 이름 순서가 같아야 한다. 67번(빌드 57)에서 지문에
/// `은퇴 후 기대수익률` 칸만 넣고 이름을 안 넣어, 석 달 동안 여덟째 칸부터 이름이 하나씩 앞당겨 적혔다 —
/// 컴파일도 되고 화면도 멀쩡해서 아무도 몰랐다. 칸을 더할 때 이 시험이 막는다.
@MainActor
final class PlanFieldLabelTests: XCTestCase {

    /// 칸 하나를 바꾸면 **그 칸의 이름 하나만** 나온다 — 모든 칸을 하나씩 돌린다.
    func testEachFieldReportsItsOwnLabel() {
        let context = Persistence.makeEmptyContainer().viewContext
        // 줄마다 따로 적는다 — 배열 하나에 닫는 글 서른을 넣으면 형 검사가 한 식으로 묶여 느려진다.
        var cases: [(label: String, change: (Plan) -> Void)] = []
        func add(_ label: String, _ change: @escaping (Plan) -> Void) {
            cases.append((label: label, change: change))
        }
        add("시작 연도") { $0.startYear += 1 }
        add("은퇴 연도") { $0.retirementYear += 1 }
        add("지평선") { $0.horizonYear += 1 }
        add("월 적립") { $0.monthlyContributionMinor += 10_000 }
        add("적립 증가율") { $0.contributionGrowthBP += 25 }
        add("연 기대수익률") { $0.annualReturnBP += 25 }
        add("물가상승률") { $0.inflationBP += 25 }
        add("은퇴 후 기대수익률") { $0.postRetirementReturnBP += 25 }
        add("저금리 수익률") { $0.lowYieldReturnBP += 10 }
        add("부동산 상승률") { $0.realEstateReturnBP += 25 }
        add("채권 수익률") { $0.bondReturnBP += 25 }
        add("금 · 원자재 수익률") { $0.commodityReturnBP += 25 }
        add("목표 금액") { $0.targetAmountMinor += 10_000 }
        add("월 생활비") { $0.monthlySpendingMinor += 10_000 }
        add("연 취미 · 여행") { $0.annualHobbyMinor += 10_000 }
        add("연 병원비") { $0.annualMedicalMinor += 10_000 }
        add("목표 금액 자동 계산") { $0.targetIsAuto.toggle() }
        add("인출률") { $0.withdrawalRateBP += 25 }
        add("월 소득") { $0.monthlyIncomeMinor += 10_000 }
        add("저축률 하한") { $0.savingsFloorBP += 100 }
        add("비유동 자산 상한") { $0.illiquidCapBP += 100 }
        add("미국 목표 비중") { $0.usTargetBP += 100 }
        add("지역 허용 오차") { $0.mixToleranceBP += 100 }
        add("비중 허용 오차") { $0.driftToleranceBP += 100 }
        add("구성원별 적립") { $0.usesMemberContributions.toggle() }
        add("1페이지 제목") { $0.title += "가" }
        add("기준 시점") { $0.asOfNote += "가" }
        add("선언문") { $0.declaration += "가" }
        add("수립일") { $0.startedOn = Date(timeIntervalSince1970: 1_800_000_000) }
        add("진단 규칙") { $0.disabledDiagnosesRaw += "x" }
        add("세제혜택 순서") { $0.contributionOrderRaw += "x" }

        XCTAssertEqual(cases.map { $0.label }, Plan.fieldLabels, "이름표가 이 시험의 칸 목록과 같다")

        for item in cases {
            let plan = Plan(context: context)
            let before = plan.editFingerprint
            item.change(plan)
            XCTAssertEqual(Plan.changedLabels(from: before, to: plan.editFingerprint), [item.label],
                           "\(item.label) 을 고치면 그 이름만 나와야 한다")
        }

        // **쓰는 계획의 꼴로 한 번 더.** 257번 뒤로 모든 계획의 `mixToleranceBP` 에 음수 표지(−257)가 적혀 있고,
        // 제목 · 선언문에는 사람이 `-` · `|` 를 칠 수 있다. 예전 지문은 그 글자들로 칸을 갈라 뒤 칸의 이름이 밀렸다.
        for item in cases {
            let plan = Plan(context: context)
            plan.mixToleranceBP = Plan.investableBasisMarker
            plan.title = "우리 집 | 2026-2049"
            plan.declaration = "계획은 끝났다 - 이제는 시간이 일한다"
            let before = plan.editFingerprint
            item.change(plan)
            XCTAssertEqual(Plan.changedLabels(from: before, to: plan.editFingerprint), [item.label],
                           "표지가 적힌 계획에서 \(item.label) 을 고치면 그 이름만 나와야 한다")
        }
    }

    /// 지문의 칸 수와 이름 수가 같다 — 하나만 더하면 여기서 걸린다.
    func testFingerprintHasOneLabelPerField() {
        let context = Persistence.makeEmptyContainer().viewContext
        let plan = Plan(context: context)
        XCTAssertEqual(Plan.fingerprintFields(plan.editFingerprint).count, Plan.fieldLabels.count)
        plan.mixToleranceBP = Plan.investableBasisMarker
        plan.title = "a|b-c"
        XCTAssertEqual(Plan.fingerprintFields(plan.editFingerprint).count, Plan.fieldLabels.count)
    }

    /// 여러 칸을 함께 고치면 지문의 순서대로 나오고, 안 고쳤으면 아무것도 없다.
    func testSeveralFieldsAtOnce() {
        let context = Persistence.makeEmptyContainer().viewContext
        let plan = Plan(context: context)
        let before = plan.editFingerprint
        XCTAssertEqual(Plan.changedLabels(from: before, to: plan.editFingerprint), [])
        plan.usesMemberContributions.toggle()
        plan.postRetirementReturnBP += 50
        plan.monthlyContributionMinor += 100_000
        XCTAssertEqual(Plan.changedLabels(from: before, to: plan.editFingerprint),
                       ["월 적립", "은퇴 후 기대수익률", "구성원별 적립"])
    }

    /// 3분 안의 계획 변경은 이력 한 줄에 이름만 더한다 — **같은 이름을 두 번 적지 않는다.**
    /// 이름 안에 ` · ` 가 있는 것(`연 취미 · 여행`)은 쪼갠 조각과 견줘서 고칠 때마다 또 적혔다.
    func testMergedLineListsEachNameOnce() {
        let context = Persistence.makeEmptyContainer().viewContext
        ChangeLogger.planChanged(labels: ["연 취미 · 여행"], in: context)
        ChangeLogger.planChanged(labels: ["연 취미 · 여행", "목표 금액"], in: context)
        ChangeLogger.planChanged(labels: ["목표 금액 자동 계산", "목표 금액"], in: context)
        let logs = context.all(ChangeLog.self)
        XCTAssertEqual(logs.count, 1)
        XCTAssertEqual(logs.first?.summary, "고친 것 — 연 취미 · 여행 · 목표 금액 · 목표 금액 자동 계산")
    }

    /// 이름은 통째로 견준다 — `목표 금액` 은 `목표 금액 자동 계산` 에 걸리지 않는다.
    func testListsMatchesWholeNames() {
        XCTAssertTrue(ChangeLogger.lists("월 적립", in: "월 적립"))
        XCTAssertTrue(ChangeLogger.lists("월 적립", in: "연 기대수익률 · 월 적립 · 물가상승률"))
        XCTAssertTrue(ChangeLogger.lists("연 취미 · 여행", in: "월 적립 · 연 취미 · 여행"))
        XCTAssertFalse(ChangeLogger.lists("목표 금액", in: "목표 금액 자동 계산 · 월 생활비"))
        XCTAssertFalse(ChangeLogger.lists("월 적립", in: "적립 증가율 · 구성원별 적립"))
        XCTAssertFalse(ChangeLogger.lists("월 적립", in: ""))
        XCTAssertEqual(ChangeLogger.names(of: "고친 것 — 월 적립 · 물가상승률"), "월 적립 · 물가상승률")
        XCTAssertEqual(ChangeLogger.names(of: "월 적립 · 물가상승률 을(를) 고쳤습니다"), "월 적립 · 물가상승률")
    }
}
