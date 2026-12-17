import Foundation

/// 결정론적 프로젝션의 입력.
///
/// 몬테카를로(신뢰구간 밴드)는 이 위에 얹는다. 먼저 중앙값 한 줄을 정확히 그린다.
/// 특정 시점의 큰 자금 이동. 전월세보증금 전환, 퇴직금 유입, 주택 구입 같은 것들.
///
/// 23년 복리에서 목돈 하나가 결과를 크게 바꾼다 — 1억이 9년 굴러 2억이 된다.
/// 이걸 빼놓고 그린 궤적은 궤적이 아니다.
public struct CashEventInput: Sendable, Hashable {
    public var date: Date
    /// 부호로 방향을 표현한다. 양수는 유입, 음수는 유출.
    public var amount: Money
    public var label: String

    public init(date: Date, amount: Money, label: String = "") {
        self.date = date
        self.amount = amount
        self.label = label
    }
}

/// 은퇴 후 들어오는 소득. 국민연금 · 퇴직연금 · 개인연금 · 임대소득.
///
/// **금액은 오늘 돈 기준으로 적는다.** "65세부터 월 150만원"이라고 할 때
/// 그 150만원은 지금 물가로 말한 것이지, 20년 뒤의 액면가가 아니다.
/// 물가연동 여부를 따로 두는 이유는 국민연금은 연동되고 확정 개인연금은
/// 안 되기 때문이다 — 이 차이가 30년이면 결과를 절반으로 가른다.
public struct IncomeStreamInput: Sendable, Hashable {
    public var label: String
    /// 오늘 돈 기준 월 수령액.
    public var monthlyAmount: Money
    public var startYear: Int
    /// nil 이면 종신.
    public var endYear: Int?
    /// 물가에 연동되는가. 국민연금은 true, 확정형 개인연금은 false.
    public var isInflationLinked: Bool

    public init(
        label: String = "",
        monthlyAmount: Money,
        startYear: Int,
        endYear: Int? = nil,
        isInflationLinked: Bool = true
    ) {
        self.label = label
        self.monthlyAmount = monthlyAmount
        self.startYear = startYear
        self.endYear = endYear
        self.isInflationLinked = isInflationLinked
    }

    func isActive(inYear year: Int) -> Bool {
        year >= startYear && (endYear.map { year <= $0 } ?? true)
    }
}

/// 프로필이 같은 돈 한 덩어리.
///
/// 순자산을 통째로 한 수익률에 굴리면 전월세보증금까지 복리로 불어난다
/// (docs/08-feedback.md 11번). 그래서 덩어리로 나눠 각자의 속도로 굴린다.
public struct BalanceBucket: Sendable, Hashable {
    public var profile: ReturnProfile
    public var amount: Money
    public var annualReturn: Ratio
    /// **계획의 수익률을 따르는 덩어리인가.** 계좌에 "이 계좌만 따로 정하기" 로
    /// 수익률을 적으면 `false` 다 — 그 덩어리는 시뮬레이션 손잡이와 네 시나리오가
    /// 수익률을 갈아 끼울 때 **건드리지 않고**, 적립도 그리로 가지 않는다
    /// (docs/08-feedback.md 63번).
    public var followsPlanRate: Bool

    public init(profile: ReturnProfile, amount: Money, annualReturn: Ratio,
                followsPlanRate: Bool = true) {
        self.profile = profile
        self.amount = amount
        self.annualReturn = annualReturn
        self.followsPlanRate = followsPlanRate
    }
}

public struct ProjectionInput: Sendable, Hashable {
    public var startDate: Date
    public var endDate: Date
    /// 프로필별로 나뉜 시작 잔고. 적립과 목돈은 투자자산 덩어리로 들어가고,
    /// 은퇴 후 인출은 투자자산부터 꺼낸다.
    public var buckets: [BalanceBucket]
    public var monthlyContribution: Money
    public var annualReturn: Ratio
    /// **은퇴 뒤의 기대수익률** (docs/08-feedback.md 67번). 은퇴하면 안전자산
    /// 비중을 높여 수익률이 내려간다 — 8% 로 계속 굴리면 인출해도 자산이
    /// 늘기만 하는 그림이 된다. 계획 수익률을 따르는 투자 덩어리만 은퇴 뒤
    /// 이 값으로 바뀐다. `nil` 이면 은퇴 전과 같다.
    public var postRetirementReturn: Ratio?
    /// 적립액의 연 증가율 (연봉 상승률).
    public var annualContributionGrowth: Ratio
    public var inflation: Ratio
    public var cashEvents: [CashEventInput]
    /// 마일스톤 판정에 쓴다. nil이면 목표 도달을 찾지 않는다.
    /// **오늘 돈 기준이다** — 예상의 실질 값과 견준다 (194번 E3).
    public var targetAmount: Money?
    /// 오늘 돈 기준 연 소득. `수익 > 연봉` 마일스톤에만 쓴다.
    /// 0이면 그 마일스톤을 찾지 않는다.
    public var annualIncome: Money

    /// 은퇴 시점. 이 날짜까지는 적립하고, 이후로는 인출한다.
    ///
    /// `endDate` 와 같으면(기본값) 은퇴 이후를 그리지 않는다 — 예전 동작 그대로다.
    /// `endDate` 를 더 뒤로 두면 그 사이가 인출 구간이 된다.
    public var retirementDate: Date
    /// 은퇴 후 월 생활비. **오늘 돈 기준**으로 적는다. 0이면 인출하지 않는다.
    public var monthlyRetirementSpending: Money
    /// 은퇴 후 소득. 생활비에서 이만큼을 뺀 나머지를 자산에서 꺼낸다.
    public var incomes: [IncomeStreamInput]
    /// **출발 뒤에 적립 금액을 고친 날들** (288번). 계획선만 넘긴다 — 지금에서 출발하는 궤적은 비워 둔다.
    ///
    /// 그날 이후 첫 적립부터 새 금액을 넣고, **그때부터 열두 달 뒤에** 증가율만큼 올린다(증가율 시계가 다시 돈다).
    /// 그래서 증가율만큼 제때 올린 것을 적어도 선은 그대로다. 출발일까지의 날짜는 출발 금액을 갈아 끼운다.
    public var contributionSteps: [ContributionStep] = []

    /// **이 입력을 굴려도 되나** (159번). 금액 한 칸이라도 한계를 넘으면
    /// 굴리지 않는다 — `Money` 는 넘치면 즉시 실패하고, 그 실패는 화면이
    /// 아니라 앱을 멈춘다. 멈추기 전에 돌아선다.
    public var isWithinSafeRange: Bool {
        var amounts = buckets.map(\.amount.minorUnits)
        amounts.append(monthlyContribution.minorUnits)
        amounts.append(monthlyRetirementSpending.minorUnits)
        amounts.append(annualIncome.minorUnits)
        if let targetAmount { amounts.append(targetAmount.minorUnits) }
        amounts.append(contentsOf: cashEvents.map(\.amount.minorUnits))
        amounts.append(contentsOf: incomes.map(\.monthlyAmount.minorUnits))
        amounts.append(contentsOf: contributionSteps.map(\.monthly.minorUnits))
        return amounts.allSatisfy(MoneyLimits.isWithinRange)
    }

    /// 모든 덩어리의 합. 화면이 읽는 "지금 얼마" 는 여전히 이 값이다.
    public var startingBalance: Money {
        guard let first = buckets.first else { return .zero(.krw) }
        return buckets.dropFirst().reduce(first.amount) { $0 + $1.amount }
    }

    /// 투자 수익률을 갈아 끼운 사본.
    ///
    /// **`annualReturn` 만 바꾸면 아무 일도 일어나지 않는다.** 굴리는 것은
    /// 덩어리마다 들고 있는 `bucket.annualReturn` 이라, 계산은 그쪽만 읽는다.
    /// 이걸 모르고 `annualReturn` 만 바꾼 코드가 실제로 있었고, 시뮬레이션의
    /// 세 시나리오가 **전부 같은 금액**으로 나왔다 (docs/08-feedback.md 34번).
    ///
    /// 바꾸는 것은 **계획 수익률을 따르는 투자자산 덩어리뿐**이다. 전월세보증금·
    /// 받을 돈은 자라지 않는 돈이고, 예적금·부동산은 자기 속도가 따로 있다 (11번).
    /// 계좌에 따로 적은 수익률(`followsPlanRate == false`)도 그대로 둔다 — 그래야
    /// 손잡이를 계획 값에 두면 `계획대로` 와 `이 설정` 이 같은 금액이 된다 (63번).
    public func settingInvestmentReturn(_ rate: Ratio) -> ProjectionInput {
        var copy = self
        copy.annualReturn = rate
        for index in copy.buckets.indices
        where copy.buckets[index].profile == .investment && copy.buckets[index].followsPlanRate {
            copy.buckets[index].annualReturn = rate
        }
        return copy
    }

    /// 이 덩어리가 은퇴 뒤에 굴 속도. 계획 수익률을 따르는 투자 덩어리만
    /// `postRetirementReturn` 으로 바뀌고, 나머지는 제 속도 그대로다.
    public func postRetirementRate(for bucket: BalanceBucket) -> Ratio {
        guard let post = postRetirementReturn,
              bucket.profile == .investment, bucket.followsPlanRate else { return bucket.annualReturn }
        return post
    }

    /// **적립과 목돈이 들어가는 덩어리.** 계획 수익률을 따르는 투자자산이 먼저다.
    /// 예전에는 "첫 투자자산" 이었는데, 덩어리가 수익률 오름차순이라 계좌에
    /// 따로 적은 **낮은** 수익률의 덩어리가 앞에 오면 적립 전액이 그 속도로
    /// 굴렀다 — `계획대로 22억 · 이 설정 34억` 이 그렇게 났다 (63번).
    public var inflowIndex: Int {
        buckets.firstIndex { $0.profile == .investment && $0.followsPlanRate }
            ?? buckets.firstIndex { $0.profile == .investment }
            ?? 0
    }

    /// 덩어리를 나누지 않는 경우. **전액을 투자자산으로 본다** — 예전 동작 그대로다.
    public init(
        startDate: Date,
        endDate: Date,
        startingBalance: Money,
        monthlyContribution: Money,
        annualReturn: Ratio,
        annualContributionGrowth: Ratio = .zero,
        inflation: Ratio = .zero,
        cashEvents: [CashEventInput] = [],
        targetAmount: Money? = nil,
        annualIncome: Money? = nil,
        retirementDate: Date? = nil,
        monthlyRetirementSpending: Money? = nil,
        incomes: [IncomeStreamInput] = [],
        postRetirementReturn: Ratio? = nil
    ) {
        self.init(
            startDate: startDate,
            endDate: endDate,
            buckets: [BalanceBucket(profile: .investment,
                                    amount: startingBalance,
                                    annualReturn: annualReturn)],
            monthlyContribution: monthlyContribution,
            annualReturn: annualReturn,
            annualContributionGrowth: annualContributionGrowth,
            inflation: inflation,
            cashEvents: cashEvents,
            targetAmount: targetAmount,
            annualIncome: annualIncome,
            retirementDate: retirementDate,
            monthlyRetirementSpending: monthlyRetirementSpending,
            incomes: incomes,
            postRetirementReturn: postRetirementReturn
        )
    }

    public init(
        startDate: Date,
        endDate: Date,
        buckets: [BalanceBucket],
        monthlyContribution: Money,
        annualReturn: Ratio,
        annualContributionGrowth: Ratio = .zero,
        inflation: Ratio = .zero,
        cashEvents: [CashEventInput] = [],
        targetAmount: Money? = nil,
        annualIncome: Money? = nil,
        retirementDate: Date? = nil,
        monthlyRetirementSpending: Money? = nil,
        incomes: [IncomeStreamInput] = [],
        postRetirementReturn: Ratio? = nil
    ) {
        self.postRetirementReturn = postRetirementReturn
        // **적립과 목돈이 들어갈 자리는 투자자산이다.** 하나도 없으면(전월세보증금만
        // 있는 초기 상태 등) 빈 덩어리를 만들어 둔다. 이게 없으면 적립이 고정
        // 덩어리로 들어가 0% 로 굴러간다.
        var resolved = buckets
        if !resolved.contains(where: { $0.profile == .investment }) {
            let currency = resolved.first?.amount.currency ?? .krw
            resolved.insert(BalanceBucket(profile: .investment,
                                          amount: .zero(currency),
                                          annualReturn: annualReturn), at: 0)
        }
        let currency = resolved[0].amount.currency
        self.retirementDate = retirementDate ?? endDate
        self.monthlyRetirementSpending = monthlyRetirementSpending ?? .zero(currency)
        self.incomes = incomes
        self.startDate = startDate
        self.endDate = endDate
        self.buckets = resolved
        self.monthlyContribution = monthlyContribution
        self.annualReturn = annualReturn
        self.annualContributionGrowth = annualContributionGrowth
        self.inflation = inflation
        self.cashEvents = cashEvents
        self.targetAmount = targetAmount
        self.annualIncome = annualIncome ?? .zero(currency)
    }
}

/// 한 해의 결산. 로드맵 타임라인과 마일스톤 판정이 이걸 읽는다.
public struct YearSummary: Sendable, Hashable {
    public let year: Int
    public let endBalance: Money
    public let contributed: Money
    public let cashEvents: Money
    /// 은퇴 후 그 해에 자산에서 꺼낸 금액. 적립 구간에는 0이다.
    public let withdrawn: Money
    /// 그 해 수익 = 연말 − 연초 − 적립 − 목돈 + 인출.
    ///
    /// 인출을 빼놓고 계산하면 은퇴 이후의 "수익"이 통째로 음수가 되어
    /// 시장이 나빴던 것처럼 보인다. 실제로는 꺼내 쓴 것이다.
    public let gain: Money
}

/// 자동으로 판정되는 교차점.
///
/// 1페이지의 "수익 > 적립금", "일하지 않아도 되는 시점" 같은 라벨이 여기서 나온다.
/// 금액보다 이 라벨이 동기를 만든다.
public enum MilestoneKind: String, Sendable, Hashable, CaseIterable {
    /// 한 해 수익이 그 해 적립금을 넘어선 첫 해. 복리가 내 손을 앞지르는 순간이다.
    case returnsExceedContribution
    /// 시작 자산의 두 배.
    case doubled
    /// 한 해 수익이 연봉을 넘어선 첫 해. **돈이 나보다 많이 버는 순간**이다.
    case returnsExceedSalary
    /// 목표 금액 도달.
    case targetReached

    public var label: String {
        switch self {
        case .returnsExceedContribution: return "수익 > 적립금"
        case .doubled: return "자산 2배"
        case .returnsExceedSalary: return "수익 > 연봉"
        case .targetReached: return "목표 달성"
        }
    }

    public var detail: String {
        switch self {
        case .returnsExceedContribution: return "복리가 적립보다 많이 번다"
        case .doubled: return "시작 자산의 두 배"
        case .returnsExceedSalary: return "돈이 나보다 많이 번다"
        case .targetReached: return "은퇴 목표 금액에 닿는다"
        }
    }
}

public struct Milestone: Sendable, Hashable {
    public let kind: MilestoneKind
    public let year: Int
    public let balance: Money
}

public struct ProjectionPoint: Sendable, Hashable {
    public let date: Date
    /// 그때의 액면가.
    public let nominal: Money
    /// 오늘 돈으로 환산한 값. 30년 뒤 59억이 지금 얼마인지가 노후 준비의 진짜 질문이다.
    public let real: Money
}

/// 목돈 하나가 궤적의 몇 번째 걸음에 들어갔나. `points[step]` 부터 그 돈을 품는다.
public struct AppliedEvent: Sendable, Hashable {
    public let step: Int
    public let date: Date
    public let amount: Money
}

public struct ProjectionResult: Sendable, Hashable {
    public let points: [ProjectionPoint]
    public let years: [YearSummary]
    public let milestones: [Milestone]
    /// 잔고가 0이 된 시점. nil 이면 기간 끝까지 버텼다.
    ///
    /// 이 앱에서 가장 무거운 숫자다. 그래서 **추정할 수 없으면 만들지 않는다** —
    /// 은퇴 후 생활비를 넣지 않으면 인출 자체를 하지 않으므로 언제나 nil 이다.
    public let depletion: Date?

    /// **입력이 이 앱이 다룰 수 있는 범위를 넘었다** (159번).
    ///
    /// 금액 한 칸이 1조를 넘으면 굴리지 않는다. 굴리면 23년 복리에서 `Int` 를
    /// 넘고, `Money` 는 넘치면 즉시 실패하도록 짜여 있다 — 그 설계는 옳으니
    /// **앞에서 멈춘다.** 화면은 이 깃발을 보고 "값이 너무 큽니다" 를 띄운다.
    public var isOutOfRange = false

    /// 목돈이 들어간 걸음과 원래 날짜 (188번). 점은 한 달에 하나라, 그 사이의
    /// 날짜를 읽을 때 "벌써 받았는데 아직 점에 안 들어간 목돈" 을 맞추려고 든다.
    public var appliedEvents: [AppliedEvent] = []

    public var first: ProjectionPoint? { points.first }

    /// **그 날의 액면가** — 점 사이를 읽을 때 목돈을 날짜대로 맞춘다 (188번).
    ///
    /// 점은 한 달에 하나다. 예전에는 그 날 이전의 마지막 점을 그대로 읽었는데,
    /// 계획선이 9/12 에서 출발하면 다음 점이 10/12 라 그 사이에 받은 퇴직금이
    /// 10/12 까지 계획 값에 안 보였다 — "계획보다 5천만(예시) 앞서 있습니다".
    /// 반대로 달 수를 내림해 한 달 일찍 점에 들어간 목돈은 날짜가 오기 전까지
    /// 뺀다. 목돈이 그 사이 번 수익은 맞추지 않는다 — 한 달 치라 작다.
    public func nominal(at date: Date, calendar: Calendar = .app) -> Money? {
        let day = calendar.startOfDay(for: date)
        guard let index = points.lastIndex(where: { $0.date <= day }) else { return nil }
        var value = points[index].nominal
        for event in appliedEvents {
            let happened = calendar.startOfDay(for: event.date) <= day
            if event.step > index && happened { value += event.amount }
            if event.step <= index && !happened { value -= event.amount }
        }
        return value
    }
    public var last: ProjectionPoint? { points.last }

    public func milestone(_ kind: MilestoneKind) -> Milestone? {
        milestones.first { $0.kind == kind }
    }

    /// 그 해에 속한 마지막 지점. 로드맵 타임라인이 연도별로 읽는다.
    public func point(inYear year: Int, calendar: Calendar = .app) -> ProjectionPoint? {
        points.last { calendar.component(.year, from: $0.date) == year }
    }
}

public enum Projection {

    /// 굴리는 도중의 한계 — 10경 원. 이걸 넘으면 결과를 내지 않고 `isOutOfRange` 로 돌아선다.
    static let runawayCeiling = 100_000_000_000_000_000

    /// 월 단위로 굴린다.
    ///
    /// 한 달의 순서는 **적립 → 수익**이다. 월초에 넣고 그 달 수익을 받는다는 뜻이다.
    /// 반대로 하면 첫 달 적립이 한 달을 놀게 되므로 이쪽이 실제에 가깝다.
    ///
    /// 은퇴 이후의 인출은 아직 다루지 않는다. 연금 소득 모델이 들어와야
    /// "생활비 − 연금"을 뺄 수 있고, 그전에 추정하면 틀린 숫자를 크게 보여주게 된다.
    /// 그래서 `endDate` 를 은퇴 시점으로 두고 거기서 멈춘다.
    public static func run(_ input: ProjectionInput, calendar: Calendar = .app) -> ProjectionResult {
        // **굴릴 수 없는 입력이면 돌아선다** (159번). 예전에는 그냥 굴리다가
        // 복리가 `Int` 를 넘는 순간 앱이 멈췄고, 그 자료가 저장돼 있으면
        // 켤 때마다 멈춰 고칠 기회조차 없었다.
        guard input.isWithinSafeRange else {
            return ProjectionResult(points: [], years: [], milestones: [],
                                    depletion: nil, isOutOfRange: true)
        }
        let base = input.startingBalance.currency
        let months = calendar.dateComponents([.month], from: input.startDate, to: input.endDate).month ?? 0
        guard months > 0 else {
            let single = ProjectionPoint(
                date: input.startDate,
                nominal: input.startingBalance,
                real: input.startingBalance
            )
            return ProjectionResult(points: [single], years: [], milestones: [], depletion: nil)
        }

        // 덩어리마다 자기 속도로 굴린다. 적립·목돈이 들어가고 인출이 먼저
        // 빠져나가는 곳은 투자자산이다.
        let growths = input.buckets.map { monthlyFactor(annual: $0.annualReturn) }
        // 은퇴 뒤에는 계획 수익률을 따르는 투자 덩어리만 은퇴 후 수익률로 (67번).
        let postGrowths = input.buckets.map { bucket in
            monthlyFactor(annual: input.postRetirementRate(for: bucket))
        }
        let order = input.buckets.indices.sorted {
            input.buckets[$0].profile.drawdownOrder < input.buckets[$1].profile.drawdownOrder
        }
        let inflowIndex = input.inflowIndex
        let inflation = monthlyFactor(annual: input.inflation)
        let contributionStep = Decimal(1) + input.annualContributionGrowth.fraction

        // 목돈은 그 달에 한 번 적용한다. 같은 달에 여러 건이면 합쳐서 넣는다.
        var eventsByMonth: [Int: Money] = [:]
        var applied: [AppliedEvent] = []
        for event in input.cashEvents {
            guard let offset = Self.eventMonth(event.date, from: input.startDate,
                                               months: months, calendar: calendar) else { continue }
            eventsByMonth[offset, default: .zero(base)] += event.amount
            applied.append(AppliedEvent(step: offset, date: event.date, amount: event.amount))
        }

        var balances = input.buckets.map(\.amount)
        var balance = input.startingBalance
        var contribution = input.monthlyContribution
        // 적립 금액을 고친 날 (288번). 같은 걸음에 둘이면 뒤의 것이 남는다.
        var stepsByMonth: [Int: Money] = [:]
        for step in input.contributionSteps.sorted(by: { $0.date < $1.date }) {
            switch Self.contributionStepMonth(step.date, from: input.startDate, calendar: calendar) {
            case .some(let month): stepsByMonth[month] = step.monthly
            case .none: contribution = step.monthly
            }
        }
        // 지금 금액으로 넣은 달 수 — 열둘이 되면 증가율만큼 올린다. 고친 날이 없으면 `month % 12 == 0` 과 같다.
        var monthsAtLevel = 0
        var deflator = Decimal(1)
        var contributedByYear: [Int: Money] = [:]
        var eventsByYear: [Int: Money] = [:]
        var withdrawnByYear: [Int: Money] = [:]
        var depletion: Date?

        var points: [ProjectionPoint] = [
            ProjectionPoint(date: input.startDate, nominal: balance, real: balance)
        ]
        points.reserveCapacity(months + 1)

        for month in 1...months {
            // **굴리다 넘칠 것 같으면 돌아선다** (크래시 전수 조사, 2026-09-29).
            // 입력 가드(`isWithinSafeRange`)는 칸 하나하나가 1조 안인지만 본다. 그런데
            // 월 적립 1조(0 을 몇 개 더 친 오타) · 적립 증가 10% · 수익률 15% · 80년이면
            // 굴리는 도중에 `Int` 를 넘어 `Decimals.roundedInt` 가 멈춘다 — 현황판이
            // 켤 때 굴리므로 159번처럼 **켤 때마다 죽는다.** 잔고나 적립이 10경을
            // 넘으면 멈춘다. 그 아래에서는 한 달에 적립을 더하고 복리를 곱해도, 덩어리를
            // 모두 더해도 `Int` 한계(약 922경)에 닿지 않는다. 현실의 가족 자산보다
            // 1억 배 넘게 크므로 정상 입력은 여기 오지 않는다.
            if balances.contains(where: { abs($0.minorUnits) > Self.runawayCeiling })
                || abs(contribution.minorUnits) > Self.runawayCeiling {
                return ProjectionResult(points: [], years: [], milestones: [],
                                        depletion: nil, isOutOfRange: true)
            }
            let date = calendar.date(byAdding: .month, value: month, to: input.startDate) ?? input.startDate
            let year = calendar.component(.year, from: date)
            let event = eventsByMonth[month] ?? .zero(base)
            if let stepped = stepsByMonth[month] {
                contribution = stepped
                monthsAtLevel = 0
            }

            if !event.isZero { eventsByYear[year, default: .zero(base)] += event }
            deflator *= inflation

            if date <= input.retirementDate {
                // 적립 구간 — 월초에 넣고 그 달 수익을 받는다.
                contributedByYear[year, default: .zero(base)] += contribution
                balances[inflowIndex] += contribution + event
                coverShortfall(&balances, at: inflowIndex, order: order, base: base)
                monthsAtLevel += 1
                if monthsAtLevel == 12 {
                    contribution = contribution.scaled(by: contributionStep)
                    monthsAtLevel = 0
                }
            } else {
                // 인출 구간 — 생활비에서 연금 소득을 뺀 나머지를 자산에서 꺼낸다.
                //
                // 생활비와 연금은 **오늘 돈 기준**으로 적혀 있으므로 그 시점의
                // 물가(deflator)를 곱해 액면가로 올린다. 이걸 빼먹으면 30년 뒤에도
                // 지금 생활비로 살 수 있다는 거짓말이 된다.
                let withdrawal = monthlyWithdrawal(input, year: year, deflator: deflator, base: base)

                balances[inflowIndex] += event
                coverShortfall(&balances, at: inflowIndex, order: order, base: base)

                // **투자자산부터 꺼낸다.** 전월세보증금은 꺼내 쓸 수 있는 돈이
                // 아니므로 마지막이다. 전부 비면 그 달이 고갈 시점이다.
                var remaining = withdrawal
                for index in order where remaining.minorUnits > 0 {
                    let take = min(balances[index].minorUnits, remaining.minorUnits)
                    guard take > 0 else { continue }
                    balances[index] -= Money(minorUnits: take, currency: base)
                    remaining -= Money(minorUnits: take, currency: base)
                }
                // **실제로 꺼낸 만큼만** 그 해 인출로 센다 (194번 E5). 바닥난 뒤 못 꺼낸
                // 몫까지 세면 "수익 = 연말 − 연초 − 적립 − 목돈 + 인출" 이 그만큼 부풀어,
                // 수익률 0% 에도 "자랄 돈" 이 생기고 가짜 `수익 > 연봉` 이 찍혔다.
                let taken = withdrawal - remaining
                if !taken.isZero { withdrawnByYear[year, default: .zero(base)] += taken }
                if remaining.minorUnits > 0, depletion == nil { depletion = date }
            }

            let factors = date <= input.retirementDate ? growths : postGrowths
            for index in balances.indices {
                balances[index] = balances[index].scaled(by: factors[index])
            }
            balance = balances.dropFirst().reduce(balances[0], +)

            points.append(ProjectionPoint(
                date: date,
                nominal: balance,
                real: balance.scaled(by: Decimal(1) / deflator)
            ))
        }

        let years = yearSummaries(
            points: points,
            startingBalance: input.startingBalance,
            contributedByYear: contributedByYear,
            eventsByYear: eventsByYear,
            withdrawnByYear: withdrawnByYear,
            base: base,
            calendar: calendar
        )

        var result = ProjectionResult(
            points: points,
            years: years,
            milestones: milestones(in: years, realEndByYear: realEndByYear(points, calendar: calendar),
                                   input: input),
            depletion: depletion
        )
        result.appliedEvents = applied
        return result
    }

    /// **고친 적립 금액을 처음 넣는 걸음** (288번). 출발일까지의 날짜면 nil — 출발 금액을 갈아 끼우라는 뜻이다.
    ///
    /// 걸음 `m` 은 `출발 + (m − 1)달` 에 넣는 적립이다(월초에 넣는다). 그래서 고친 날이 딱 그 날짜면 그 걸음부터,
    /// 달 중간이면 다음 걸음부터 새 금액이다 — 고치기 전에 이미 넣은 달은 옛 금액 그대로다.
    static func contributionStepMonth(_ date: Date, from start: Date, calendar: Calendar) -> Int? {
        let day = calendar.startOfDay(for: date)
        let origin = calendar.startOfDay(for: start)
        guard day > origin else { return nil }
        let whole = calendar.dateComponents([.month], from: origin, to: day).month ?? 0
        let boundary = calendar.date(byAdding: .month, value: whole, to: origin) ?? origin
        return calendar.startOfDay(for: boundary) == day ? whole + 1 : whole + 2
    }

    /// 목돈이 들어가는 걸음(몇 개월차). 궤적 밖이면 nil.
    ///
    /// **출발일 당일까지는 출발 잔고에 이미 들어 있다** — 날짜로 견준다(시각은
    /// 버린다). 그 다음 날부터가 대상이다.
    ///
    /// **첫 달 안의 목돈은 첫 걸음(1개월차)에 넣는다** (188번). 예전에는 달 수를
    /// 내림한 값이 0 이면 `offset >= 1` 로 걸러 **조용히 버렸다** — 다음 주에 받을
    /// 전세금도, 계획선 출발 2주 뒤에 받은 퇴직금도 궤적에 없었다. 두 번째 달
    /// 부터는 예전과 같은 자리라 이미 있는 목돈의 위치는 한 칸도 안 움직인다.
    static func eventMonth(_ date: Date, from start: Date, months: Int,
                           calendar: Calendar) -> Int? {
        guard calendar.startOfDay(for: date) > calendar.startOfDay(for: start) else { return nil }
        let offset = max(1, calendar.dateComponents([.month], from: start, to: date).month ?? 0)
        return offset <= months ? offset : nil
    }

    /// 그 달에 자산에서 꺼내야 하는 금액. 생활비 − 연금 소득, 음수면 0.
    ///
    /// 연금이 생활비보다 많은 달은 남는 돈을 자산에 더하지 않는다. 그건
    /// 은퇴 후 저축을 가정하는 셈이고, 여기서 낙관을 더할 이유가 없다.
    static func monthlyWithdrawal(
        _ input: ProjectionInput,
        year: Int,
        deflator: Decimal,
        base: CurrencyCode
    ) -> Money {
        guard !input.monthlyRetirementSpending.isZero else { return .zero(base) }
        let spending = input.monthlyRetirementSpending.scaled(by: deflator)

        var income = Money.zero(base)
        for stream in input.incomes where stream.isActive(inYear: year) {
            // 물가연동이 안 되는 연금은 액면가가 고정이다 — 오늘 돈으로는 계속 줄어든다.
            income += stream.isInflationLinked
                ? stream.monthlyAmount.scaled(by: deflator)
                : stream.monthlyAmount
        }

        let net = spending - income
        return net.minorUnits > 0 ? net : .zero(base)
    }

    /// 달력 연도별로 묶는다. 첫 해와 마지막 해는 부분 연도일 수 있다 — 정상이다.
    private static func yearSummaries(
        points: [ProjectionPoint],
        startingBalance: Money,
        contributedByYear: [Int: Money],
        eventsByYear: [Int: Money],
        withdrawnByYear: [Int: Money],
        base: CurrencyCode,
        calendar: Calendar
    ) -> [YearSummary] {
        var lastPointOfYear: [Int: Money] = [:]
        for point in points.dropFirst() {
            lastPointOfYear[calendar.component(.year, from: point.date)] = point.nominal
        }

        var summaries: [YearSummary] = []
        var previousEnd = startingBalance
        for year in lastPointOfYear.keys.sorted() {
            guard let end = lastPointOfYear[year] else { continue }
            let contributed = contributedByYear[year] ?? .zero(base)
            let events = eventsByYear[year] ?? .zero(base)
            let withdrawn = withdrawnByYear[year] ?? .zero(base)
            summaries.append(YearSummary(
                year: year,
                endBalance: end,
                contributed: contributed,
                cashEvents: events,
                withdrawn: withdrawn,
                gain: end - previousEnd - contributed - events + withdrawn
            ))
            previousEnd = end
        }
        return summaries
    }

    /// 해마다 마지막 점의 **오늘 돈** 값.
    private static func realEndByYear(_ points: [ProjectionPoint], calendar: Calendar) -> [Int: Money] {
        var result: [Int: Money] = [:]
        for point in points.dropFirst() {
            result[calendar.component(.year, from: point.date)] = point.real
        }
        return result
    }

    private static func milestones(in years: [YearSummary], realEndByYear: [Int: Money],
                                   input: ProjectionInput) -> [Milestone] {
        var result: [Milestone] = []

        // 첫 해는 부분 연도라 적립이 덜 들어간다. 판정에서 뺀다.
        if let crossing = years.dropFirst().first(where: { !$0.contributed.isZero && $0.gain > $0.contributed }) {
            result.append(Milestone(kind: .returnsExceedContribution,
                                    year: crossing.year, balance: crossing.endBalance))
        }

        let doubled = input.startingBalance.scaled(by: 2)
        // **양수에서 시작할 때만** (199번 B5). 순자산이 -1억이면 "2배" 가 -2억이라 첫해에 이미 넘어,
        // 로드맵에 `자산 2배` 가 올해 찬 것으로 떴다. 빚에서 출발하면 2배라는 말이 뜻이 없다.
        if input.startingBalance.minorUnits > 0,
           let hit = years.first(where: { $0.endBalance >= doubled }) {
            result.append(Milestone(kind: .doubled, year: hit.year, balance: hit.endBalance))
        }

        // 연봉은 가만히 있지 않는다. **적립액 증가율과 같은 속도로 오른다고 본다** —
        // 그 값이 원래 "연봉 상승률" 이다. 오늘 돈 기준 연봉을 그 해까지 올린 뒤
        // 그 해 명목 수익과 견준다.
        if !input.annualIncome.isZero, let firstYear = years.first?.year {
            var salary = input.annualIncome
            let step = Decimal(1) + input.annualContributionGrowth.fraction
            for summary in years {
                if summary.year > firstYear { salary = salary.scaled(by: step) }
                // 첫 해는 부분 연도라 수익이 덜 잡힌다. 판정에서 뺀다.
                guard summary.year > firstYear, summary.gain >= salary else { continue }
                result.append(Milestone(kind: .returnsExceedSalary,
                                        year: summary.year, balance: summary.endBalance))
                break
            }
        }

        // **목표는 오늘 돈이다** (194번 E3). 154번부터 목표는 생활비로 계산한 오늘 돈
        // 기준 값인데 액면가와 견줘서, 물가만큼 부푼 숫자로 일찍 "목표 달성" 이 찍혔다.
        if let target = input.targetAmount, !target.isZero,
           let hit = years.first(where: { (realEndByYear[$0.year] ?? $0.endBalance) >= target }) {
            result.append(Milestone(kind: .targetReached, year: hit.year, balance: hit.endBalance))
        }

        return result.sorted { $0.year < $1.year }
    }

    /// 연 수익률을 월 성장 배수로 바꾼다.
    ///
    /// 12제곱근은 `Decimal` 로 구할 수 없어 `Double` 을 거친다. 금액이 아니라
    /// 비율이므로 ADR-0003 의 예외에 해당한다. 다만 잡음을 그대로 들이지 않도록
    /// 소수 12자리로 고정한 뒤 `Decimal` 로 옮긴다.
    /// **음수가 된 덩어리는 다른 덩어리로 메운다** (194번 E7).
    ///
    /// 큰 지출(음수 목돈)이 투자자산보다 크면 투자자산이 마이너스가 된다. 예전에는
    /// 예상선은 그 마이너스를 **빚처럼 수익률로 굴렸고**, 몬테카를로는 0 으로 **잘라
    /// 지출을 지웠다** — 같은 계획에 선과 밴드가 다른 말을 했다. 이제 둘 다 같은
    /// 규칙이다: 모자란 만큼을 인출과 같은 순서로 다른 덩어리에서 꺼내고, 그래도
    /// 모자라면 0 에서 멈춘다(없는 돈은 쓸 수 없다).
    static func coverShortfall(_ balances: inout [Money], at index: Int, order: [Int],
                               base: CurrencyCode) {
        guard balances[index].minorUnits < 0 else { return }
        var shortfall = -balances[index].minorUnits
        balances[index] = .zero(base)
        for other in order where other != index && shortfall > 0 {
            let take = min(balances[other].minorUnits, shortfall)
            guard take > 0 else { continue }
            balances[other] -= Money(minorUnits: take, currency: base)
            shortfall -= take
        }
    }

    /// 같은 규칙의 몬테카를로 판 — 경로마다 실수로 굴린다.
    static func coverShortfall(_ balances: inout [Double], at index: Int, order: [Int]) {
        guard balances[index] < 0 else { return }
        var shortfall = -balances[index]
        balances[index] = 0
        for other in order where other != index && shortfall > 0 {
            let take = min(balances[other], shortfall)
            guard take > 0 else { continue }
            balances[other] -= take
            shortfall -= take
        }
    }

    /// 그 달 수만큼의 물가 배수 — 오늘 돈 × 이 값 = 그때의 액면가 (194번 E3).
    /// 예상선이 달마다 곱하는 것과 같은 식이다.
    public static func deflator(annual: Ratio, months: Int) -> Decimal {
        let factor = monthlyFactor(annual: annual)
        var result = Decimal(1)
        for _ in 0..<max(months, 0) { result *= factor }
        return result
    }

    static func monthlyFactor(annual: Ratio) -> Decimal {
        guard annual != .zero else { return 1 }
        let yearly = NSDecimalNumber(decimal: annual.fraction).doubleValue
        return Decimals.fromDouble(pow(1 + yearly, 1.0 / 12.0))
    }
}
