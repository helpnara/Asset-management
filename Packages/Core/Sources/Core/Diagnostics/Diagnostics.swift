import Foundation

/// 자산 진단 — 상시 점검.
///
/// **가장 큰 원칙: 최종 투자 목적은 노후준비다.**
/// 그래서 모든 규칙은 "이게 은퇴 시점의 나에게 무슨 뜻인가"로 환원된다.
/// 수익률을 올리는 규칙이 아니라 **노후 준비를 망치지 않는** 규칙들이다.
///
/// 규칙은 막지 않고 알리기만 한다. 예외는 항상 있고 사용자가 자기 돈의 주인이다
/// (설계 2.7). 그래서 상태가 `위반`이 아니라 `조치`다 — 무엇을 하면 되는지까지 말한다.
public enum DiagnosisStatus: String, Sendable, Hashable, CaseIterable {
    /// 기준을 지키고 있다.
    case pass
    /// 아직 괜찮지만 경계에 가까워졌다.
    case watch
    /// 기준을 벗어났다. 할 일이 있다.
    case act
    /// 판단에 필요한 값이 아직 없다. **모르면 모른다고 한다.**
    case unknown

    public var label: String {
        switch self {
        case .pass: return "지킴"
        case .watch: return "주의"
        case .act: return "조치"
        case .unknown: return "입력 필요"
        }
    }

    /// 목록에서 위로 올릴 순서. 할 일이 먼저 보여야 한다.
    public var priority: Int {
        switch self {
        case .act: return 0
        case .watch: return 1
        case .unknown: return 2
        case .pass: return 3
        }
    }
}

public enum DiagnosisKind: String, Sendable, Hashable, CaseIterable, Identifiable {
    case retirementTarget    // 1) 4% 규칙 — 연 생활비의 25배
    case realEstateShare     // 2) 부동산 비중 상한
    case countryMix          // 3) 미국·한국 주식 비율
    case equityShare         // 3-2) 주식 비중 — 110 − 나이 (257번)
    case taxAdvantagedOrder  // 4) 세제혜택 계좌 채우는 순서
    // 5) 72의 법칙은 뺐다 (docs/08-feedback.md 69번) — 판정이 아니라 눈금이었다.
    case savingsRate         // 6) 선저축 비율
    case targetWeights       // 7) 목표 비중 유지
    case rentRatio           // 8) 월세 적정성 — 세 든 집의 연 월세 ÷ 매매가
    case classification      // 9) 분류 점검 — 이름과 어긋난 자산군 · 상품 종류 · 상장 국가 (272번)

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .retirementTarget: return "은퇴 필요 자금"
        case .realEstateShare: return "부동산 비중"
        case .countryMix: return "국가 배분"
        case .equityShare: return "주식 비중"
        case .taxAdvantagedOrder: return "세제혜택 계좌"
        case .savingsRate: return "선저축 비율"
        case .targetWeights: return "목표 비중"
        case .rentRatio: return "월세 적정성"
        case .classification: return "분류 점검"
        }
    }

    /// 왜 이 기준인가. 숫자가 아니라 이유를 기억해야 규칙이 산다.
    public var rationale: String {
        switch self {
        case .retirementTarget:
            return "연 생활비의 25배가 있으면 매년 4%씩 꺼내 써도 원금이 잘 버팁니다. 은퇴 준비의 결승선을 하나의 숫자로 만든 것입니다. 세전 기준입니다."
        case .realEstateShare:
            return "부동산은 팔지 않으면 생활비로 쓸 수 없습니다. 비중이 크면 자산은 많은데 쓸 돈이 없는 노후가 됩니다."
        case .countryMix:
            return "한 나라에 몰리면 그 나라의 20년이 곧 내 노후가 됩니다. 목표 비중을 정해 두고 그 근처에서 유지합니다."
        case .equityShare:
            return "젊을 때는 주식으로 키우고, 나이 들수록 채권 · 예적금으로 지킵니다. '110 − 나이' 는 그 속도를 잡는 어림입니다 — 정답이 아니라 너무 멀어졌는지 보는 눈금입니다."
        case .taxAdvantagedOrder:
            return "같은 돈을 넣어도 세액공제만큼 수익률이 먼저 붙습니다. 한도는 해가 바뀌면 사라지고 되돌릴 수 없습니다."
        case .savingsRate:
            return "쓰고 남은 돈을 모으면 남지 않습니다. 노후 준비는 수익률보다 저축률이 먼저 결정합니다."
        case .targetWeights:
            return "주식·ETF 투자는 비중을 유지하면서 규모를 키우는 것입니다. 오르내리다 보면 저절로 한쪽으로 기울고, 그걸 놓치면 어느새 다른 포트폴리오가 됩니다."
        case .rentRatio:
            return "세 든 집의 연 월세가 매매가의 5%를 넘으면 그 돈으로 집을 사는 쪽이 낫습니다. 5% 안이면 세 들어 살며 차액을 굴리는 것이 손해가 아닙니다."
        case .classification:
            return "자산군 · 상품 종류 · 국가가 틀리면 비중 막대도, 궤적의 수익 속도도, 다른 진단도 모두 틀린 말을 합니다. 이름에 뚜렷한 단서(골드 · 청약 · KODEX · VOO …)가 있는데 분류가 다른 곳만 골라 보여 줍니다 — 이름만 보고 하는 짐작이라, 일부러 그렇게 적은 것이면 그대로 두세요."
        }
    }
}

public struct Diagnosis: Sendable, Hashable, Identifiable {
    public let kind: DiagnosisKind
    public let status: DiagnosisStatus
    /// 한 줄 결론. 반드시 숫자를 포함한다.
    public let headline: String
    /// 지금 무엇을 하면 되는가.
    public let action: String
    /// 게이지에 그릴 현재 위치 (0...1로 자름). nil이면 게이지를 그리지 않는다.
    public let progress: Double?
    /// 결론 아래 한 줄 더. 결론에서 파생되는 숫자 하나를 적는다 — 선저축이면
    /// 투자를 뺀 생활비. 대부분의 규칙은 없다.
    public var detail: String? = nil

    public var id: String { kind.rawValue }
    public var title: String { kind.title }
    public var rationale: String { kind.rationale }
}

/// 연간 납입 한도가 있는 계좌 하나.
public struct LimitAccountInput: Sendable, Hashable {
    public var kind: AccountKind
    public var name: String
    /// 올해 넣은 금액 — 진단 기준에 사람이 적는다 (267번). 239번에 뺐다가 다시 쓴다: 한도에 닿았는지(`isFull`) · 남은 금액을
    /// 카드에 보인다. 손으로 적은 값이라 낡을 수 있어 `조치` 로는 몰지 않고, 문구가 "적어 둔 금액 기준" 을 밝힌다.
    public var contributedThisYear: Money
    /// 연간 한도. 0이면 판단하지 않는다.
    public var annualLimit: Money
    /// **지금 평가액** — 매주 점검에서 적은 그 계좌 종목의 합 (259번). 올해 넣은 돈이 아니다 — 수익까지 든 잔액이다.
    public var balance: Money
    /// **작년 마지막 점검의 평가액** (260번). nil = 작년에 점검 기록이 없다(올해 증감을 셀 수 없다).
    /// 올해 생긴 계좌 · 종목은 0 — 올해 들어온 돈이다.
    public var yearStartBalance: Money?

    public init(kind: AccountKind, name: String, contributedThisYear: Money, annualLimit: Money,
                balance: Money = Money(minorUnits: 0, currency: .krw), yearStartBalance: Money? = nil) {
        self.kind = kind
        self.name = name
        self.contributedThisYear = contributedThisYear
        self.annualLimit = annualLimit
        self.balance = balance
        self.yearStartBalance = yearStartBalance
    }

    public var remaining: Money {
        let left = annualLimit.minorUnits - contributedThisYear.minorUnits
        return Money(minorUnits: max(left, 0), currency: annualLimit.currency)
    }

    public var isFull: Bool { annualLimit.minorUnits > 0 && remaining.isZero }
}

public struct DiagnosticsInput: Sendable {
    // MARK: 지금 자산
    public var netWorth: Money
    public var investable: Money
    /// 부동산 + 전월세보증금. 팔지 않으면 생활비로 못 쓰는 자산.
    public var illiquid: Money
    /// 투자자산의 국가별 분해.
    public var byCountry: [String: Money]
    /// 투자자산의 자산군별 분해 (257번). 주식 비중이 `equity` 를 읽는다.
    public var byAssetClass: [AssetClass: Money] = [:]
    /// 가족 대표의 만 나이 (257번). nil 이면 주식 비중을 판단하지 않는다.
    public var headAge: Int? = nil

    // MARK: 계획
    /// 은퇴 후 한 달 생활비. 0이면 은퇴 필요 자금을 판단하지 않는다.
    public var monthlySpending: Money
    /// 은퇴 뒤 **해마다** 나가는 돈 — 취미 · 여행 + 병원비 (154번).
    /// 계획 탭의 목표 금액 자동 계산과 **같은 값을 같은 식으로** 쓴다.
    public var extraAnnualSpending: Money = .zero(.krw)
    /// 인출률. 4% 규칙이면 400bp.
    public var withdrawalRate: Ratio
    /// 세후 월 소득. 0이면 저축률을 판단하지 않는다.
    public var monthlyIncome: Money
    /// 목표에서 벗어난 종목 수 (주의 · 조치).
    public var driftingHoldings: Int
    /// 목표를 아직 안 정한 종목 수. **이것도 알림거리다** — 모든 종목에
    /// 목표가 있어야 한다는 것이 이 앱의 입장이다 (docs/08-feedback.md 14번).
    public var untargetedHoldings: Int
    public var totalHoldings: Int
    public var monthlyContribution: Money
    /// 최소 저축률. 10%면 1000bp.
    public var savingsFloor: Ratio
    public var annualReturn: Ratio
    /// 부동산 비중 상한. 35%면 3500bp.
    public var illiquidCap: Ratio
    /// 미국 목표 비중. 나머지가 한국 몫이라고 보지 않는다 — 그 외 국가도 있다.
    public var usTarget: Ratio
    /// 목표에서 이만큼 벗어나도 조치로 보지 않는다. 5%p면 500bp.
    public var mixTolerance: Ratio

    // MARK: 시점
    public var yearsToRetirement: Int
    /// 결정론적 궤적이 말하는 은퇴 시점 예상 자산, **오늘 돈 기준**. nil이면
    /// 비교를 생략한다. 필요액(생활비 × 25)이 오늘 돈이므로 여기도 오늘 돈이어야
    /// 한다 — 액면가를 넣으면 진단이 물가만큼 넉넉하다고 거짓말한다 (52번).
    public var projectedAtRetirement: Money?
    public var currentYear: Int

    // MARK: 계좌
    public var limitAccounts: [LimitAccountInput]

    // MARK: 세 든 집 (docs/05-roadmap.md 마지막 묶음 2)
    /// 세 든 집의 매매가. 0이면 월세 적정성을 판단하지 않는다.
    public var homePrice: Money
    /// 그 집의 **연** 월세 (월세 × 12). 전세면 0.
    public var annualRent: Money
    /// 적정 상한. 기본 5% = 500bp.
    public var rentCap: Ratio

    // MARK: 분류 점검 (272번)
    /// 이름과 분류가 어긋난 곳 — 한 줄에 하나(`NameClassifier.line`). 앱이 만든다.
    public var classificationIssues: [String] = []
    /// 살펴본 종목 수. 0 이면 판단하지 않는다.
    public var checkedHoldings: Int = 0
    /// 사람이 `유지` 로 둔 곳 (274번) — 줄에서는 빠지고 수만 밝힌다.
    public var keptClassifications: Int = 0

    /// 켜 둔 규칙 (docs/08-feedback.md 47번). 비어 있으면 **전부** 본다.
    ///
    /// 규칙은 사용자의 것이어야 한다. 쓰지 않는 규칙이 늘 `조치` 로 떠 있으면
    /// 나머지 여섯까지 같이 무시하게 된다 — 그게 진단 화면이 죽는 방식이다.
    public var enabledKinds: Set<DiagnosisKind>

    /// 세제혜택 계좌를 채우는 순서. 기본은 IRP → 연금저축 → ISA.
    ///
    /// 예전에는 상수였고 주석에 "설정에서 고칠 수 있어야 한다 — 아직은
    /// 상수다" 라고 적혀 있었다. 이제 사용자가 정한다.
    public var contributionOrder: [AccountKind]

    public init(
        netWorth: Money,
        investable: Money,
        illiquid: Money,
        byCountry: [String: Money],
        monthlySpending: Money,
        extraAnnualSpending: Money = .zero(.krw),
        withdrawalRate: Ratio,
        monthlyIncome: Money,
        driftingHoldings: Int = 0,
        untargetedHoldings: Int = 0,
        totalHoldings: Int = 0,
        monthlyContribution: Money,
        savingsFloor: Ratio,
        annualReturn: Ratio,
        illiquidCap: Ratio,
        usTarget: Ratio,
        mixTolerance: Ratio,
        yearsToRetirement: Int,
        projectedAtRetirement: Money? = nil,
        currentYear: Int,
        limitAccounts: [LimitAccountInput] = [],
        enabledKinds: Set<DiagnosisKind> = Set(DiagnosisKind.allCases),
        contributionOrder: [AccountKind] = Diagnostics.defaultContributionOrder,
        homePrice: Money = .zero(.krw),
        annualRent: Money = .zero(.krw),
        rentCap: Ratio = Diagnostics.defaultRentCap,
        byAssetClass: [AssetClass: Money] = [:],
        headAge: Int? = nil
    ) {
        self.byAssetClass = byAssetClass
        self.headAge = headAge
        self.homePrice = homePrice
        self.annualRent = annualRent
        self.rentCap = rentCap
        self.netWorth = netWorth
        self.investable = investable
        self.illiquid = illiquid
        self.byCountry = byCountry
        self.monthlySpending = monthlySpending
        self.extraAnnualSpending = extraAnnualSpending
        self.withdrawalRate = withdrawalRate
        self.monthlyIncome = monthlyIncome
        self.driftingHoldings = driftingHoldings
        self.untargetedHoldings = untargetedHoldings
        self.totalHoldings = totalHoldings
        self.monthlyContribution = monthlyContribution
        self.savingsFloor = savingsFloor
        self.annualReturn = annualReturn
        self.illiquidCap = illiquidCap
        self.usTarget = usTarget
        self.mixTolerance = mixTolerance
        self.yearsToRetirement = yearsToRetirement
        self.projectedAtRetirement = projectedAtRetirement
        self.currentYear = currentYear
        self.limitAccounts = limitAccounts
        // 빈 집합은 "고른 것이 없다" 가 아니라 "아직 안 정했다" 로 본다.
        // 전부 끄면 진단 화면이 통째로 비는데, 그건 화면이 고장 난 것처럼 보인다.
        self.enabledKinds = enabledKinds.isEmpty ? Set(DiagnosisKind.allCases) : enabledKinds
        self.contributionOrder = contributionOrder.isEmpty
            ? Diagnostics.defaultContributionOrder
            : contributionOrder
    }
}

public struct DiagnosticsResult: Sendable, Hashable {
    public let diagnoses: [Diagnosis]

    public func diagnosis(_ kind: DiagnosisKind) -> Diagnosis? {
        diagnoses.first { $0.kind == kind }
    }

    public func count(_ status: DiagnosisStatus) -> Int {
        diagnoses.filter { $0.status == status }.count
    }

    /// 할 일이 먼저 오도록 정렬한 목록.
    public var sorted: [Diagnosis] {
        diagnoses.sorted {
            $0.status.priority != $1.status.priority
                ? $0.status.priority < $1.status.priority
                : DiagnosisKind.allCases.firstIndex(of: $0.kind)!
                    < DiagnosisKind.allCases.firstIndex(of: $1.kind)!
        }
    }
}

public enum Diagnostics {

    public static func run(_ input: DiagnosticsInput) -> DiagnosticsResult {
        // **켜 둔 규칙만 본다** (docs/08-feedback.md 47번).
        let all: [DiagnosisKind: (DiagnosticsInput) -> Diagnosis] = [
            .retirementTarget: retirementTarget,
            .realEstateShare: realEstateShare,
            .countryMix: countryMix,
            .equityShare: equityShare,
            .taxAdvantagedOrder: taxAdvantagedOrder,
            .savingsRate: savingsRate,
            .targetWeights: targetWeights,
            .rentRatio: rentRatio,
            .classification: classification
        ]
        // 순서는 `allCases` 가 정한다 — 켠 것만 걸러도 늘 같은 차례로 선다.
        let diagnoses = DiagnosisKind.allCases
            .filter { input.enabledKinds.contains($0) }
            .compactMap { kind in all[kind].map { $0(input) } }
        return DiagnosticsResult(diagnoses: diagnoses)
    }

    /// 월세 적정성의 기본 상한. 연 월세가 매매가의 5% 이내면 적정.
    public static let defaultRentCap = Ratio(basisPoints: 500)

    /// 은퇴 시점에 필요한 자산. **연 지출 ÷ 인출률**.
    /// 4%면 25배, 3.5%면 약 28.6배가 된다 — 25를 상수로 박지 않는 이유다.
    ///
    /// `extraAnnual` 은 달마다가 아니라 **해마다** 나가는 것들이다 (154번) —
    /// 취미 · 여행, 병원비처럼 한 해에 한 번 크게 쓰는 돈. 월 생활비에 녹여
    /// 넣으라고 하면 12로 나누다 틀리므로 칸을 따로 둔다.
    public static func requiredNestEgg(monthlySpending: Money,
                                       extraAnnual: Money? = nil,
                                       withdrawalRate: Ratio) -> Money? {
        let extra = extraAnnual.map { Decimal($0.minorUnits) } ?? 0
        let annual = Decimal(monthlySpending.minorUnits) * 12 + extra
        guard annual > 0, withdrawalRate.basisPoints > 0 else { return nil }
        return Money(
            minorUnits: Decimals.roundedInt(annual / withdrawalRate.fraction, rounding: .bankers),
            currency: monthlySpending.currency
        )
    }

    // MARK: - 1) 4% 규칙

    private static func retirementTarget(_ input: DiagnosticsInput) -> Diagnosis {
        guard let required = requiredNestEgg(monthlySpending: input.monthlySpending,
                                             extraAnnual: input.extraAnnualSpending,
                                             withdrawalRate: input.withdrawalRate) else {
            return Diagnosis(
                kind: .retirementTarget,
                status: .unknown,
                headline: "은퇴 후 월 생활비를 정해야 계산할 수 있습니다",
                action: "진단 기준에서 은퇴 후 월 생활비를 넣으세요. 지금 쓰는 생활비에서 출퇴근·교육비를 빼고 의료비를 더하면 대략 맞습니다.",
                progress: nil
            )
        }

        let multiple = PercentFormatter.oneDecimal(input.withdrawalRate.fraction)
        let requiredText = KoreanAmountFormatter.abbreviated(required, suffix: "원")

        // 판단은 **은퇴 시점 예상**으로 한다. 지금 부족한 건 당연하다 —
        // 아직 은퇴하지 않았으니까. 지금 잔고로 겁을 주면 규칙이 무의미해진다.
        guard let projected = input.projectedAtRetirement else {
            let share = ratio(input.netWorth, of: required)
            return Diagnosis(
                kind: .retirementTarget,
                status: .unknown,
                headline: "필요 \(requiredText) · 지금 \(percent(share))",
                action: "계획 탭에서 월 적립액과 기대수익률을 넣으면 은퇴 시점 예상과 비교합니다.",
                progress: share
            )
        }

        let share = ratio(projected, of: required)
        let projectedText = KoreanAmountFormatter.abbreviated(projected, suffix: "원")
        let gap = Money(minorUnits: required.minorUnits - projected.minorUnits,
                        currency: required.currency)

        let status: DiagnosisStatus
        let action: String
        if projected >= required {
            status = .pass
            let surplus = Money(minorUnits: projected.minorUnits - required.minorUnits,
                                currency: required.currency)
            action = "은퇴 시점 예상이 필요액을 \(KoreanAmountFormatter.abbreviated(surplus, suffix: "원")) 넘습니다. 지금 속도를 유지하세요."
        } else if exactRatio(projected.minorUnits, of: required.minorUnits) >= Decimal(9) / 10 {
            status = .watch
            action = "\(KoreanAmountFormatter.abbreviated(gap, suffix: "원")) 모자랍니다. 계획 탭 맨 위의 만약에를 눌러 월 적립을 조금 올려 보면 언제 닿는지 보입니다."
        } else {
            status = .act
            action = "\(KoreanAmountFormatter.abbreviated(gap, suffix: "원")) 모자랍니다. 적립액을 올리거나, 은퇴 후 생활비를 낮추거나, 은퇴 시점을 늦추는 세 가지 중 하나가 필요합니다."
        }

        return Diagnosis(
            kind: .retirementTarget,
            status: status,
            headline: "필요 \(requiredText) (연 생활비의 \(multipleText(input.withdrawalRate))배) · 은퇴 시점 예상 \(projectedText) (오늘 돈으로)",
            action: action + " 인출률 \(multiple)% 기준입니다.",
            progress: share
        )
    }

    /// 인출률의 역수 = 연 생활비의 몇 배. 4% → 25배.
    private static func multipleText(_ rate: Ratio) -> String {
        let multiple = Decimal(1) / rate.fraction
        let rounded = Decimals.roundedInt(multiple * 10, rounding: .plain)
        return rounded % 10 == 0 ? "\(rounded / 10)" : "\(rounded / 10).\(rounded % 10)"
    }

    // MARK: - 2) 부동산 비중

    private static func realEstateShare(_ input: DiagnosticsInput) -> Diagnosis {
        guard input.netWorth.minorUnits > 0 else {
            return Diagnosis(kind: .realEstateShare, status: .unknown,
                             headline: "자산을 먼저 등록하세요",
                             action: "자산 탭에서 구성원 · 계좌 · 종목을 넣으면 비중이 계산됩니다.",
                             progress: nil)
        }

        let share = ratio(input.illiquid, of: input.netWorth)
        let cap = decimalToDouble(input.illiquidCap.fraction)
        let capText = PercentFormatter.integer(input.illiquidCap.fraction)

        let status: DiagnosisStatus
        let action: String
        // 경계는 `Decimal` 로 견준다 (245번) — 소수(Double)로는 정확히 상한인 값이 넘는 쪽으로 읽힐 수 있다.
        let exactShare = exactRatio(input.illiquid.minorUnits, of: input.netWorth.minorUnits)
        if exactShare <= input.illiquidCap.fraction {
            // 상한의 90%를 넘으면 미리 알린다. 부동산은 하루아침에 못 줄인다.
            status = exactShare >= input.illiquidCap.fraction * 9 / 10 ? .watch : .pass
            action = status == .watch
                ? "상한 \(capText)%에 가깝습니다. 앞으로의 적립은 금융자산 쪽으로 두세요."
                : "상한 \(capText)% 안입니다. 새로 부동산을 늘릴 때만 다시 보면 됩니다."
        } else {
            status = .act
            let excess = Money(
                minorUnits: input.illiquid.minorUnits
                    - Decimals.roundedInt(Decimal(input.netWorth.minorUnits) * input.illiquidCap.fraction,
                                          rounding: .bankers),
                currency: input.netWorth.currency
            )
            action = "상한을 \(KoreanAmountFormatter.abbreviated(excess, suffix: "원")) 넘습니다. 당장 팔라는 뜻은 아닙니다 — 금융자산이 자라면 비중은 저절로 내려갑니다. 부동산을 더 늘리지 않는 것만으로 충분할 때가 많습니다."
        }

        return Diagnosis(
            kind: .realEstateShare,
            status: status,
            headline: "부동산 · 전월세보증금 \(percent(share)) (상한 \(capText)%)",
            action: action,
            progress: cap > 0 ? min(share / cap, 1.5) : nil
        )
    }

    // MARK: - 3) 국가 배분

    private static func countryMix(_ input: DiagnosticsInput) -> Diagnosis {
        guard input.investable.minorUnits > 0 else {
            return Diagnosis(kind: .countryMix, status: .unknown,
                             headline: "투자자산을 먼저 등록하세요",
                             action: "종목마다 투자 국가를 골라 두면 비중이 계산됩니다.",
                             progress: nil)
        }

        let us = ratio(input.byCountry["US"] ?? .zero(input.investable.currency), of: input.investable)
        let target = decimalToDouble(input.usTarget.fraction)
        let drift = us - target
        // **판정은 `Decimal` 로** (245번). Double 로는 0.63 − 0.6 = 0.030000000000000027 이라 정확히 +3%p 가
        // 허용 오차를 넘은 것으로 읽혔다(−3%p 는 안 넘고). 문구의 %p 숫자만 위 Double 을 쓴다.
        let usMinor = (input.byCountry["US"] ?? .zero(input.investable.currency)).minorUnits
        let exactDrift = abs(exactRatio(usMinor, of: input.investable.minorUnits) - input.usTarget.fraction)
        let exactTolerance = input.mixTolerance.fraction

        let status: DiagnosisStatus
        var action: String
        if exactDrift <= exactTolerance {
            status = .pass
            action = "목표 \(PercentFormatter.integer(input.usTarget.fraction))% 근처입니다. 다음 적립을 적은 쪽에 넣으면 저절로 맞춰집니다."
        } else if exactDrift <= exactTolerance * 2 {
            status = .watch
            action = drift > 0
                ? "미국이 목표보다 \(points(drift)) 많습니다. 파는 대신 다음 적립을 한국 쪽에 넣어 맞추세요 — 팔면 세금이 붙습니다."
                : "미국이 목표보다 \(points(-drift)) 적습니다. 다음 적립을 미국 쪽에 넣으세요."
        } else {
            status = .act
            action = drift > 0
                ? "미국이 목표보다 \(points(drift)) 많습니다. 적립만으로 되돌리기 어려운 폭이면 일부 조정을 고려하되, 세금과 수수료를 먼저 계산해 보세요."
                : "미국이 목표보다 \(points(-drift)) 적습니다. 적립 방향을 미국 쪽으로 돌리세요."
        }
        // **얼마 옮기면 맞나** (238번 — 17 F 의 리밸런싱 제안, 12-04 사용자가 고름). 비율만으로는 손이 안 간다.
        if status != .pass, let gap = countryGap(input) {
            action += " " + gap
        }

        return Diagnosis(
            kind: .countryMix,
            status: status,
            headline: "미국 \(countryPercents(input).us)% · 한국 \(countryPercents(input).kr)% (목표 미국 \(PercentFormatter.integer(input.usTarget.fraction))% ±\(PercentFormatter.integer(input.mixTolerance.fraction))%p)",
            action: action,
            // 게이지의 1.0 은 **목표**다. 절대 비중(us)을 그대로 넣으면 1.0 이
            // "미국 100%" 를 뜻하게 되어 기준선이 아무 의미도 없는 곳을 가리킨다.
            // 다른 규칙과 같은 눈금이어야 눈이 한 번에 읽는다.
            progress: target > 0 ? us / target : nil
        )
    }

    /// **국가 배분을 목표로 되돌리는 금액** (238번). 두 가지를 함께 말한다:
    /// ① 지금 자산 안에서 **옮기면** 되는 금액 — 목표 × 투자자산 − 미국 (팔고 사면 세금 · 수수료가 붙는다)
    /// ② 팔지 않고 **적립만으로** 채울 때 필요한 금액 — 적은 쪽에만 넣으면 투자자산도 같이 커지므로 ①보다 크다.
    ///    미국이 적으면 x = ① ÷ (1 − 목표), 많으면 x = 미국 ÷ 목표 − 투자자산. 월 적립이 있으면 몇 달인지.
    /// 금액은 `Decimal` 로 셈하고 은행가 반올림으로 원 단위(ADR-0003). 목표가 0% · 100% 면 ②를 말하지 않는다.
    static func countryGap(_ input: DiagnosticsInput) -> String? {
        let investable = input.investable.minorUnits
        let us = (input.byCountry["US"] ?? .zero(input.investable.currency)).minorUnits
        let target = input.usTarget.fraction
        guard investable > 0 else { return nil }
        let shift = Decimals.roundedInt(Decimal(investable) * target, rounding: .bankers) - us
        guard shift != 0 else { return nil }
        func won(_ value: Int) -> String {
            KoreanAmountFormatter.abbreviated(Money(minorUnits: value, currency: input.investable.currency), suffix: "원")
        }
        var text = shift > 0
            ? "목표까지 미국 쪽으로 약 \(won(shift))을 옮기면 맞습니다."
            : "목표까지 미국 쪽에서 약 \(won(-shift))을 줄이면 맞습니다."
        guard target > 0, target < 1 else { return text }
        let viaSavings = shift > 0
            ? Decimals.roundedInt(Decimal(shift) / (1 - target), rounding: .bankers)
            : Decimals.roundedInt(Decimal(us) / target - Decimal(investable), rounding: .bankers)
        guard viaSavings > 0 else { return text }
        let side = shift > 0 ? "미국 쪽에만" : "미국 밖(한국 등)에만"
        text += " 팔지 않고 적립을 \(side) 넣어 맞추려면 약 \(won(viaSavings))"
        let monthly = input.monthlyContribution.minorUnits
        if monthly > 0 {
            let months = (viaSavings + monthly - 1) / monthly
            text += months > 120
                ? " — 월 적립 \(won(monthly))으로는 10년이 넘게 걸립니다."
                : " — 월 적립 \(won(monthly))이면 약 \(months)개월입니다."
        } else {
            text += "입니다."
        }
        return text
    }

    // MARK: - 3-2) 주식 비중 (257번)

    /// 주식 · ETF 가 투자자산의 몇 %인가 — **기준은 110 − 가족 대표 나이** (원칙 '나이가 들수록 천천히 지킵니다').
    ///
    /// 어림이라 **조치는 내지 않는다.** 기준에서 허용 오차의 두 배(기본 ±10%p) 안이면 지킴, 넘으면 주의.
    /// 분모는 투자자산 — 가족 자산 배분의 자산군 막대와 같은 분모다(257번). 암호화폐 · 기타는 주식에 넣지 않는다.
    private static func equityShare(_ input: DiagnosticsInput) -> Diagnosis {
        guard input.investable.minorUnits > 0, let age = input.headAge else {
            return Diagnosis(kind: .equityShare, status: .unknown,
                             headline: input.headAge == nil ? "구성원을 먼저 등록하세요" : "투자자산을 먼저 등록하세요",
                             action: "자산 탭에서 구성원의 태어난 해와 종목의 자산군을 적으면 비중이 계산됩니다.",
                             progress: nil)
        }
        let guide = min(max(110 - age, 0), 100)
        let equityMinor = (input.byAssetClass[.equity] ?? .zero(input.investable.currency)).minorUnits
        let exact = exactRatio(equityMinor, of: input.investable.minorUnits)
        let target = Decimal(guide) / 100
        let band = input.mixTolerance.fraction * 2
        let shown = Decimals.roundedInt(exact * 100, rounding: .plain)
        let gap = shown - guide
        let bandText = PercentFormatter.integer(band)

        let status: DiagnosisStatus = abs(exact - target) <= band ? .pass : .watch
        let action: String
        if status == .pass {
            action = "기준 ±\(bandText)%p 안입니다. 해가 갈수록 기준이 1%p 씩 내려갑니다 — 다음 적립의 방향으로 천천히 따라가면 됩니다."
        } else if gap > 0 {
            action = "나이에 비해 주식이 \(gap)%p 많습니다. 팔지 말고 다음 적립을 채권 · 예적금 쪽으로 돌려 천천히 맞추세요. 일부러 공격적으로 가는 중이면 진단 기준에서 이 규칙을 꺼 두세요."
        } else {
            action = "나이에 비해 주식이 \(-gap)%p 적습니다. 은퇴까지 시간이 남았다면 다음 적립을 주식 쪽으로 돌려 보세요."
        }
        return Diagnosis(
            kind: .equityShare,
            status: status,
            headline: "주식 · ETF \(shown)% (기준 110 − \(age)세 = \(guide)%)",
            action: action,
            progress: guide > 0 ? decimalToDouble(exact / target) : nil
        )
    }

    // MARK: - 9) 분류 점검 (272번)

    /// 화면에 다 적는 줄 수. 넘으면 "그 밖 n곳" 으로 줄인다.
    static let classificationLineLimit = 6

    /// 이름이 말하는 분류와 적힌 분류가 다른 곳. **조치는 내지 않는다** — 이름만 보고 하는 짐작이다.
    private static func classification(_ input: DiagnosticsInput) -> Diagnosis {
        guard input.checkedHoldings > 0 else {
            return Diagnosis(kind: .classification, status: .unknown,
                             headline: "종목을 먼저 등록하세요",
                             action: "자산 탭에서 종목을 적으면 이름과 분류가 맞는지 봅니다.",
                             progress: nil)
        }
        let issues = input.classificationIssues
        let keptNote = input.keptClassifications > 0 ? " · 유지한 곳 \(input.keptClassifications)" : ""
        guard !issues.isEmpty else {
            return Diagnosis(kind: .classification, status: .pass,
                             headline: "종목 \(input.checkedHoldings)개 — 이름과 어긋난 분류가 없습니다\(keptNote)",
                             action: "새 종목을 적을 때 이름에 단서가 있으면 자산군 · 상품 종류 · 국가를 미리 채워 둡니다.",
                             progress: nil)
        }
        var lines = Array(issues.prefix(classificationLineLimit))
        if issues.count > classificationLineLimit {
            lines.append("그 밖 \(issues.count - classificationLineLimit)곳")
        }
        return Diagnosis(
            kind: .classification,
            status: .watch,
            headline: "\(issues.count)곳의 분류를 확인하세요\(keptNote)",
            action: lines.joined(separator: "\n")
                + "\n아래 '한 번에 고치기' 에서 곳마다 바꾸기 · 유지를 골라 한 번에 고칩니다. 하나씩 고치려면 자산 탭 → 종목 편집 → 분류 · 계좌 종류는 계좌의 ⋯ → 계좌 편집 → 종류.",
            progress: nil
        )
    }

    // MARK: - 4) 세제혜택 계좌 채우는 순서

    /// 채우는 순서. 우선순위가 앞선 계좌를 먼저 채운다.
    ///
    /// 기본 순서 (IRP → 연금저축 → ISA → 일반).
    ///
    /// **정답이 아니라 출발점이다.** 세법이 바뀌거나 생각이 바뀌면 진단 기준
    /// 화면에서 바꾼다 (docs/08-feedback.md 47번).
    public static let defaultContributionOrder: [AccountKind] = [.irp, .pensionSavings, .isa]

    /// **채우는 순서와 시기만 말한다 — 금액은 묻지 않는다** (239번, 12-04 사용자: *"올해 납입액을 직접 입력하는 것은
    /// 무의미한 것이 아닌가"*). 예전에는 계좌마다 손으로 적은 `올해 납입액` 으로 "얼마 남음" 을 셌는데, 넣을 때마다 고치지
    /// 않으면 숫자가 낡아 진단이 틀린 금액을 자신 있게 말했다(사용자 화면: 150만 원에 멈춰 "1억 425만원 남음").
    /// 올해 넣은 돈은 증권사 앱이 늘 정확히 보여 준다 — 거기서 보라고 하고, 앱은 **언제 · 어느 순서로** 만 말한다.
    /// `contributedThisYear` 는 금액으로 읽지 않는다 — **`올해 채움` 표시로만** 읽는다(265번, 아래 `filledKinds`).
    private static func taxAdvantagedOrder(_ input: DiagnosticsInput) -> Diagnosis {
        let tracked = input.limitAccounts
        guard !tracked.isEmpty else {
            return Diagnosis(kind: .taxAdvantagedOrder, status: .unknown,
                             headline: "IRP · 연금저축 · ISA 계좌가 아직 없습니다",
                             action: "자산 탭에서 세제혜택 계좌를 만들면 해마다 채우는 순서와 시기를 알려 드립니다.",
                             progress: nil)
        }
        let monthsLeft = max(12 - monthOfYear + 1, 0)
        let kinds = fillOrder(tracked, order: input.contributionOrder)
        let filled = filledKinds(tracked)
        let totalLimit = tracked.reduce(0) { $0 + max($1.annualLimit.minorUnits, 0) }
        let currency = input.netWorth.currency
        func won(_ minor: Int) -> String {
            KoreanAmountFormatter.abbreviated(Money(minorUnits: minor, currency: currency), suffix: "원")
        }
        let limitText = totalLimit > 0 ? " · 한도 합계 \(won(totalLimit))" : ""
        // **지금 얼마가 들어 있나** (259번, 12-06 사용자: "세제혜택 계좌에 얼마가 들어 있는지 확인해서 보여줘야하지 않을까?").
        // 매주 점검에서 적은 평가액을 더할 뿐이라 새로 적을 것이 없다. **올해 넣은 돈은 아니다** — 수익이 섞여 있어
        // 한도를 채웠는지는 여전히 모른다(239번). 그래서 한도 합계 옆에 "증권사 앱에서" 를 붙인다.
        let balanceTotal = tracked.reduce(0) { $0 + max($1.balance.minorUnits, 0) }
        // **올해 넣은 돈** (267번, 12-12 사용자: "한도를 설정하고 올해 넣은 금액을 입력해서 자동으로 한도채움 여부를 표시").
        // 진단 기준에 적어 둔 금액을 종류별로 더한다 — 계좌마다 한도까지만 센다. 적지 않았으면(0) 아무것도 붙이지 않는다.
        func contributionText(_ kind: AccountKind) -> String {
            let mine = tracked.filter { $0.kind == kind && $0.annualLimit.minorUnits > 0 }
            let limit = mine.reduce(0) { $0 + $1.annualLimit.minorUnits }
            guard limit > 0 else { return "" }
            if filled.contains(kind) { return " · 올해 다 채움" }
            let paid = mine.reduce(0) { $0 + min(max($1.contributedThisYear.minorUnits, 0), $1.annualLimit.minorUnits) }
            guard paid > 0 else { return "" }
            return " · 넣은 돈 \(won(paid)) / \(won(limit)) · \(won(limit - paid)) 남음"
        }
        guard balanceTotal > 0 else {
            let lines = kinds.compactMap { kind -> String? in
                let text = contributionText(kind)
                return text.isEmpty ? nil : kind.label + text
            }
            return Diagnosis(
                kind: .taxAdvantagedOrder,
                status: taxStatus(monthsLeft: monthsLeft, kinds: kinds, filled: filled),
                // 순서는 카드 아래 `채우는 순서:` 줄이 이미 보인다 — 제목은 계좌 수와 한도 합계만.
                headline: "세제혜택 계좌 \(tracked.count)개" + limitText,
                action: taxAction(kinds: kinds, monthsLeft: monthsLeft, filled: filled),
                progress: nil,
                detail: lines.isEmpty ? nil : lines.joined(separator: "\n")
            )
        }
        var shareText = ""
        if input.investable.minorUnits > 0 {
            let percent = Decimals.roundedInt(exactRatio(balanceTotal, of: input.investable.minorUnits) * 100, rounding: .plain)
            shareText = " (투자자산의 \(percent)%)"
        }
        // 종류별 평가액 — 채우는 순서대로, 한 줄에 하나. 같은 종류가 둘이면(아빠 IRP · 엄마 IRP) 더한다.
        // **올해 증감** (260번, 12-06 사용자: "작년 연말 마지막 금액 대비 올해 얼마나 증가했는지는 연간 단위로 구분될 수 있다")
        // — 작년 마지막 점검의 평가액에서 지금까지. **넣은 돈 + 수익 − 뺀 돈** 이라 한도를 채웠는지는 여전히 모른다(239번) —
        // 그래서 끝줄에 그 뜻을 밝힌다. 그 종류 계좌 중 하나라도 작년 기록이 없으면 `작년 말 기록 없음`.
        var anyGrowth = false
        var lines: [String] = kinds.map { kind in
            let mine = tracked.filter { $0.kind == kind }
            let now = mine.reduce(0) { $0 + max($1.balance.minorUnits, 0) }
            var line = "\(kind.label) \(won(now))"
            line += contributionText(kind)
            if mine.allSatisfy({ $0.yearStartBalance != nil }) {
                let start = mine.reduce(0) { $0 + max($1.yearStartBalance?.minorUnits ?? 0, 0) }
                line += " · 올해 " + KoreanAmountFormatter.abbreviated(Money(minorUnits: now - start, currency: currency),
                                                                    suffix: "원", sign: .always)
                anyGrowth = true
            } else if tracked.contains(where: { $0.yearStartBalance != nil }) {
                line += " · 작년 말 기록 없음"
            }
            return line
        }
        if totalLimit > 0 { lines.append("올해 한도 합계 \(won(totalLimit))") }
        let anyContribution = kinds.contains { !contributionText($0).isEmpty }
        if anyGrowth {
            lines.append("올해 증감은 넣은 돈과 수익을 합친 값입니다. 실제로 넣은 돈은 증권사 앱에서 확인하세요.")
        } else if anyContribution {
            lines.append("넣은 돈은 진단 기준에 적어 둔 금액입니다. 증권사 앱 금액과 맞춰 보세요.")
        } else {
            lines.append("올해 넣은 돈은 증권사 앱에서 확인하세요.")
        }
        return Diagnosis(
            kind: .taxAdvantagedOrder,
            status: taxStatus(monthsLeft: monthsLeft, kinds: kinds, filled: filled),
            headline: "세제혜택 계좌 \(tracked.count)개 · 평가액 \(won(balanceTotal))" + shareText,
            action: taxAction(kinds: kinds, monthsLeft: monthsLeft, filled: filled),
            progress: nil,
            detail: lines.joined(separator: "\n")
        )
    }

    /// 가진 계좌 종류만, 사용자가 정한 순서대로.
    static func fillOrder(_ tracked: [LimitAccountInput], order: [AccountKind]) -> [AccountKind] {
        let have = Set(tracked.map(\.kind))
        let ordered = order.filter { have.contains($0) }
        return ordered + have.subtracting(ordered).sorted { $0.label < $1.label }
    }

    /// **올해 한도를 다 채운 종류** (265 · 267번). 진단 기준에 적은 `올해 넣은 돈` 이 한도에 닿았으면 채운 것(`isFull`) —
    /// `다 채움` 단추는 그 칸에 한도를 적는다(모델 그대로). 해가 바뀌면 그 칸이 작년 것이 되어 저절로 풀린다.
    /// 같은 종류가 둘이면(아빠 IRP · 엄마 IRP) **둘 다** 채워야 그 종류를 채운 것으로 본다.
    static func filledKinds(_ tracked: [LimitAccountInput]) -> Set<AccountKind> {
        Set(Dictionary(grouping: tracked, by: \.kind).filter { $0.value.allSatisfy(\.isFull) }.keys)
    }

    /// 10 ~ 12월(남은 달 3 이하)에 **아직 `올해 채움` 이 아닌 IRP · 연금저축** 이 있을 때만 `주의` (265번).
    /// ISA 는 못 채운 한도가 다음 해로 넘어갈 수 있어 주의를 띄우지 않는다. 채웠는지 모르므로 `조치` 로 몰지 않는다.
    /// 그 밖의 달은 할 일이 없다(`지킴`).
    static func taxStatus(monthsLeft: Int, kinds: [AccountKind], filled: Set<AccountKind> = []) -> DiagnosisStatus {
        guard monthsLeft <= 3 else { return .pass }
        return kinds.contains { $0 != .isa && !filled.contains($0) } ? .watch : .pass
    }

    /// **연말에 아직 채움 표시가 없는 연금 계좌** (282번 — 현황판 `지금 할 일` 의 `올해 한도` 줄).
    /// `세제혜택 계좌` 진단이 `주의` 인 때와 **같은 조건**이다 — 판정(`taxStatus`)을 그대로 부른다. 진단이 `지킴` 이면 nil.
    public struct YearEndLimit: Equatable, Sendable {
        /// 채움 표시가 없는 IRP · 연금저축 — 채우는 순서대로. ISA 는 다음 해로 넘어갈 수 있어 넣지 않는다.
        public let kinds: [AccountKind]
        /// 올해 남은 달(이번 달 포함) — 10월 3 · 11월 2 · 12월 1.
        public let monthsLeft: Int
    }

    public static func yearEndLimit(_ input: DiagnosticsInput) -> YearEndLimit? {
        // 진단 기준에서 `세제혜택 계좌` 를 꺼 뒀으면 여기서도 묻지 않는다 (47번) — 끈 것을 다른 자리에서 다시 부르지 않는다.
        guard input.enabledKinds.contains(.taxAdvantagedOrder) else { return nil }
        return yearEndLimit(input.limitAccounts, order: input.contributionOrder,
                            monthsLeft: max(12 - monthOfYear + 1, 0))
    }

    static func yearEndLimit(_ tracked: [LimitAccountInput], order: [AccountKind], monthsLeft: Int) -> YearEndLimit? {
        guard !tracked.isEmpty else { return nil }
        let kinds = fillOrder(tracked, order: order)
        let filled = filledKinds(tracked)
        guard taxStatus(monthsLeft: monthsLeft, kinds: kinds, filled: filled) == .watch else { return nil }
        return YearEndLimit(kinds: kinds.filter { $0 != .isa && !filled.contains($0) }, monthsLeft: monthsLeft)
    }

    /// 연금 계좌는 "해가 바뀌면 사라진다", ISA 는 넘어갈 수 있다고 — 계좌 종류마다 맞는 말로 (239번).
    /// 앱은 세법을 따라가지 않으므로 ISA 쪽은 "가입한 곳의 조건을 확인" 으로 맺는다.
    /// 연말에는 **아직 채움 표시가 없는 것만** 순서대로 말하고, 표시하는 자리를 알려 준다 (265번).
    static func taxAction(kinds: [AccountKind], monthsLeft: Int, filled: Set<AccountKind> = []) -> String {
        let order = kinds.map(\.label).joined(separator: " → ")
        guard monthsLeft <= 3 else {
            return "다음 적립은 \(order) 순서로 채웁니다. 10월부터 연말까지 올해 한도를 채웠는지 다시 챙기라고 알려 드립니다."
        }
        let open = kinds.filter { !filled.contains($0) }
        let pension = open.filter { $0 != .isa }
        let done = kinds.filter { filled.contains($0) }.map(\.label).joined(separator: " · ")
        guard !pension.isEmpty else {
            var text = done.isEmpty ? "" : "올해 다 채움: \(done). "
            if open.contains(.isa) {
                text += "ISA 는 못 채운 납입 한도가 다음 해로 넘어갈 수 있어 서두르지 않아도 됩니다 — 가입한 곳의 조건을 확인하세요."
            } else {
                text += "올해 챙길 것이 없습니다 — 새해가 되면 넣은 돈이 0 부터 다시 셉니다."
            }
            return text
        }
        var text = "올해가 \(monthsLeft)달 남았습니다. 증권사 앱에서 \(open.map(\.label).joined(separator: " → ")) 순서로 올해 한도를 채웠는지 확인하세요."
        text += " IRP · 연금저축은 못 채운 한도가 해가 바뀌면 사라집니다."
        if open.contains(.isa) {
            text += " ISA 는 못 채운 납입 한도가 다음 해로 넘어갈 수 있어 서두르지 않아도 됩니다 — 가입한 곳의 조건을 확인하세요."
        }
        if !done.isEmpty { text += " 올해 다 채움: \(done)." }
        text += " 진단 기준 → 세제혜택 계좌에 올해 넣은 돈을 적어 두면 한도에 닿은 계좌는 다시 묻지 않습니다 — 적어 둔 금액 기준이니 증권사 앱 금액과 한 번 맞춰 보세요."
        return text
    }

    /// 남은 달 계산에만 쓴다. 입력에 월을 따로 받지 않는다.
    private static var monthOfYear: Int {
        Calendar.app.component(.month, from: .now)
    }

    // MARK: - 6) 선저축 비율

    private static func savingsRate(_ input: DiagnosticsInput) -> Diagnosis {
        guard input.monthlyIncome.minorUnits > 0 else {
            return Diagnosis(kind: .savingsRate, status: .unknown,
                             headline: "월 소득을 넣어야 계산할 수 있습니다",
                             action: "구성원마다 자산 탭 → 구성원 줄의 편집 → 월 소득에서 세후 월급을 적으세요 (240번 — 진단 기준에는 합계만 보입니다).",
                             progress: nil)
        }

        let rate = ratio(input.monthlyContribution, of: input.monthlyIncome)
        let floor = decimalToDouble(input.savingsFloor.fraction)
        let floorText = PercentFormatter.integer(input.savingsFloor.fraction)

        let status: DiagnosisStatus
        let action: String
        // 경계는 `Decimal` 로 (245번) — Double 로는 0.1 × 0.8 = 0.08000000000000002 라 정확히 80% 선이 조치로 읽혔다.
        let exactRate = exactRatio(input.monthlyContribution.minorUnits, of: input.monthlyIncome.minorUnits)
        let exactFloor = input.savingsFloor.fraction
        if exactRate >= exactFloor {
            status = .pass
            action = "기준 \(floorText)%를 넘습니다. 월급이 오르면 오른 만큼 적립도 올리면 비율이 유지됩니다."
        } else if exactRate >= exactFloor * 8 / 10 {
            status = .watch
            let need = neededContribution(input)
            action = "기준까지 월 \(KoreanAmountFormatter.abbreviated(need, suffix: "원")) 남았습니다. 월급날 자동이체를 먼저 걸어 두는 것이 가장 확실합니다."
        } else {
            status = .act
            let need = neededContribution(input)
            action = "기준까지 월 \(KoreanAmountFormatter.abbreviated(need, suffix: "원")) 모자랍니다. 쓰고 남은 돈을 모으면 남지 않습니다 — 월급날 먼저 빠져나가게 두세요."
        }

        return Diagnosis(
            kind: .savingsRate,
            status: status,
            headline: "월 소득 \(KoreanAmountFormatter.abbreviated(input.monthlyIncome, suffix: "원")) 중 "
                + "\(KoreanAmountFormatter.abbreviated(input.monthlyContribution, suffix: "원")) 투자 · "
                + "\(percent(rate)) (기준 \(floorText)% 이상)",
            action: action,
            progress: floor > 0 ? min(rate / floor, 1.5) : nil,
            detail: livingCost(input)
        )
    }

    /// **소득 − 투자 = 생활비.** "매월 얼마나 투자하는지 알고 비용을 산출"
    /// (docs/05-roadmap.md 마지막 묶음 3). 투자를 먼저 떼고 남는 돈이 한 달
    /// 살림의 상한이다. 투자가 소득과 같거나 크면 소득 칸이 빠진 것이다.
    private static func livingCost(_ input: DiagnosticsInput) -> String {
        let left = input.monthlyIncome.minorUnits - input.monthlyContribution.minorUnits
        guard left > 0 else {
            return "투자가 소득과 같거나 큽니다 — 구성원의 월급·기타 수입 칸을 확인하세요."
        }
        let living = Money(minorUnits: left, currency: input.monthlyIncome.currency)
        let share = ratio(living, of: input.monthlyIncome)
        return "투자를 뺀 생활비: 월 \(KoreanAmountFormatter.abbreviated(living, suffix: "원")) (소득의 \(percent(share)))"
    }

    private static func neededContribution(_ input: DiagnosticsInput) -> Money {
        let target = Decimals.roundedInt(Decimal(input.monthlyIncome.minorUnits) * input.savingsFloor.fraction,
                                         rounding: .bankers)
        return Money(minorUnits: max(target - input.monthlyContribution.minorUnits, 0),
                     currency: input.monthlyIncome.currency)
    }

    // MARK: - 보조

    // MARK: - 8) 월세 적정성

    /// 연 월세 ÷ 매매가. 상한 안이면 통과, 상한의 1.2배 안이면 주의, 넘으면 조치.
    /// 전세(월세 0)는 판단할 것이 없으니 통과로 본다 — "월세를 안 내는 집" 이
    /// 규칙이 말하는 가장 좋은 상태다.
    private static func rentRatio(_ input: DiagnosticsInput) -> Diagnosis {
        guard input.homePrice.minorUnits > 0 else {
            return Diagnosis(kind: .rentRatio, status: .unknown,
                             headline: "세 든 집의 매매가를 넣어야 계산할 수 있습니다",
                             action: "자산 탭 → 전월세보증금 계좌 → 세 든 집에 매매가와 월세를 넣으세요. 전세면 월세는 0입니다.",
                             progress: nil)
        }
        let capText = PercentFormatter.integer(input.rentCap.fraction)
        guard input.annualRent.minorUnits > 0 else {
            return Diagnosis(kind: .rentRatio, status: .pass,
                             headline: "월세 없음 (전세) · 기준 \(capText)% 이내",
                             action: "월세를 안 내는 집입니다. 보증금이 자라지 않는 돈이라는 점만 궤적이 이미 반영합니다.",
                             progress: 0)
        }

        let rate = ratio(input.annualRent, of: input.homePrice)
        let cap = decimalToDouble(input.rentCap.fraction)
        let rateText = PercentFormatter.oneDecimal(Decimals.fromDouble(rate))

        let status: DiagnosisStatus
        let action: String
        // 경계는 `Decimal` 로 (245번).
        let exactRent = exactRatio(input.annualRent.minorUnits, of: input.homePrice.minorUnits)
        if exactRent <= input.rentCap.fraction {
            status = .pass
            action = "매매가 대비 월세가 기준 안입니다. 세 들어 살며 차액을 굴리는 것이 손해가 아닙니다."
        } else if exactRent <= input.rentCap.fraction * 12 / 10 {
            status = .watch
            action = "기준을 조금 넘습니다. 재계약 때 월세를 낮추거나 보증금을 올려 월세를 줄이는 쪽을 봅니다."
        } else {
            status = .act
            action = "기준을 크게 넘습니다. 이 월세면 같은 집을 사는 쪽이 유리할 수 있습니다 — 매수를 계산해 보거나 더 싼 집을 봅니다."
        }
        return Diagnosis(
            kind: .rentRatio,
            status: status,
            headline: "연 월세가 매매가의 \(rateText)% (기준 \(capText)% 이내)",
            action: action,
            progress: cap > 0 ? min(rate / cap, 1.5) : nil
        )
    }

    /// 국가 배분 머리줄의 미국 · 한국 % — **그 밖까지 셋을 함께 반올림** (251번). 줄마다 따로 반올림하면 `미국 51% · 한국 50%`
    /// (합 101)처럼 나왔고 현황판(최대잔여법, 18번 규칙)과 숫자가 달랐다.
    static func countryPercents(_ input: DiagnosticsInput) -> (us: Int, kr: Int) {
        let base = input.investable.minorUnits
        let us = exactRatio((input.byCountry["US"] ?? .zero(input.investable.currency)).minorUnits, of: base)
        let kr = exactRatio((input.byCountry["KR"] ?? .zero(input.investable.currency)).minorUnits, of: base)
        let other = max(Decimal(0), 1 - us - kr)
        let split = Allocation.integerPercents([us, kr, other])
        return (split[0], split[1])
    }

    /// 판정용 정확한 비율 (245번). 표시용 `ratio`(Double)와 따로 둔다 — 경계에서 한 단계 나쁘게 읽히지 않게.
    static func exactRatio(_ value: Int, of base: Int) -> Decimal {
        guard base != 0 else { return 0 }
        return Decimal(value) / Decimal(base)
    }

    private static func ratio(_ value: Money, of base: Money) -> Double {
        guard base.minorUnits != 0 else { return 0 }
        return Double(value.minorUnits) / Double(base.minorUnits)
    }

    /// 비중은 정수로 적는다. 소수 첫째 자리는 산만하기만 하고 판단을 안 바꾼다
    /// (docs/08-feedback.md 18번).
    private static func percent(_ value: Double) -> String {
        PercentFormatter.integer(Decimals.fromDouble(value)) + "%"
    }

    /// 비중끼리의 **차이**는 퍼센트가 아니라 퍼센트포인트다.
    ///
    /// 목표 60%, 실제 38.6% 의 간격은 21.4%p 이지 21.4% 가 아니다.
    /// 21.4% 라고 쓰면 "60%의 21.4%" 로 읽혀 12.8%p 로 오해된다.
    private static func points(_ value: Double) -> String {
        PercentFormatter.integer(Decimals.fromDouble(value)) + "%p"
    }

    private static func decimalToDouble(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    private static func format(_ value: Double) -> String {
        value == value.rounded() ? "\(Int(value))" : "\(value)"
    }

    // MARK: - 7) 목표 비중

    /// 목표에서 벗어난 종목이 있는가. **목표를 안 정한 것도 센다.**
    ///
    /// 이 앱은 "좋고 나쁨을 판정하지 않는다" 를 원칙으로 두지만, 목표 비중은
    /// 사용자가 스스로 정한 기준이다. 그 기준에서 얼마나 벗어났는지를 말하는
    /// 것은 판정이 아니라 **거울**이다.
    private static func targetWeights(_ input: DiagnosticsInput) -> Diagnosis {
        guard input.totalHoldings > 0 else {
            return Diagnosis(kind: .targetWeights, status: .unknown,
                             headline: "종목을 먼저 등록하세요",
                             action: "종목마다 목표 비중을 정해 두면 어긋날 때 알려 드립니다.",
                             progress: nil)
        }

        if input.untargetedHoldings > 0 {
            let done = input.totalHoldings - input.untargetedHoldings
            return Diagnosis(
                kind: .targetWeights, status: .act,
                headline: "목표 비중을 안 정한 종목이 \(input.untargetedHoldings)개 있습니다",
                action: "자산 탭 → 구성원 → 목표 비중에서 정하세요. 목표가 없으면 어긋났는지도 알 수 없습니다.",
                progress: Double(done) / Double(input.totalHoldings)
            )
        }

        guard input.driftingHoldings > 0 else {
            return Diagnosis(
                kind: .targetWeights, status: .pass,
                headline: "모든 종목이 목표 비중 안에 있습니다",
                action: "이대로 두면 됩니다. 적립만 계속하세요.",
                progress: 1
            )
        }

        let onTrack = input.totalHoldings - input.driftingHoldings
        return Diagnosis(
            kind: .targetWeights,
            status: input.driftingHoldings * 2 >= input.totalHoldings ? .act : .watch,
            headline: "목표에서 벗어난 종목이 \(input.driftingHoldings)개 있습니다",
            action: "파는 대신 다음 적립을 모자란 쪽에 넣어 맞춰 가세요. 목표 비중 화면이 얼마씩 넣을지 계산해 줍니다.",
            progress: Double(onTrack) / Double(input.totalHoldings)
        )
    }
}
