import Foundation
import Testing
@testable import Core

/// 계획보다 몇 달 앞인가 · 시장이 빠진 데서 다시 굴리기 (284번 · K10 · K12).
/// 기댓값은 파이썬으로 따로 셌다 — 점 사이를 곧게 잇고 달 수를 반올림(0.5 는 올림)한 값이다.
@Suite("PlanLead — 계획선 위의 자리")
struct PlanLeadTests {
    /// 한 달에 10 씩 오르는 계획선. 오늘은 셋째 점(120)이다.
    private let line = [100, 110, 120, 130, 140, 150]

    private func months(_ actual: Int) -> Int? {
        PlanLead.months(values: line, nowIndex: 2, onPlan: 120, actual: actual)
    }

    @Test("앞 — 계획선이 그 금액에 닿는 달까지의 달 수, 달 안에서는 반올림")
    func ahead() {
        #expect(months(140) == 2)
        #expect(months(134) == 1)   // 1.4달
        #expect(months(135) == 2)   // 1.5달 — 올린다
        #expect(months(125) == 1)   // 0.5달
    }

    @Test("뒤 — 계획선이 그 금액이던 달까지, 음수로")
    func behind() {
        #expect(months(100) == -2)
        #expect(months(104) == -2)  // 1.6달
        #expect(months(106) == -1)  // 1.4달
        #expect(months(115) == -1)  // 0.5달
    }

    @Test("한 달이 안 되면 내지 않는다 — 같은 금액도")
    func underOneMonth() {
        #expect(months(124) == nil)
        #expect(months(116) == nil)
        #expect(months(120) == nil)
    }

    @Test("계획선 밖이면 내지 않는다 — 끝 금액보다 많거나 출발 금액보다 적다")
    func outsideTheLine() {
        #expect(months(151) == nil)
        #expect(months(99) == nil)
        #expect(PlanLead.months(values: line, nowIndex: 9, onPlan: 120, actual: 140) == nil)
        #expect(PlanLead.months(values: [], nowIndex: 0, onPlan: 0, actual: 10) == nil)
    }

    @Test("계획선이 내려가는 구간을 지나야 하면 내지 않는다 — 은퇴 뒤 · 큰 지출이 낀 달")
    func decliningLine() {
        #expect(PlanLead.months(values: [100, 110, 120, 115, 140], nowIndex: 2, onPlan: 120, actual: 130) == nil)
        #expect(PlanLead.months(values: [100, 130, 120, 125], nowIndex: 2, onPlan: 120, actual: 105) == nil)
    }

    @Test("오늘 자리의 계획 값이 점과 다를 때(점 사이에 받은 목돈) 그 값에서 걷는다")
    func onPlanBetweenPoints() {
        // 115 → 120 → 130 에서 125 는 둘째 구간의 가운데다: 1 + 0.5 → 2달.
        #expect(PlanLead.months(values: [100, 110, 120, 130], nowIndex: 1, onPlan: 115, actual: 125) == 2)
    }

    @Test("큰 금액에서도 넘치지 않는다 — 10경 가까운 점")
    func hugeValues() {
        let big = 90_000_000_000_000_000
        let values = [big, big + 10, big + 20, big + 30]
        #expect(PlanLead.months(values: values, nowIndex: 0, onPlan: big, actual: big + 25) == 3)
    }

    @Test("글 — 약 4개월 · 약 1년 · 약 2년 3개월, 부호는 떼고")
    func text() {
        #expect(PlanLead.text(months: 4) == "약 4개월")
        #expect(PlanLead.text(months: 11) == "약 11개월")
        #expect(PlanLead.text(months: 12) == "약 1년")
        #expect(PlanLead.text(months: 27) == "약 2년 3개월")
        #expect(PlanLead.text(months: -3) == "약 3개월")
    }

    // MARK: 굴린 계획선에서

    private var seoul: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }
    private func at(_ y: Int, _ m: Int, _ d: Int) -> Date {
        seoul.date(from: DateComponents(year: y, month: m, day: d))!
    }
    private func won(_ v: Int) -> Money { Money(minorUnits: v, currency: .krw) }

    /// 수익률 0% · 1,000만원에서 출발해 달마다 100만원 — 점은 1,000만 + 100만 × 달 수.
    /// 2026-06-15 는 여섯째 점(06-01, 1,500만) 자리다.
    @Test("굴린 계획선 — 1,840만이면 3달 앞, 1,850만이면 4달 앞, 1,300만이면 2달 뒤")
    func onProjection() {
        let input = ProjectionInput(
            startDate: at(2026, 1, 1), endDate: at(2036, 1, 1),
            startingBalance: won(10_000_000), monthlyContribution: won(1_000_000),
            annualReturn: .zero)
        let result = Projection.run(input, calendar: seoul)
        let today = at(2026, 6, 15)
        #expect(result.nominal(at: today, calendar: seoul) == won(15_000_000))
        #expect(result.leadMonths(actual: won(18_400_000), at: today, calendar: seoul) == 3)
        #expect(result.leadMonths(actual: won(18_500_000), at: today, calendar: seoul) == 4)
        #expect(result.leadMonths(actual: won(13_000_000), at: today, calendar: seoul) == -2)
        #expect(result.leadMonths(actual: won(15_000_000), at: today, calendar: seoul) == nil)
        // 계획선이 출발하기 전의 날짜는 견줄 자리가 없다.
        #expect(result.leadMonths(actual: won(18_400_000), at: at(2025, 12, 1), calendar: seoul) == nil)
    }

    // MARK: 시장이 빠지면

    @Test("시장이 30% 빠지면 — 계획 수익률로 굴리는 투자 덩어리만 줄고 나머지 · 빚은 그대로")
    func marketDrop() {
        let input = ProjectionInput(
            startDate: at(2026, 1, 1), endDate: at(2036, 1, 1),
            buckets: [
                BalanceBucket(profile: .investment, amount: won(100_000_000), annualReturn: Ratio(basisPoints: 800)),
                BalanceBucket(profile: .investment, amount: won(50_000_000), annualReturn: Ratio(basisPoints: 300),
                              followsPlanRate: false),
                BalanceBucket(profile: .lowYield, amount: won(30_000_000), annualReturn: Ratio(basisPoints: 300)),
                BalanceBucket(profile: .fixed, amount: won(20_000_000), annualReturn: .zero),
                BalanceBucket(profile: .investment, amount: won(-10_000_000), annualReturn: Ratio(basisPoints: 800)),
                BalanceBucket(profile: .investment, amount: won(33_333_333), annualReturn: Ratio(basisPoints: 800))
            ],
            monthlyContribution: .zero(.krw),
            annualReturn: Ratio(basisPoints: 800))
        let dropped = input.droppingInvestments(by: Ratio(basisPoints: 3_000))
        #expect(dropped.buckets.map(\.amount.minorUnits)
                == [70_000_000, 50_000_000, 30_000_000, 20_000_000, -10_000_000, 23_333_333])
        // 수익률 · 적립 · 날짜는 그대로다.
        #expect(dropped.buckets.map(\.annualReturn) == input.buckets.map(\.annualReturn))
        #expect(dropped.endDate == input.endDate)
        // 0% 면 같은 입력, 100% 를 넘겨도 0 아래로 가지 않는다.
        #expect(input.droppingInvestments(by: .zero) == input)
        #expect(input.droppingInvestments(by: Ratio(basisPoints: 12_000)).buckets[0].amount == won(0))
    }
}

@Suite("RestorePoints — 되돌리기 지점의 이름과 솎아 내기")
struct RestorePointsTests {
    private func weekly(_ stamp: String) -> RestorePoints.Entry {
        RestorePoints.Entry(name: RestorePoints.fileName(kind: .weekly, stamp: stamp), kind: .weekly, stamp: stamp)
    }
    private func before(_ stamp: String) -> RestorePoints.Entry {
        RestorePoints.Entry(name: RestorePoints.fileName(kind: .beforeRestore, stamp: stamp),
                            kind: .beforeRestore, stamp: stamp)
    }

    @Test("이름 — 지은 이름을 다시 읽으면 같은 지점이다")
    func names() {
        #expect(RestorePoints.fileName(kind: .weekly, stamp: "2026-12-19") == "weekly-2026-12-19.json")
        #expect(RestorePoints.fileName(kind: .beforeRestore, stamp: "20261219-153012")
                == "before-restore-20261219-153012.json")
        #expect(RestorePoints.entry(named: "weekly-2026-12-19.json") == weekly("2026-12-19"))
        #expect(RestorePoints.entry(named: "before-restore-20261219-153012.json") == before("20261219-153012"))
    }

    @Test("모르는 파일은 지점이 아니다 — 지우지도 보이지도 않는다")
    func unknownNames() {
        for name in ["느린부자 백업 2026-12-19.json", "weekly-2026-12-19.txt", "weekly-20261219.json",
                     "weekly-2026-12-1a.json", "before-restore-2026-12-19.json", "weekly-.json", ".DS_Store"] {
            #expect(RestorePoints.entry(named: name) == nil)
        }
    }

    @Test("점검 지점은 최근 여덟 주, 되돌리기 직전 지점은 최근 두 벌 — 넘친 것이 지울 것이다")
    func expired() {
        // 열 주치(10-17 ~ 12-19, 토요일)와 되돌리기 직전 세 벌.
        let weeks = ["2026-10-17", "2026-10-24", "2026-10-31", "2026-11-07", "2026-11-14",
                     "2026-11-21", "2026-11-28", "2026-12-05", "2026-12-12", "2026-12-19"]
        let befores = ["20261101-090000", "20261205-101500", "20261219-153012"]
        let entries = (weeks.map(weekly) + befores.map(before)).shuffled()
        let gone = Set(RestorePoints.expired(entries))
        #expect(gone == [weekly("2026-10-17"), weekly("2026-10-24"), before("20261101-090000")])
        // 한도 안이면 지울 것이 없다.
        #expect(RestorePoints.expired(Array(weeks.suffix(8)).map(weekly) + befores.suffix(2).map(before)).isEmpty)
    }

    @Test("새것부터 늘어놓는다")
    func order() {
        let sorted = RestorePoints.newestFirst([weekly("2026-12-05"), weekly("2026-12-19"), weekly("2026-12-12")])
        #expect(sorted.map(\.stamp) == ["2026-12-19", "2026-12-12", "2026-12-05"])
    }
}
