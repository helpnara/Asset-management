import Foundation
import Testing
@testable import Core

@Suite("Projection — 결정론적 궤적")
struct ProjectionTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    private func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: text)!
    }

    private func input(
        years: Int,
        start: Int,
        monthly: Int,
        returnBP: Int,
        growthBP: Int = 0,
        inflationBP: Int = 0
    ) -> ProjectionInput {
        ProjectionInput(
            startDate: date("2026-01-01"),
            endDate: calendar.date(byAdding: .year, value: years, to: date("2026-01-01"))!,
            startingBalance: Money(start, currency: .krw),
            monthlyContribution: Money(monthly, currency: .krw),
            annualReturn: Ratio(basisPoints: returnBP),
            annualContributionGrowth: Ratio(basisPoints: growthBP),
            inflation: Ratio(basisPoints: inflationBP)
        )
    }

    @Test("칸마다 한도 안이어도 굴리다 넘칠 입력이면 멈추지 않고 돌아선다")
    func runawayInputReturnsOutOfRangeInsteadOfTrapping() {
        // 크래시 전수 조사 (2026-09-29). 칸 하나하나는 1조 한도 안이라 입력 가드를
        // 통과하지만, 월 적립 1조 · 증가 10% · 수익률 15% · 80년은 굴리는 도중에
        // Int 를 넘는다 (파이썬 어림 약 1.8×10¹⁹). 예전에는 여기서 트랩이었다.
        // 숫자를 맞히는 테스트가 아니다 — **죽지 않고 돌아서는지**만 본다.
        let absurd = input(years: 80, start: 999_999_999_999, monthly: 999_999_999_999,
                           returnBP: 1_500, growthBP: 1_000)
        #expect(absurd.isWithinSafeRange)
        let result = Projection.run(absurd, calendar: calendar)
        #expect(result.isOutOfRange)
        #expect(result.points.isEmpty)

        // 몬테카를로도 같은 입력에서 죽지 않는다 (밴드는 끝값으로 잘린다).
        _ = MonteCarlo.run(MonteCarloInput(base: absurd, annualVolatility: Ratio(basisPoints: 3_000)),
                           calendar: calendar)

        // 현실적인 입력은 그대로 굴러간다.
        let normal = input(years: 30, start: 500_000_000, monthly: 3_000_000,
                           returnBP: 800, growthBP: 300)
        #expect(!Projection.run(normal, calendar: calendar).isOutOfRange)
    }

    @Test("수익률을 갈아 끼우면 결과가 실제로 달라진다")
    func settingInvestmentReturnActuallyChangesResult() {
        // **실제로 났던 버그다** (docs/08-feedback.md 34번).
        // `input.annualReturn` 만 바꾸고 덩어리를 그대로 두면 굴리는 쪽은
        // `bucket.annualReturn` 을 읽으므로 아무것도 안 바뀐다 — 시뮬레이션의
        // 세 시나리오가 전부 같은 금액으로 나왔다.
        //
        // 기댓값은 파이썬으로 대조했다 (1억, 120개월, 월복리 + 은행가 반올림):
        //   연 3%  → 134,391,635
        //   연 8%  → 215,892,496
        //   연 20% → 619,173,640
        let base = input(years: 10, start: 100_000_000, monthly: 0, returnBP: 800)
        #expect(Projection.run(base, calendar: calendar).last?.nominal
                == Money(215_892_496, currency: .krw))

        let slow = base.settingInvestmentReturn(Ratio(basisPoints: 300))
        #expect(Projection.run(slow, calendar: calendar).last?.nominal
                == Money(134_391_635, currency: .krw))

        let fast = base.settingInvestmentReturn(Ratio(basisPoints: 2_000))
        #expect(Projection.run(fast, calendar: calendar).last?.nominal
                == Money(619_173_640, currency: .krw))

        // 덩어리까지 갈아 끼웠는지 직접 본다. 여기가 버그의 자리였다.
        #expect(slow.buckets.allSatisfy { $0.profile != .investment
                    || $0.annualReturn == Ratio(basisPoints: 300) })
    }

    @Test("투자자산이 아닌 덩어리는 수익률을 갈아 끼워도 그대로다")
    func settingInvestmentReturnLeavesOtherBuckets() {
        // 전월세보증금은 자라지 않는 돈이다. 시나리오를 바꿔도 여기까지
        // 함께 굴리면 보증금이 복리로 불어난다 (11번).
        let input = ProjectionInput(
            startDate: date("2026-01-01"),
            endDate: date("2036-01-01"),
            buckets: [
                BalanceBucket(profile: .investment,
                              amount: Money(100_000_000, currency: .krw),
                              annualReturn: Ratio(basisPoints: 800)),
                BalanceBucket(profile: .fixed,
                              amount: Money(100_000_000, currency: .krw),
                              annualReturn: .zero)
            ],
            monthlyContribution: .zero(.krw),
            annualReturn: Ratio(basisPoints: 800)
        )
        let slow = input.settingInvestmentReturn(Ratio(basisPoints: 300))
        #expect(slow.buckets[1].annualReturn == .zero)
        // 투자자산만 3%로 자라고 보증금은 그대로 → 134,391,635 + 100,000,000
        #expect(Projection.run(slow, calendar: calendar).last?.nominal
                == Money(234_391_635, currency: .krw))
    }

    @Test("수익률이 0이면 적립한 만큼만 쌓인다")
    func noReturn() {
        let result = Projection.run(input(years: 2, start: 0, monthly: 1_000_000, returnBP: 0),
                                    calendar: calendar)
        #expect(result.points.count == 25)          // 시작점 + 24개월
        #expect(result.last?.nominal == Money(24_000_000, currency: .krw))
    }

    @Test("월 복리를 열두 번 곱해도 연 수익률과 1원 차이가 난다")
    func monthlyCompounding() {
        let result = Projection.run(input(years: 1, start: 100_000_000, monthly: 0, returnBP: 800),
                                    calendar: calendar)
        // 108,000,000 이 아니다. 12제곱근을 열두 번 곱하면 정확히 1.08 이 되지 않고,
        // 매달 은행가 반올림을 거치면서 1원이 빈다. 이 1원이 우리가 통제하는 오차의 크기다.
        #expect(result.last?.nominal == Money(107_999_999, currency: .krw))
    }

    @Test("적립과 복리가 함께 굴러간다")
    func contributionAndGrowth() {
        let result = Projection.run(input(years: 10, start: 100_000_000, monthly: 1_000_000, returnBP: 800),
                                    calendar: calendar)
        #expect(result.last?.nominal == Money(397_175_701, currency: .krw))
    }

    @Test("적립액이 해마다 오르면 결과가 커진다")
    func contributionGrowth() {
        let flat = Projection.run(input(years: 10, start: 100_000_000, monthly: 1_000_000, returnBP: 800),
                                  calendar: calendar)
        let rising = Projection.run(input(years: 10, start: 100_000_000, monthly: 1_000_000,
                                          returnBP: 800, growthBP: 300),
                                    calendar: calendar)
        #expect(rising.last?.nominal == Money(419_871_001, currency: .krw))
        #expect(rising.last!.nominal > flat.last!.nominal)
    }

    // MARK: - 적립 금액을 고친 날 (288번)
    //
    // 수익률 0% · 출발 0원으로 둔다 — 끝 잔고가 넣은 돈의 합이라 정수로 딱 떨어진다.
    // 기댓값은 손으로 세고 파이썬(같은 규칙을 따로 짠 것)으로 대조했다. 출발 2026-01-01 · 월 100만 · 증가율 3%.

    private func stepped(years: Int = 3, growthBP: Int = 300, _ steps: [(String, Int)]) -> Money? {
        var plan = input(years: years, start: 0, monthly: 1_000_000, returnBP: 0, growthBP: growthBP)
        plan.contributionSteps = steps.map {
            ContributionStep(date: date($0.0), monthly: Money($0.1, currency: .krw))
        }
        return Projection.run(plan, calendar: calendar).last?.nominal
    }

    @Test("고친 날이 없으면 예전과 같다 — 열두 달마다 증가율만큼")
    func contributionStepsEmptyKeepsTheOldLine() {
        // 12 × 100만 + 12 × 103만 + 12 × 106.09만
        #expect(stepped([]) == Money(37_090_800, currency: .krw))
    }

    @Test("고친 날부터 새 금액을 넣고, 그때부터 열두 달 뒤에 오른다")
    func contributionStepAppliesFromItsDate() {
        // 7월 1일(딱 걸음 날짜): 6 × 100만 + 12 × 120만 + 12 × 123.6만 + 6 × 127.308만
        #expect(stepped([("2026-07-01", 1_200_000)]) == Money(42_870_480, currency: .krw))
        // 7월 15일(달 중간): 이미 넣은 7월분은 옛 금액 — 7 × 100만 + 12 × 120만 + 12 × 123.6만 + 5 × 127.308만
        #expect(stepped([("2026-07-15", 1_200_000)]) == Money(42_597_400, currency: .krw))
        // 증가율이 0 이면 6 × 100만 + 30 × 120만
        #expect(stepped(growthBP: 0, [("2026-07-01", 1_200_000)]) == Money(42_000_000, currency: .krw))
    }

    @Test("증가율만큼 제때 올린 것을 적어도 선은 그대로다 — 결산의 `…으로 올리기`")
    func contributionStepsOnScheduleChangeNothing() {
        #expect(stepped([("2027-01-01", 1_030_000), ("2028-01-01", 1_060_900)])
            == Money(37_090_800, currency: .krw))
        // 예전 방식(지금 금액으로 처음부터 다시 그리기)은 같은 일에 선을 올렸다 — 12 × (103 + 106.09 + 109.2727)만.
        let redrawn = Projection.run(input(years: 3, start: 0, monthly: 1_030_000, returnBP: 0, growthBP: 300),
                                     calendar: calendar).last?.nominal
        #expect(redrawn == Money(38_203_524, currency: .krw))
    }

    @Test("같은 걸음에 둘이면 뒤의 것, 출발일까지의 것은 출발 금액, 끝을 넘은 것은 없는 것")
    func contributionStepEdges() {
        // 7월 5일 · 10일 모두 8번째 걸음부터 — 7 × 100만 + 29 × 150만
        #expect(stepped(growthBP: 0, [("2026-07-05", 1_200_000), ("2026-07-10", 1_500_000)])
            == Money(50_500_000, currency: .krw))
        // 출발 전 날짜는 출발 금액을 갈아 끼운다 — 12 × 80만
        #expect(stepped(years: 1, growthBP: 0, [("2025-06-01", 800_000)]) == Money(9_600_000, currency: .krw))
        // 끝난 뒤의 날짜는 닿지 않는다 — 12 × 100만
        #expect(stepped(years: 1, growthBP: 0, [("2030-01-01", 800_000)]) == Money(12_000_000, currency: .krw))
    }

    @Test("실질가치는 명목보다 작다 — 30년 뒤 59억이 지금 얼마인가")
    func realValue() {
        let result = Projection.run(input(years: 10, start: 100_000_000, monthly: 1_000_000,
                                          returnBP: 800, inflationBP: 200),
                                    calendar: calendar)
        #expect(result.last?.nominal == Money(397_175_701, currency: .krw))
        #expect(result.last?.real == Money(325_822_411, currency: .krw))
    }

    @Test("인플레이션이 0이면 명목과 실질이 같다")
    func noInflation() {
        let result = Projection.run(input(years: 5, start: 50_000_000, monthly: 500_000, returnBP: 500),
                                    calendar: calendar)
        #expect(result.last?.nominal == result.last?.real)
    }

    @Test("기간이 없으면 시작점 하나만 돌려준다")
    func degenerate() {
        var single = input(years: 0, start: 30_000_000, monthly: 1_000_000, returnBP: 800)
        single.endDate = single.startDate
        let result = Projection.run(single, calendar: calendar)
        #expect(result.points.count == 1)
        #expect(result.last?.nominal == Money(30_000_000, currency: .krw))
    }

    @Test("목돈이 들어오면 남은 기간만큼 함께 굴러간다")
    func cashEvent() {
        var withEvent = input(years: 10, start: 100_000_000, monthly: 1_000_000, returnBP: 800)
        withEvent.cashEvents = [
            CashEventInput(date: date("2027-01-01"), amount: Money(100_000_000, currency: .krw),
                           label: "전월세보증금 전환")
        ]
        let result = Projection.run(withEvent, calendar: calendar)
        let plain = Projection.run(input(years: 10, start: 100_000_000, monthly: 1_000_000, returnBP: 800),
                                   calendar: calendar)

        #expect(result.last?.nominal == Money(598_362_328, currency: .krw))
        // 1억이 9년 굴러 2억이 된다. 목돈을 빼놓고 그린 궤적은 궤적이 아니다.
        #expect((result.last!.nominal - plain.last!.nominal) == Money(201_186_627, currency: .krw))
    }

    /// 188번. 예전에는 달 수를 내림해 0 이면 버렸다 — 다음 주에 받을 목돈이
    /// 궤적에 없었다. 기댓값은 `Tools/verify/projection_model.py` 가 따로 낸 것이다.
    @Test("첫 달 안의 목돈도 첫 걸음에 들어간다 — 출발 잔고에 있던 것과 같다")
    func cashEventInFirstMonth() {
        var early = input(years: 1, start: 100_000_000, monthly: 0, returnBP: 800)
        early.cashEvents = [
            CashEventInput(date: date("2026-01-15"), amount: Money(100_000_000, currency: .krw))
        ]
        let doubled = Projection.run(input(years: 1, start: 200_000_000, monthly: 0, returnBP: 800),
                                     calendar: calendar)
        let result = Projection.run(early, calendar: calendar)
        #expect(result.last?.nominal == Money(215_999_999, currency: .krw))
        #expect(result.last?.nominal == doubled.last?.nominal)
    }

    @Test("출발일 당일의 목돈은 출발 잔고에 이미 있으므로 뺀다")
    func cashEventOnStartDay() {
        var same = input(years: 1, start: 100_000_000, monthly: 0, returnBP: 800)
        same.cashEvents = [
            CashEventInput(date: date("2026-01-01"), amount: Money(100_000_000, currency: .krw))
        ]
        let result = Projection.run(same, calendar: calendar)
        #expect(result.last?.nominal == Money(107_999_999, currency: .krw))
    }

    /// 188번. 점은 한 달에 하나라, 그 사이 날짜를 읽으면 벌써 받은 목돈이 아직
    /// 안 보였다. 수익률 0% 로 두면 기댓값이 손으로 셈이 된다.
    @Test("점 사이를 읽을 때 벌써 받은 목돈은 더한다")
    func nominalBetweenPointsAddsReceivedEvent() {
        var plan = input(years: 1, start: 100_000_000, monthly: 0, returnBP: 0)
        plan.cashEvents = [
            CashEventInput(date: date("2026-01-15"), amount: Money(100_000_000, currency: .krw))
        ]
        let result = Projection.run(plan, calendar: calendar)
        // 받기 전 — 출발점 그대로
        #expect(result.nominal(at: date("2026-01-10"), calendar: calendar) == Money(100_000_000, currency: .krw))
        // 받은 뒤, 다음 점(02-01) 전 — 예전에는 여기가 1억이었다
        #expect(result.nominal(at: date("2026-01-20"), calendar: calendar) == Money(200_000_000, currency: .krw))
        // 다음 점부터는 점에 이미 들어 있다 — 두 번 더하지 않는다
        #expect(result.nominal(at: date("2026-02-05"), calendar: calendar) == Money(200_000_000, currency: .krw))
    }

    @Test("한 달 일찍 점에 들어간 목돈은 날짜가 오기 전까지 뺀다")
    func nominalBetweenPointsHoldsBackEarlyEvent() {
        // 01-01 → 02-20 은 내림해 1개월 — 02-01 점에 들어간다.
        var plan = input(years: 1, start: 100_000_000, monthly: 0, returnBP: 0)
        plan.cashEvents = [
            CashEventInput(date: date("2026-02-20"), amount: Money(100_000_000, currency: .krw))
        ]
        let result = Projection.run(plan, calendar: calendar)
        #expect(result.nominal(at: date("2026-02-10"), calendar: calendar) == Money(100_000_000, currency: .krw))
        #expect(result.nominal(at: date("2026-02-25"), calendar: calendar) == Money(200_000_000, currency: .krw))
    }

    @Test("기간 밖의 목돈은 무시한다")
    func cashEventOutOfRange() {
        var late = input(years: 5, start: 100_000_000, monthly: 0, returnBP: 800)
        late.cashEvents = [
            CashEventInput(date: date("2040-01-01"), amount: Money(500_000_000, currency: .krw))
        ]
        let plain = Projection.run(input(years: 5, start: 100_000_000, monthly: 0, returnBP: 800),
                                   calendar: calendar)
        #expect(Projection.run(late, calendar: calendar).last?.nominal == plain.last?.nominal)
    }

    @Test("연도별 결산이 앞뒤로 이어진다")
    func yearSummaries() {
        let result = Projection.run(input(years: 5, start: 100_000_000, monthly: 1_000_000, returnBP: 800),
                                    calendar: calendar)
        #expect(!result.years.isEmpty)

        // 연말 잔고 = 연초 + 적립 + 목돈 + 수익. 정의상 항상 맞아야 한다.
        var previous = Money(100_000_000, currency: .krw)
        for year in result.years {
            #expect(previous + year.contributed + year.cashEvents + year.gain == year.endBalance)
            previous = year.endBalance
        }
        #expect(result.years.last?.endBalance == result.last?.nominal)
    }

    @Test("수익이 적립금을 넘어서는 해를 찾는다")
    func returnsExceedContribution() {
        let result = Projection.run(input(years: 20, start: 100_000_000, monthly: 1_000_000, returnBP: 800),
                                    calendar: calendar)
        let crossing = result.milestone(.returnsExceedContribution)
        #expect(crossing != nil)
        // 2026-01 시작이면 2029년에 복리가 내 손을 앞지른다.
        // 첫 해(2026)는 11개월짜리 부분 연도라 판정에서 빼기 때문에,
        // 12개월 블록으로 세는 "4년차"와는 한 해 어긋난다. 달력 연도가 기준이다.
        #expect(crossing?.year == 2029)
    }

    // 목표는 오늘 돈이다 (194번 E3). 수익 0% · 적립 0 이면 액면가는 내내 1억이다.
    // 물가 0% 면 오늘 돈도 1억이라 첫 해에 닿고, 물가 3% 면 오늘 돈은 첫 달부터
    // 1억 아래라 끝내 못 닿는다 — 예전 식(액면가)은 둘 다 2026 이었다.
    @Test("목표 달성은 오늘 돈으로 잰다")
    func targetIsTodaysMoney() {
        var flat = input(years: 5, start: 100_000_000, monthly: 0, returnBP: 0)
        flat.targetAmount = Money(100_000_000, currency: .krw)
        #expect(Projection.run(flat, calendar: calendar).milestone(.targetReached)?.year == 2026)

        var inflated = input(years: 5, start: 100_000_000, monthly: 0, returnBP: 0, inflationBP: 300)
        inflated.targetAmount = Money(100_000_000, currency: .krw)
        let result = Projection.run(inflated, calendar: calendar)
        #expect(result.last?.nominal == Money(100_000_000, currency: .krw))
        #expect(result.milestone(.targetReached) == nil)
    }

    // 바닥난 뒤 못 꺼낸 인출은 인출이 아니다 (194번 E5). 1억 · 수익 0% · 물가 0%,
    // 2027-01 부터 월 500만 → 2027 년 6,000만, 2028 년은 남은 4,000만(8달)만 꺼내고 바닥.
    // 수익률이 0 이니 어느 해든 수익은 0 이어야 한다 — 예전 식은 2028 +2,000만 · 2029 +6,000만.
    @Test("고갈 뒤에는 실제로 꺼낸 만큼만 인출로 센다")
    func withdrawalsStopAtDepletion() {
        var retiring = input(years: 4, start: 100_000_000, monthly: 0, returnBP: 0)
        retiring.retirementDate = date("2026-12-31")
        retiring.monthlyRetirementSpending = Money(5_000_000, currency: .krw)
        retiring.postRetirementReturn = Ratio(basisPoints: 0)
        let result = Projection.run(retiring, calendar: calendar)

        for summary in result.years {
            #expect(summary.gain == Money(0, currency: .krw), "\(summary.year) 수익")
        }
        #expect(result.years.first { $0.year == 2027 }?.withdrawn == Money(60_000_000, currency: .krw))
        #expect(result.years.first { $0.year == 2028 }?.withdrawn == Money(40_000_000, currency: .krw))
        #expect(result.years.first { $0.year == 2029 }?.withdrawn == Money(0, currency: .krw))
    }

    // 큰 지출이 투자자산보다 크면 (194번 E7). 투자 5천만 · 보증금 3억, 2월에 −1억.
    // 투자는 0, 모자란 5천만은 보증금에서 → 2억 5천만. 투자가 0 이라 8% 가 붙을 것이 없고
    // 보증금은 0% 라 끝까지 2억 5천만이다. 예전 식은 −5천만을 8% 빚으로 굴려 약 2.38억이었다.
    @Test("음수 목돈이 투자자산보다 크면 다른 덩어리에서 메운다 — 빚으로 굴리지 않는다")
    func shortfallIsCoveredNotCompounded() {
        let start = date("2026-01-01")
        var spending = ProjectionInput(
            startDate: start,
            endDate: calendar.date(byAdding: .year, value: 3, to: start)!,
            buckets: [
                BalanceBucket(profile: .investment, amount: Money(50_000_000, currency: .krw),
                              annualReturn: Ratio(basisPoints: 800)),
                BalanceBucket(profile: .fixed, amount: Money(300_000_000, currency: .krw),
                              annualReturn: .zero, followsPlanRate: false)
            ],
            monthlyContribution: Money(0, currency: .krw),
            annualReturn: Ratio(basisPoints: 800)
        )
        spending.cashEvents = [CashEventInput(date: date("2026-02-15"),
                                              amount: Money(-100_000_000, currency: .krw))]
        let result = Projection.run(spending, calendar: calendar)
        #expect(result.last?.nominal == Money(250_000_000, currency: .krw))
    }

    @Test("목표를 넘기지 못하면 마일스톤도 없다")
    func targetNotReached() {
        var modest = input(years: 5, start: 10_000_000, monthly: 200_000, returnBP: 500)
        modest.targetAmount = Money(10_000_000_000, currency: .krw)
        let result = Projection.run(modest, calendar: calendar)

        #expect(result.last?.nominal == Money(26_380_819, currency: .krw))
        #expect(result.milestone(.targetReached) == nil)   // 100억은 못 넘긴다
        #expect(result.milestone(.doubled)?.year == 2029)  // 두 배는 넘긴다
    }

    @Test("아슬아슬하게 못 넘기면 마일스톤도 없다")
    func doubledNotReached() {
        // 월 10만이면 5년 뒤 19,571,813원. 두 배(2,000만)에 42만원 모자란다.
        // 처음에 "당연히 두 배 되겠지" 하고 적었다가 틀렸던 자리다.
        let tight = input(years: 5, start: 10_000_000, monthly: 100_000, returnBP: 500)
        let result = Projection.run(tight, calendar: calendar)
        #expect(result.last?.nominal == Money(19_571_813, currency: .krw))
        #expect(result.milestone(.doubled) == nil)
    }

    @Test("빚에서 시작하면 `자산 2배` 마일스톤이 없다 (199번 B5)")
    func doubledNeedsPositiveStart() {
        // 예전에는 -1,000만의 "2배" 가 -2,000만이라 첫해에 이미 넘은 것으로 나왔다.
        let indebted = input(years: 5, start: -10_000_000, monthly: 1_000_000, returnBP: 500)
        let result = Projection.run(indebted, calendar: calendar)
        #expect(result.milestone(.doubled) == nil)
    }

    @Test("연도로 지점을 찾을 수 있다 — 로드맵 타임라인이 쓴다")
    func pointInYear() {
        let result = Projection.run(input(years: 5, start: 100_000_000, monthly: 0, returnBP: 800),
                                    calendar: calendar)
        let year2029 = result.point(inYear: 2029, calendar: calendar)
        #expect(year2029 != nil)
        #expect(result.point(inYear: 2099, calendar: calendar) == nil)
    }
}

// MARK: - 은퇴 이후

/// 노후 준비 앱인데 은퇴 이후가 비어 있으면 절반만 만든 것이다.
/// 여기 숫자는 전부 파이썬으로 따로 굴려 대조했다.
@Suite("Projection — 은퇴 후 인출")
struct RetirementDrawdownTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    private func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: text)!
    }

    /// 은퇴 즉시 인출을 시작하는 40년짜리 입력.
    private func drawdown(
        start: Int = 1_000_000_000,
        spending: Int,
        incomes: [IncomeStreamInput] = []
    ) -> ProjectionInput {
        let begin = date("2026-01-01")
        return ProjectionInput(
            startDate: begin,
            endDate: calendar.date(byAdding: .year, value: 40, to: begin)!,
            startingBalance: Money(start, currency: .krw),
            monthlyContribution: .zero(.krw),
            annualReturn: Ratio(basisPoints: 500),
            inflation: Ratio(basisPoints: 200),
            retirementDate: begin,
            monthlyRetirementSpending: Money(spending, currency: .krw),
            incomes: incomes
        )
    }

    private func income(_ amount: Int, from year: Int, linked: Bool = true) -> IncomeStreamInput {
        IncomeStreamInput(label: "연금", monthlyAmount: Money(amount, currency: .krw),
                          startYear: year, endYear: nil, isInflationLinked: linked)
    }

    @Test("생활비를 안 넣으면 인출하지 않는다 — 예전 동작 그대로다")
    func noSpendingNoWithdrawal() {
        let result = Projection.run(drawdown(spending: 0), calendar: calendar)
        #expect(result.depletion == nil)
        #expect(result.last?.nominal == Money(7_039_988_676, currency: .krw))
    }

    @Test("은퇴 뒤에는 은퇴 후 수익률로 굴린다 — 낮추면 더 일찍 바닥난다")
    func postRetirementReturnApplies() {
        // 파이썬 대조 (Tools/verify/projection_model.py 와 같은 공식, 인출 포함):
        //   10억 · 월 500만(오늘 돈) · 물가 2% · 은퇴 = 시작
        //   은퇴 후 5% (annualReturn 과 같음) → 2048-10 바닥 (기존 테스트와 동일)
        //   은퇴 후 2%                          → 2042-09 바닥
        //   은퇴 후 8%                          → 안 바닥남, 40년 뒤 1,155,046,903
        var slower = drawdown(spending: 5_000_000)
        slower.postRetirementReturn = Ratio(basisPoints: 200)
        #expect(Projection.run(slower, calendar: calendar).depletion == date("2042-09-01"))

        var faster = drawdown(spending: 5_000_000)
        faster.postRetirementReturn = Ratio(basisPoints: 800)
        let fast = Projection.run(faster, calendar: calendar)
        #expect(fast.depletion == nil)
        #expect(fast.last?.nominal == Money(1_155_046_903, currency: .krw))

        // nil 이면 은퇴 전과 같다 — 예전 결과 그대로.
        var same = drawdown(spending: 5_000_000)
        same.postRetirementReturn = Ratio(basisPoints: 500)
        #expect(Projection.run(same, calendar: calendar).depletion
                == Projection.run(drawdown(spending: 5_000_000), calendar: calendar).depletion)
    }

    @Test("은퇴 전에는 은퇴 후 수익률이 안 걸린다 — 은퇴 시점에서 속도가 바뀐다")
    func postRetirementReturnStartsAtRetirement() {
        // 1억 · 적립 없음 · 10년 · 은퇴는 5년째. 앞 60개월 8%, 뒤 60개월 2%.
        // 파이썬 대조: 162,225,690 (10년 내내 8% 면 215,892,496)
        let begin = date("2026-01-01")
        let input = ProjectionInput(
            startDate: begin,
            endDate: calendar.date(byAdding: .year, value: 10, to: begin)!,
            startingBalance: Money(100_000_000, currency: .krw),
            monthlyContribution: .zero(.krw),
            annualReturn: Ratio(basisPoints: 800),
            retirementDate: calendar.date(byAdding: .year, value: 5, to: begin)!,
            postRetirementReturn: Ratio(basisPoints: 200)
        )
        #expect(Projection.run(input, calendar: calendar).last?.nominal
                == Money(162_225_690, currency: .krw))

        // 계좌에 따로 적은 덩어리는 은퇴 뒤에도 제 속도다.
        let custom = BalanceBucket(profile: .investment, amount: Money(1, currency: .krw),
                                   annualReturn: Ratio(basisPoints: 300), followsPlanRate: false)
        #expect(input.postRetirementRate(for: custom) == Ratio(basisPoints: 300))
        #expect(input.postRetirementRate(for: input.buckets[0]) == Ratio(basisPoints: 200))
    }

    @Test("꺼내 쓰면 언젠가 바닥난다")
    func depletes() {
        // 10억에서 월 500만(오늘 돈)을 꺼내면 273개월 뒤 바닥난다.
        // 물가 2%를 태우므로 생활비는 해마다 커진다 — 그래서 22.8년이다.
        let result = Projection.run(drawdown(spending: 5_000_000), calendar: calendar)
        #expect(result.depletion == date("2048-10-01"))
        #expect(result.last?.nominal == .zero(.krw))
    }

    @Test("연금이 있으면 그만큼만 꺼낸다")
    func pensionReducesWithdrawal() {
        // 생활비 500만 − 연금 200만 = 순인출 300만. 40년을 버티고도 10.2억이 남는다.
        let result = Projection.run(
            drawdown(spending: 5_000_000, incomes: [income(2_000_000, from: 2026)]),
            calendar: calendar
        )
        #expect(result.depletion == nil)
        #expect(result.last?.nominal == Money(1_021_954_446, currency: .krw))
    }

    @Test("물가연동이 안 되는 연금은 갈수록 힘이 빠진다")
    func fixedPensionErodes() {
        // 같은 200만이라도 액면가가 고정이면 오늘 돈으로는 계속 줄어든다.
        // 40년이면 버티느냐 바닥나느냐가 갈린다 — 이 차이를 안 보여주면 거짓말이다.
        let linked = Projection.run(
            drawdown(spending: 5_000_000, incomes: [income(2_000_000, from: 2026, linked: true)]),
            calendar: calendar
        )
        let fixed = Projection.run(
            drawdown(spending: 5_000_000, incomes: [income(2_000_000, from: 2026, linked: false)]),
            calendar: calendar
        )
        #expect(linked.depletion == nil)
        #expect(fixed.depletion == date("2065-12-01"))
    }

    @Test("연금이 생활비보다 많아도 자산이 늘지는 않는다")
    func surplusIsNotSaved() {
        // 남는 연금을 자산에 더하면 은퇴 후 저축을 가정하는 셈이다.
        // 여기서 낙관을 더할 이유가 없다 — 인출 0과 결과가 같아야 한다.
        let surplus = Projection.run(
            drawdown(spending: 1_000_000, incomes: [income(3_000_000, from: 2026)]),
            calendar: calendar
        )
        let none = Projection.run(drawdown(spending: 0), calendar: calendar)
        #expect(surplus.last?.nominal == none.last?.nominal)
    }

    @Test("아직 시작 안 한 연금은 세지 않는다")
    func pensionStartYear() {
        // 2040년부터 나오는 연금은 그때까지 아무 도움이 안 된다. 바닥나는 것을
        // 막지는 못하고 8년쯤 늦출 뿐이다 — 처음에 "연금이 있으니 버티겠지" 하고
        // 적었다가 둘 다 0으로 끝나는 것을 파이썬으로 확인하고 고친 자리다.
        let later = Projection.run(
            drawdown(spending: 5_000_000, incomes: [income(2_000_000, from: 2040)]),
            calendar: calendar
        )
        let never = Projection.run(drawdown(spending: 5_000_000), calendar: calendar)

        #expect(never.depletion == date("2048-10-01"))
        #expect(later.depletion == date("2056-02-01"))
        #expect(later.depletion! > never.depletion!)
    }

    @Test("연말 결산은 인출까지 세어야 앞뒤가 맞는다")
    func yearIdentityWithWithdrawal() {
        let result = Projection.run(
            drawdown(spending: 3_000_000, incomes: [income(1_000_000, from: 2026)]),
            calendar: calendar
        )
        var previous = Money(1_000_000_000, currency: .krw)
        for year in result.years {
            // 연말 = 연초 + 적립 + 목돈 + 수익 − 인출. 정의상 항상 맞아야 한다.
            #expect(previous + year.contributed + year.cashEvents + year.gain - year.withdrawn
                    == year.endBalance)
            previous = year.endBalance
        }
        #expect(result.years.contains { !$0.withdrawn.isZero })
    }

    @Test("적립 구간과 인출 구간이 한 궤적에 이어진다")
    func twoPhases() {
        let begin = date("2026-01-01")
        let input = ProjectionInput(
            startDate: begin,
            endDate: calendar.date(byAdding: .year, value: 40, to: begin)!,
            startingBalance: Money(100_000_000, currency: .krw),
            monthlyContribution: Money(2_000_000, currency: .krw),
            annualReturn: Ratio(basisPoints: 500),
            inflation: Ratio(basisPoints: 200),
            retirementDate: calendar.date(byAdding: .year, value: 20, to: begin)!,
            monthlyRetirementSpending: Money(4_000_000, currency: .krw),
            incomes: [income(1_500_000, from: 2046)]
        )
        let result = Projection.run(input, calendar: calendar)

        // 정점은 은퇴 직후가 아니라 한참 뒤(2056)에 온다. 처음에는 수익이
        // 순인출보다 커서 계속 오르다가, 물가가 생활비를 밀어 올리면서 꺾인다.
        // "은퇴하면 바로 줄어든다"는 직관이 틀리는 자리다.
        let peak = result.points.map(\.nominal).max()!
        #expect(result.last?.nominal == Money(1_065_867_606, currency: .krw))
        #expect(result.last!.nominal < peak)
        #expect(result.depletion == nil)
    }
}

// MARK: - 수익률 프로필

/// 순자산을 통째로 한 수익률에 굴리던 것을 덩어리로 나눴다
/// (docs/08-feedback.md 11번).
///
/// **기댓값은 파이썬으로 따로 계산해 대조했다** (CLAUDE.md 규칙).
/// 월마다 은행가 반올림이 들어가서 `1억 × 1.08¹⁰` 같은 손 계산과는 어긋난다.
@Suite("Projection — 수익률 프로필")
struct ReturnProfileTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    private func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: text)!
    }

    private func bucket(_ profile: ReturnProfile, _ amount: Int, _ bp: Int) -> BalanceBucket {
        BalanceBucket(profile: profile,
                      amount: Money(amount, currency: .krw),
                      annualReturn: Ratio(basisPoints: bp))
    }

    private func input(years: Int, buckets: [BalanceBucket],
                       monthly: Int = 0, returnBP: Int = 800) -> ProjectionInput {
        ProjectionInput(
            startDate: date("2026-01-01"),
            endDate: calendar.date(byAdding: .year, value: years, to: date("2026-01-01"))!,
            buckets: buckets,
            monthlyContribution: Money(monthly, currency: .krw),
            annualReturn: Ratio(basisPoints: returnBP)
        )
    }

    @Test("덩어리마다 자기 속도로 자란다")
    func eachBucketGrowsAtItsOwnRate() {
        let result = Projection.run(
            input(years: 10, buckets: [
                bucket(.investment, 100_000_000, 800),
                bucket(.lowYield, 50_000_000, 200),
                bucket(.fixed, 200_000_000, 0)
            ]),
            calendar: calendar
        )
        // 215,892,496 + 60,949,720 + 200,000,000
        #expect(result.last?.nominal == Money(476_842_216, currency: .krw))
    }

    @Test("전월세보증금은 23년이 지나도 그대로다 — 이 항목의 요지다")
    func fixedBucketDoesNotGrow() {
        let result = Projection.run(
            input(years: 23, buckets: [bucket(.fixed, 200_000_000, 0)]),
            calendar: calendar
        )
        #expect(result.last?.nominal == Money(200_000_000, currency: .krw))

        // 예전처럼 전액을 8% 로 굴리면 11.7억이 됐다. 그 차이가 이 변경의 이유다.
        let asInvestment = Projection.run(
            input(years: 23, buckets: [bucket(.investment, 200_000_000, 800)]),
            calendar: calendar
        )
        #expect(asInvestment.last?.nominal == Money(1_174_292_735, currency: .krw))
    }

    @Test("덩어리를 안 나누면 전액이 투자자산이다 — 예전 동작 그대로다")
    func legacyInitIsAllInvestment() {
        let legacy = ProjectionInput(
            startDate: date("2026-01-01"),
            endDate: calendar.date(byAdding: .year, value: 10, to: date("2026-01-01"))!,
            startingBalance: Money(100_000_000, currency: .krw),
            monthlyContribution: .zero(.krw),
            annualReturn: Ratio(basisPoints: 800)
        )
        #expect(legacy.buckets.count == 1)
        #expect(legacy.buckets[0].profile == .investment)
        #expect(legacy.startingBalance == Money(100_000_000, currency: .krw))
        #expect(Projection.run(legacy, calendar: calendar).last?.nominal
                == Money(215_892_496, currency: .krw))
    }

    @Test("투자자산 덩어리가 없어도 적립은 0%로 굴지 않는다")
    func contributionsLandInTheInvestmentBucket() {
        // 전월세보증금만 있는 초기 상태. 투자자산 덩어리가 없으면 적립이 고정
        // 덩어리로 들어가 한 푼도 안 불어난다. 그래서 빈 투자자산을 만들어 둔다.
        let onlyFixed = input(years: 1, buckets: [bucket(.fixed, 0, 0)], monthly: 1_000_000)
        #expect(onlyFixed.buckets.contains { $0.profile == .investment })

        let result = Projection.run(onlyFixed, calendar: calendar)
        // 월 100만을 열두 번 넣고 연 8% 로 굴린 값. 원금 1,200만보다 크다.
        #expect(result.last?.nominal == Money(12_513_886, currency: .krw))
    }

    @Test("적립은 계좌에 따로 적은 낮은 수익률 덩어리가 아니라 계획 수익률 덩어리로 간다")
    func contributionsFollowThePlanRateBucket() {
        // **실제로 났던 버그다** (docs/08-feedback.md 63번). 계좌 하나에 2% 를
        // 따로 적으면 그 덩어리가 앞에 오고(오름차순), 적립 전액이 2% 로 굴렀다.
        // 그래서 시뮬레이션의 `계획대로 · 연 8%` 가 `이 설정 · 연 8%` 보다 훨씬
        // 작았다 — 같은 8% 인데 22억과 34억.
        //
        // 파이썬 대조 (Tools/verify/projection_model.py 의 run 을 덩어리마다):
        //   따로 적은 2% 계좌 1억, 12개월, 적립 없음      → 102,000,001
        //   계획 8% 덩어리 0원, 월 100만 열두 번           →  12,513,886
        //   합                                             → 114,513,887
        //   버그(적립까지 2% 덩어리로)                      → 114,129,607
        let custom = BalanceBucket(profile: .investment, amount: Money(100_000_000, currency: .krw),
                                   annualReturn: Ratio(basisPoints: 200), followsPlanRate: false)
        let planRate = BalanceBucket(profile: .investment, amount: .zero(.krw),
                                     annualReturn: Ratio(basisPoints: 800))
        let both = input(years: 1, buckets: [custom, planRate], monthly: 1_000_000)
        #expect(both.inflowIndex == 1)
        #expect(Projection.run(both, calendar: calendar).last?.nominal
                == Money(114_513_887, currency: .krw))

        // 손잡이·시나리오가 수익률을 갈아 끼워도 따로 적은 덩어리는 그대로다.
        // 그래서 손잡이를 계획 값(8%)에 두면 입력이 그대로다 — 계획대로 == 이 설정.
        let same = both.settingInvestmentReturn(Ratio(basisPoints: 800))
        #expect(same == both)
        let rosy = both.settingInvestmentReturn(Ratio(basisPoints: 2_000))
        #expect(rosy.buckets[0].annualReturn == Ratio(basisPoints: 200))
        #expect(rosy.buckets[1].annualReturn == Ratio(basisPoints: 2_000))
    }

    @Test("인출은 투자자산부터 꺼내고, 마르면 다음 덩어리로 넘어간다")
    func drawdownStartsWithInvestment() {
        let start = date("2026-01-01")
        let input = ProjectionInput(
            startDate: start,
            endDate: calendar.date(byAdding: .month, value: 3, to: start)!,
            buckets: [
                BalanceBucket(profile: .investment, amount: Money(10_000_000, currency: .krw),
                              annualReturn: .zero),
                BalanceBucket(profile: .fixed, amount: Money(20_000_000, currency: .krw),
                              annualReturn: .zero)
            ],
            monthlyContribution: .zero(.krw),
            annualReturn: .zero,
            retirementDate: start,                       // 시작하자마자 인출 구간
            monthlyRetirementSpending: Money(5_000_000, currency: .krw)
        )
        let result = Projection.run(input, calendar: calendar)

        // 1개월 투자 500만 남음 · 2개월 투자 0 · 3개월 고정에서 500만 빠져 1,500만
        #expect(result.last?.nominal == Money(15_000_000, currency: .krw))
        // 투자자산이 마른 것이지 전체가 바닥난 것은 아니므로 고갈이 아니다.
        #expect(result.depletion == nil)
    }

    @Test("계좌 종류가 프로필을 정한다")
    func accountKindMapsToProfile() {
        #expect(AccountKind.general.returnProfile == .investment)
        #expect(AccountKind.irp.returnProfile == .investment)
        #expect(AccountKind.deposit.returnProfile == .lowYield)
        #expect(AccountKind.insurance.returnProfile == .lowYield)
        #expect(AccountKind.realEstate.returnProfile == .realEstate)
        #expect(AccountKind.leaseDeposit.returnProfile == .fixed)
        #expect(AccountKind.receivable.returnProfile == .fixed)
        // 받을 돈은 자산이지만 굴러가는 돈이 아니다.
        #expect(AccountKind.receivable.countsAsInvestable == false)
        #expect(AccountKind.receivable.isLiability == false)
    }

    @Test("계좌 종류가 점검 주기 기본값도 정한다")
    func accountKindMapsToCadence() {
        #expect(AccountKind.general.defaultCadence == .weekly)
        #expect(AccountKind.insurance.defaultCadence == .monthly)
        #expect(AccountKind.leaseDeposit.defaultCadence == .fixed)
        #expect(AccountKind.receivable.defaultCadence == .fixed)
    }
}

// MARK: - 수익 > 연봉

/// 로드맵의 뼈대 여섯 칸 중 하나 (docs/08-feedback.md 5번).
/// **기댓값은 파이썬으로 따로 계산해 대조했다** (CLAUDE.md 규칙).
@Suite("Projection — 수익 > 연봉 마일스톤")
struct SalaryMilestoneTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    private func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: text)!
    }

    private func input(years: Int, start: Int, incomeMinor: Int, growthBP: Int = 0) -> ProjectionInput {
        ProjectionInput(
            startDate: date("2026-01-01"),
            endDate: calendar.date(byAdding: .year, value: years, to: date("2026-01-01"))!,
            startingBalance: Money(start, currency: .krw),
            monthlyContribution: .zero(.krw),
            annualReturn: Ratio(basisPoints: 800),
            annualContributionGrowth: Ratio(basisPoints: growthBP),
            annualIncome: incomeMinor > 0 ? Money(incomeMinor, currency: .krw) : nil
        )
    }

    @Test("한 해 수익이 연봉을 넘어선 첫 해를 찾는다")
    func findsTheYear() {
        let result = Projection.run(input(years: 5, start: 1_000_000_000,
                                          incomeMinor: 36_000_000), calendar: calendar)
        let hit = result.milestone(.returnsExceedSalary)
        // 2026년은 부분 연도라 뺀다. 2027년 수익 85,847,653 이 연봉 3,600만을 넘는다.
        #expect(hit?.year == 2027)
        #expect(hit?.balance == Money(1_158_943_323, currency: .krw))
    }

    @Test("연봉을 안 넣으면 판단하지 않는다")
    func noIncomeNoMilestone() {
        let result = Projection.run(input(years: 5, start: 1_000_000_000, incomeMinor: 0),
                                    calendar: calendar)
        #expect(result.milestone(.returnsExceedSalary) == nil)
    }

    @Test("연봉은 가만히 있지 않는다 — 적립액 증가율과 같은 속도로 오른다")
    func salaryGrows() {
        // 연봉이 오르면 넘어서는 해가 늦어지거나 아예 안 온다.
        let flat = Projection.run(input(years: 5, start: 1_000_000_000,
                                        incomeMinor: 80_000_000), calendar: calendar)
        let rising = Projection.run(input(years: 5, start: 1_000_000_000,
                                          incomeMinor: 80_000_000, growthBP: 2_000),
                                    calendar: calendar)
        let flatYear = flat.milestone(.returnsExceedSalary)?.year
        let risingYear = rising.milestone(.returnsExceedSalary)?.year
        #expect(flatYear != nil)
        #expect(risingYear == nil || risingYear! >= flatYear!)
    }
}
