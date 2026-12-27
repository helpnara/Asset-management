import Core
import Foundation
import CoreData

/// 계획의 가정. 가구당 하나만 둔다.
///
/// 지금은 가구 전체를 하나의 숫자로 굴린다. 구성원별 적립 계획·연금·목돈 이벤트는
/// M2 후반에 세분화한다. 먼저 궤적 한 줄을 끝까지 그려 보는 것이 순서다.
extension Plan {
    // MARK: 진단 기준
    //
    // 전부 사용자가 고칠 수 있는 값이다. 기본값은 흔히 쓰는 수치일 뿐
    // 정답이 아니다. CloudKit 제약 때문에 모두 기본값을 갖는다 (ADR-0001).

    // `init(context:)` 를 따로 두지 않는다. `NSManagedObject` 가 이미 주는
    // 이니셜라이저와 이름이 같아 **자기를 부르는 무한 재귀**가 된다.
}

/// 특정 시점에 **밖에서 들어오거나 밖으로 나가는** 큰돈. 퇴직금 · 상여 · 상속.
///
/// 자산 탭 안의 이동(보증금 → 현금, 현금 → 집)은 목돈이 아니다 — 두 계좌 금액만 고친다 (210번).
/// 순자산에서 출발하는 셈(궤적 · 증감 분해 · 회고 · 계획선)이 그 이동을 두 번 센다.
extension CashEvent {
    convenience init(context: NSManagedObjectContext,
                     date: Date = .now, label: String = "",
                     amountMinor: Int = 0, sortIndex: Int = 0) {
        self.init(context: context)
        self.date = date
        self.label = label
        self.amountMinor = amountMinor
        self.sortIndex = sortIndex
    }
}

/// 은퇴 후 들어오는 소득. 국민연금 · 퇴직연금 · 개인연금 · 임대소득.
///
/// **금액은 오늘 돈 기준으로 적는다.** "65세부터 월 150만원"의 150만원은
/// 지금 물가로 말한 것이지 20년 뒤의 액면가가 아니다.
extension IncomeStream {
    convenience init(context: NSManagedObjectContext, label: String = "", monthlyAmountMinor: Int = 0, startYear: Int? = nil,
         sortIndex: Int = 0) {
        self.init(context: context)
        self.label = label
        self.monthlyAmountMinor = monthlyAmountMinor
        self.startYear = startYear ?? (Calendar.app.component(.year, from: .now) + 20)
        self.sortIndex = sortIndex
    }
}

extension IncomeStream {
    var monthlyAmount: Money { Money(minorUnits: monthlyAmountMinor, currency: .krw) }

    var input: IncomeStreamInput {
        IncomeStreamInput(
            label: label,
            monthlyAmount: monthlyAmount,
            startYear: startYear,
            endYear: endYear > 0 ? endYear : nil,
            isInflationLinked: isInflationLinked
        )
    }
}

extension CashEvent {
    var amount: Money { Money(minorUnits: amountMinor, currency: .krw) }
    var isInflow: Bool { amountMinor >= 0 }

    /// **오늘 이후 날짜인가** (188번). 오늘 당일은 아니다 — 오늘 받은 것은 오늘
    /// 적은 잔고에 들어 있다. 앞으로의 궤적 · 1페이지 · `이미 반영됨` 토글이
    /// 모두 이 하나로 가른다. `Projection.eventMonth` 와 같은 날짜 견주기다.
    func isUpcoming(now: Date = .now, calendar: Calendar = .app) -> Bool {
        calendar.startOfDay(for: date) > calendar.startOfDay(for: now)
    }

    /// 앞으로의 궤적에 실제로 들어가는가 — 오늘 이후이고, 미리 받아 넣어 둔
    /// 것이 아닐 때. 궤적 끝(지평선) 밖인지는 궤적을 굴려 봐야 알므로 여기서
    /// 보지 않는다.
    func countsForward(now: Date = .now, calendar: Calendar = .app) -> Bool {
        isUpcoming(now: now, calendar: calendar) && !isAlreadyReflected
    }
}

extension Plan {
    var annualReturn: Ratio { Ratio(basisPoints: annualReturnBP) }
    var withdrawalRate: Ratio { Ratio(basisPoints: withdrawalRateBP) }
    var savingsFloor: Ratio { Ratio(basisPoints: savingsFloorBP) }
    var illiquidCap: Ratio { Ratio(basisPoints: illiquidCapBP) }
    /// **미국 목표 비중은 한 군데다** (A4). 가족 자산 배분의 지역 목표에 미국이
    /// 적혀 있으면 그것이고, 없으면 계획의 `usTargetBP` (기본 50%) 다. 예전에는
    /// 두 화면이 서로 다른 값을 들고 있어 "목표 없음" 과 "미국 50%" 를 동시에
    /// 말했다.
    var usTarget: Ratio {
        if let bp = familyUSTargetBP { return Ratio(basisPoints: bp) }
        return Ratio(basisPoints: usTargetBP)
    }

    /// 가족 자산 배분에 적힌 미국 목표. 없으면 `nil`.
    ///
    /// **지역 목표를 하나라도 적었으면 미국 0% 도 목표다** (242번). 예전에는 미국 줄의 `targetBP > 0` 만 봐서,
    /// `한국 100 · 미국 0` 을 적은 집이 "목표 없음" 으로 읽혀 진단 기준의 기본 50% 로 돌아갔다.
    /// 지역 목표가 모두 0 이면(아직 아무것도 안 적음) 그대로 `nil`.
    var familyUSTargetBP: Int? {
        guard let targets = household?.familyTargets as? Set<FamilyTarget> else { return nil }
        let region = FamilyAllocation.canonical(Array(targets)).filter { $0.dimension == .region }
        guard region.contains(where: { $0.targetBP > 0 }) else { return nil }
        return region.first { $0.key == Region.unitedStates.rawValue }?.targetBP ?? 0
    }
    /// **자산군 목표를 투자자산 기준으로 옮겼다는 표지** (257번). 화면에서 안 쓰는 `mixToleranceBP` 칸(173번)을
    /// 빌린다 — 새 칸을 두면 모델 판 · CloudKit 재배포가 따라온다. 가족 기기끼리 동기화되고 백업에도 실려서,
    /// 표지가 없는 옛 백업을 되돌리면 그 목표를 한 번 더 옮긴다(옛 백업의 목표는 옛 기준이므로 그것이 맞다).
    static let investableBasisMarker = -257

    var assetClassTargetsAreInvestableBased: Bool { mixToleranceBP == Self.investableBasisMarker }

    /// 국가 배분의 허용 오차. **목표 비중 허용 오차와 같은 값**이다 (173번) —
    /// 사용자가 둘을 따로 둘 이유가 없다고 했다. `mixToleranceBP` 칸은 남아 있지만
    /// 화면에서 고치지 않고 읽지도 않는다 (스키마는 안 건드린다).
    var mixTolerance: Ratio { Ratio(basisPoints: driftToleranceBP) }

    /// 목표 비중 판정 기준. 퍼센트포인트 하나다.
    var driftTolerance: Allocation.Tolerance {
        Allocation.Tolerance(absolute: Ratio(basisPoints: driftToleranceBP))
    }

    /// 계획에서 사람이 고칠 수 있는 값들을 한 줄로 묶은 지문.
    ///
    /// 화면이 이걸 지켜보다 달라지면 `touch()` 를 부른다. 필드마다 `onChange`
    /// 를 붙이면 스무 개가 되고, 하나 빠뜨려도 티가 안 난다.
    var editFingerprint: String {
        let numbers: [Int] = [
            startYear, retirementYear, horizonYear, monthlyContributionMinor,
            contributionGrowthBP, annualReturnBP, inflationBP, postRetirementReturnBP, lowYieldReturnBP,
            realEstateReturnBP, bondReturnBP, commodityReturnBP, targetAmountMinor, monthlySpendingMinor,
            annualHobbyMinor, annualMedicalMinor, targetIsAuto ? 1 : 0,
            withdrawalRateBP, monthlyIncomeMinor, savingsFloorBP, illiquidCapBP,
            usTargetBP, mixToleranceBP, driftToleranceBP,
            usesMemberContributions ? 1 : 0
        ]
        let texts: [String] = [
            title, asOfNote, declaration, "\(startedOn?.timeIntervalSince1970 ?? 0)",
            disabledDiagnosesRaw, contributionOrderRaw
        ]
        return (numbers.map { String($0) } + texts).joined(separator: Self.fingerprintSeparator)
    }

    /// **계획선을 다시 굴려야 하는지** 보는 지문 (288번) — 사람이 고치는 값에 적립 금액 이력을 더한 것.
    ///
    /// 이력은 `editFingerprint` 에 넣지 않는다. 그 지문이 달라지면 화면이 `마지막 수정` 을 찍고 변경 이력에
    /// 적는데, 이력은 앱이 적는 칸이라 사람이 고친 것으로 세면 안 된다. 계획선을 들고 있는 화면은 이것을 본다.
    var lineFingerprint: String { editFingerprint + Self.fingerprintSeparator + contributionStepsRaw }

    /// 지문의 칸을 가르는 글자 — 사람이 칠 수 없는 제어 문자(US, 0x1F).
    ///
    /// 예전에는 숫자를 `-` 로, 글자를 `|` 로 이었다. 그런데 **음수가 칸을 하나 밀었다** (283번에 찾음) —
    /// 257번이 `mixToleranceBP` 에 표지 `-257` 을 적은 뒤로 `…-5000--257-300` 이 빈 칸 하나를 더 만들어,
    /// 그 뒤 칸(`비중 허용 오차` · `구성원별 적립` · 글자 칸 전부)의 이름이 하나씩 더 밀려 적혔다.
    /// 제목에 `|` 를 넣어도 같았다. 값에 무엇이 들어 있든 갈라지지 않는 글자로 잇는다.
    static let fingerprintSeparator = "\u{1F}"

    /// 켜 둔 진단 규칙. 화면과 계산이 같은 값을 읽는다.
    var enabledDiagnoses: Set<DiagnosisKind> {
        get {
            let disabled = Set(disabledDiagnosesRaw.split(separator: ",")
                .compactMap { DiagnosisKind(rawValue: String($0)) })
            return Set(DiagnosisKind.allCases).subtracting(disabled)
        }
        set {
            let disabled = Set(DiagnosisKind.allCases).subtracting(newValue)
            disabledDiagnosesRaw = disabled.map(\.rawValue).sorted().joined(separator: ",")
        }
    }

    /// 세제혜택 계좌를 채우는 순서.
    var contributionOrder: [AccountKind] {
        get {
            let saved = contributionOrderRaw.split(separator: ",")
                .compactMap { AccountKind(rawValue: String($0)) }
            return saved.isEmpty ? Diagnostics.defaultContributionOrder : saved
        }
        set { contributionOrderRaw = newValue.map(\.rawValue).joined(separator: ",") }
    }

    /// 지문의 자리마다 사람이 읽는 이름. **순서가 `editFingerprint` 와 같아야
    /// 한다** — 어긋나면 변경 이력이 엉뚱한 항목 이름을 적는다.
    ///
    /// **실제로 어긋나 있었다** (283번). 67번(빌드 57)에서 지문에 `postRetirementReturnBP` 를 넣으며 이름을 안 넣어,
    /// 석 달 동안 여덟째 칸부터 이름이 하나씩 밀려 적혔다 — `목표 금액` 을 고치면 `월 생활비`. 257번 뒤로는 음수 표지가
    /// 칸을 하나 더 밀었다(`fingerprintSeparator`). 넷째 칸인 `월 적립` 은 줄곧 맞았다.
    /// 칸마다 제 이름이 나오는지는 `PlanFieldLabelTests` 가 본다 — 표지가 적힌 계획 · 제목에 `|` 가 든 계획으로도.
    ///
    /// 같은 날 `채권` · `금 · 원자재` 기대수익률(D6 에서 생긴 칸)도 넣었다 — 지문에 없어서 그 둘을 고치면
    /// `마지막 수정` 도 안 찍히고 변경 이력에도 안 남았다.
    static let fieldLabels: [String] = [
        "시작 연도", "은퇴 연도", "지평선", contributionLabel, "적립 증가율",
        "연 기대수익률", "물가상승률", "은퇴 후 기대수익률", "저금리 수익률", "부동산 상승률",
        "채권 수익률", "금 · 원자재 수익률",
        "목표 금액", "월 생활비", "연 취미 · 여행", "연 병원비", "목표 금액 자동 계산",
        "인출률", "월 소득", "저축률 하한",
        "비유동 자산 상한", "미국 목표 비중", "지역 허용 오차", "비중 허용 오차",
        "구성원별 적립",
        // `|` 뒤의 글자 항목들. 같은 순서다.
        "1페이지 제목", "기준 시점", "선언문", "수립일",
        "진단 규칙", "세제혜택 순서"
    ]

    /// 계획의 `매월 적립` 이 변경 이력에 적히는 이름. 결산의 `…으로 올리기` 가 같은 이름으로 남기고,
    /// 그 이름으로 "이번 해에 이미 고쳤나" 를 읽는다 (283번).
    static let contributionLabel = "월 적립"

    /// 지문을 칸으로 가른다 — 숫자 칸들 뒤에 글자 칸들. 빈 글자 칸도 한 칸이다.
    static func fingerprintFields(_ text: String) -> [String] {
        text.components(separatedBy: fingerprintSeparator)
    }

    /// 두 지문을 견줘 **무엇이 달라졌는지** 이름으로 돌려준다
    /// (docs/08-feedback.md 29번). 값 자체는 남기지 않는다 — 이력이 금액
    /// 목록이 되면 남에게 보여줄 수 없는 화면이 된다.
    static func changedLabels(from before: String, to after: String) -> [String] {
        let old = fingerprintFields(before)
        let new = fingerprintFields(after)
        guard old.count == new.count else { return [] }
        return zip(old, new).enumerated().compactMap { index, pair in
            guard pair.0 != pair.1, fieldLabels.indices.contains(index) else { return nil }
            return fieldLabels[index]
        }
    }

    /// **지나온 계획선을 다시 그리는 칸**이 얼마에서 얼마로 바뀌었나 (292번) — `연 기대수익률 8.0% → 7.0%`.
    ///
    /// 계획선은 출발일에서 지금의 가정으로 통째로 굴린다(`PlanTrack`). 그래서 이 칸들을 고치면 지난 주들의
    /// `계획 대비` 까지 달라진다 — 뒤처져 있을 때 기대수익률을 낮추면 `계획대로` 가 된다. 막지는 않되 남긴다.
    /// 금액 칸은 여기 없다(이력에 금액을 적지 않는다, 29번) — 적립 금액은 고친 날부터만 바뀐다(288번).
    static func planLineChanges(from before: String, to after: String) -> [String] {
        let old = fingerprintFields(before)
        let new = fingerprintFields(after)
        guard old.count == new.count, old.count == fieldLabels.count else { return [] }
        return zip(old, new).enumerated().compactMap { index, pair in
            guard pair.0 != pair.1 else { return nil }
            let label = fieldLabels[index]
            if planLineRateLabels.contains(label), let from = Int(pair.0), let to = Int(pair.1) {
                return "\(label) \(percentText(from)) → \(percentText(to))"
            }
            if label == "수립일", let from = Double(pair.0), let to = Double(pair.1) {
                // 수립일이 비어 있던 계획(0)은 새 날짜만 적는다.
                let target = DateText.full(Date(timeIntervalSince1970: to))
                return from > 0 ? "\(label) \(DateText.full(Date(timeIntervalSince1970: from))) → \(target)" : "\(label) → \(target)"
            }
            return nil
        }
    }

    /// 지나온 계획선의 기울기를 정하는 비율 칸들 — `fieldLabels` 의 이름 그대로.
    static let planLineRateLabels: Set<String> = [
        "적립 증가율", "연 기대수익률", "저금리 수익률", "부동산 상승률", "채권 수익률", "금 · 원자재 수익률"
    ]

    /// bp → `8.0%` · `8.25%`.
    private static func percentText(_ basisPoints: Int) -> String {
        let whole = basisPoints / 100
        let rest = abs(basisPoints % 100)
        return rest % 10 == 0 ? "\(whole).\(rest / 10)%" : "\(whole).\(rest < 10 ? "0" : "")\(rest)%"
    }

    /// 계획을 고친 시각을 찍는다. **값이 실제로 달라졌을 때만** 찍어야
    /// 화면을 열기만 해도 날짜가 바뀌는 일이 없다.
    func touch() {
        let now = Date.now
        // 같은 편집 흐름에서 여러 번 불려도 초 단위로 뭉갠다.
        if let updatedAt, now.timeIntervalSince(updatedAt) < 1 { return }
        updatedAt = now
    }
    // MARK: - 은퇴 목표 금액 자동 계산 (154번)

    /// 해마다 크게 나가는 돈 — 취미 · 여행 + 병원비. **달이 아니라 해**다.
    var extraAnnualSpending: Money {
        Money(minorUnits: annualHobbyMinor + annualMedicalMinor, currency: .krw)
    }

    /// 4% 규칙으로 센 은퇴 목표 금액. 넣을 것이 하나도 없으면 `nil`.
    ///
    /// **25 를 상수로 박지 않는다.** 이 앱에는 이미 인출률 기준(진단 기준 화면,
    /// 기본 4%)이 있고 자산 진단이 그 값으로 필요 자금을 판정한다. 목표 금액만
    /// 25 로 박으면 기준을 3.5% 로 바꾼 사람에게 **두 숫자가 어긋난다.**
    /// 인출률의 역수를 쓰면 기본값에서는 ×25 와 똑같고, 기준을 바꾸면 따라간다.
    var autoTargetAmount: Money? {
        Diagnostics.requiredNestEgg(monthlySpending: monthlySpending,
                                    extraAnnual: extraAnnualSpending,
                                    withdrawalRate: withdrawalRate)
    }

    /// 자동 목표에 들어가는 값들 — 하나라도 달라지면 목표 금액을 다시 쓴다.
    var autoTargetKey: String {
        "\(monthlySpendingMinor)-\(annualHobbyMinor)-\(annualMedicalMinor)-\(withdrawalRateBP)"
    }

    /// **계산한 목표를 칸에 써 넣는다** (154번 → 247번). 궤적 · 진단 · 1페이지 · 시뮬레이션이 `targetAmountMinor` 를
    /// 읽는다. 예전에는 계획 탭만 이 일을 해서, 진단 기준에서 생활비 · 인출률을 고치면 계획 탭을 열기 전까지 다른 화면이
    /// 옛 목표를 보였다. 이제 두 화면이 같은 함수를 부른다. 값이 같으면 쓰지 않는다(`마지막 수정` 이 찍히지 않게).
    func refreshAutoTarget() {
        let next = autoTargetAmount?.minorUnits ?? 0
        if targetAmountMinor != next { targetAmountMinor = next }
    }

    /// 목표 금액 아래 작은 글씨로 적는 **셈법 설명** (154번 · 13번 사용자).
    ///
    /// 처음에는 `(월 400만 × 12 + 600만 + 300만) × 25` 처럼 **금액을 넣은 수식**을
    /// 적었는데, 그러면 금액 가리기를 켠 사람에게는 가려야 하고 — 가리고 나면
    /// 무슨 말인지 알 수 없는 줄이 된다. **말로 적으면 가릴 것이 없다.**
    var autoTargetExplanation: String {
        let base = "(월 생활비 × 12개월 + 연 취미 · 여행 + 연 병원비)"
        let multiple = Plan.multipleText(withdrawalRateBP)
        // 기본값(4%)일 때는 사용자가 아는 이름으로 부른다.
        if withdrawalRateBP == 400 {
            return "4% 규칙에 따라 \(base) × 25 로 산출"
        }
        let rate = PercentFormatter.oneDecimal(withdrawalRate.fraction)
        return "인출률 \(rate)% 기준 \(base) × \(multiple) 로 산출"
    }

    /// 인출률의 역수 — 4% → `25`, 3.5% → `28.6`. 정수로 떨어지면 소수점을 안 적는다.
    /// 정수 셈만 쓴다: 100,000 ÷ bp 가 곧 배수의 10배다.
    static func multipleText(_ basisPoints: Int) -> String {
        guard basisPoints > 0 else { return "—" }
        let tenths = (100_000 + basisPoints / 2) / basisPoints
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
    }

    var monthlySpending: Money { Money(minorUnits: monthlySpendingMinor, currency: .krw) }

    /// **은퇴 뒤 달마다 실제로 꺼내 쓰는 돈** (154번 3, 2026-09-18 사용자).
    ///
    /// 월 생활비에 **해마다 나가는 돈을 열두 달로 나눠** 더한다. 목표 금액은
    /// 이 돈의 25배(인출률의 역수)로 정해 놓고 궤적에서는 생활비만 꺼내 쓰면,
    /// "9.9억이 필요하다" 면서 정작 9.9억을 안 쓰는 궤적이 된다 — 한 앱 안에서
    /// 두 숫자가 서로 다른 말을 하게 된다.
    ///
    /// 나눗셈은 반올림한다. 버리면 한 해에 열한 원까지 새는데, 그 한 푼이
    /// 목표와 인출을 어긋나게 하는 씨앗이다.
    var monthlyRetirementSpending: Money {
        let extra = annualHobbyMinor + annualMedicalMinor
        return Money(minorUnits: monthlySpendingMinor + (extra + 6) / 12, currency: .krw)
    }
    var monthlyIncome: Money { Money(minorUnits: monthlyIncomeMinor, currency: .krw) }
    var contributionGrowth: Ratio { Ratio(basisPoints: contributionGrowthBP) }
    var inflation: Ratio { Ratio(basisPoints: inflationBP) }
    var postRetirementReturn: Ratio { Ratio(basisPoints: postRetirementReturnBP) }
    var lowYieldReturn: Ratio { Ratio(basisPoints: lowYieldReturnBP) }
    var realEstateReturn: Ratio { Ratio(basisPoints: realEstateReturnBP) }
    var monthlyContribution: Money { Money(minorUnits: monthlyContributionMinor, currency: .krw) }
    var targetAmount: Money { Money(minorUnits: targetAmountMinor, currency: .krw) }

    var yearsToRetirement: Int {
        max(retirementYear - Calendar.app.component(.year, from: .now), 0)
    }

    /// 오늘 잔고에서 은퇴 시점까지 굴린다.
    ///
    /// 이미 반영된 목돈은 넣지 않는다. 현재 잔고에 이미 들어 있는데 또 더하면
    /// 두 번 세는 셈이 된다.
    func projection(
        from balance: Money,
        cashEvents: [CashEvent] = [],
        incomes: [IncomeStream] = [],
        members: [Member] = [],
        calendar: Calendar = .app
    ) -> ProjectionResult {
        Projection.run(
            projectionInput(from: balance, cashEvents: cashEvents, incomes: incomes,
                            members: members, calendar: calendar),
            calendar: calendar
        )
    }

    /// 실제로 굴릴 월 적립액. 구성원별로 나눠 넣고 있으면 그 합이다.
    ///
    /// **월 적립을 읽는 자리는 전부 여기를 거친다** (docs/08-feedback.md 51번).
    /// `monthlyContributionMinor` 를 직접 읽으면 구성원별로 나눠 넣는 집에서
    /// 계획에 남은 옛 값(대개 0)을 보게 된다 — 시뮬레이션 손잡이와 현황판
    /// 한 줄이 그렇게 어긋나 있었다.
    ///
    /// **회사 매칭을 더한다** (194번 E4). 09-06 결정은 "궤적 · 시뮬레이션은 본인 + 회사
    /// 합계" — 실제로 그만큼 쌓이기 때문이다. 구성원 궤적 · 1페이지는 합계였는데 가족
    /// 궤적 · 계획선 · 시뮬레이션만 본인 몫이라, 매칭이 있는 집의 궤적이 낮게 그려졌다.
    /// 저축률 진단은 내 소득에서 나가는 돈만 봐야 하므로 `ownMonthlyContribution` 을 쓴다.
    func effectiveMonthlyContribution(members: [Member]) -> Money {
        guard usesMemberContributions else { return monthlyContribution }
        return Money(minorUnits: members.reduce(0) { $0 + $1.monthlyContributionMinor + $1.employerMatchMinor },
                     currency: .krw)
    }

    // MARK: - 적립 금액 이력 (288번, 모델 7판)

    /// 적립 금액을 고친 날들 — 날짜 순. 계획선이 읽는다(`projectionInput(asOf:)`).
    var contributionSteps: [ContributionStep] { ContributionSteps.parse(contributionStepsRaw) }

    /// **지금 가족 월 적립을 이력에 맞춘다.** 적은 것이 있으면 true.
    ///
    /// 금액을 고치는 자리가 여럿이다 — 계획의 `매월 적립`, 구성원마다의 적립 · 회사 매칭, `구성원별로 나눠 넣기` 를
    /// 켜고 끄기, 결산의 `…으로 올리기`. 자리마다 적게 하면 하나 빠져도 티가 안 난다. 그래서 **합계가 달라진 것을
    /// 보고** 적는다(`RootView`). 처음 적을 때는 계획을 만든 날로 적는다 — "이 금액은 처음부터" 다.
    ///
    /// 손댄 적 없는 계획(첫 실행이 만든 빈 껍데기)에는 안 적는다 — 치울 것을 건드리지 않는다(167번).
    /// `마지막 수정` 도 안 찍는다 — 사람이 고친 것이 아니다.
    @discardableResult
    func recordContribution(members: [Member], now: Date = .now, calendar: Calendar = .app) -> Bool {
        guard !isGone, !isUntouched else { return false }
        let next = ContributionSteps.recording(contributionSteps,
                                               monthly: effectiveMonthlyContribution(members: members),
                                               on: now, baseline: createdAt, calendar: calendar)
        let raw = ContributionSteps.encode(next, calendar: calendar)
        guard raw != contributionStepsRaw else { return false }
        contributionStepsRaw = raw
        return true
    }

    // MARK: - 실제 넣는 금액 (292번, 모델 8판)

    /// 계획과 다르게 넣는다고 적어 둔 줄들 — 날짜 순. 비었으면 늘 계획대로다.
    var actualContributionSteps: [ActualStep] { ActualSteps.parse(actualContributionStepsRaw) }

    /// **계획 금액과 실제 넣는 금액을 함께 읽는 일정** — 넣은 돈 어림과 "계획을 따라가고 있나" 가 이것을 쓴다.
    ///
    /// 계획 이력의 마지막 줄이 지금 금액과 다르면(관리자 기기가 아직 적기 전 · 참가자 기기) 오늘 고친 것으로 쳐서
    /// 읽는다 — 저장은 하지 않는다. 이력이 비었으면 지금 금액 하나로 센다(예전 그대로).
    func contributionSchedule(members: [Member], now: Date = .now, calendar: Calendar = .app) -> ContributionSchedule {
        let current = effectiveMonthlyContribution(members: members)
        let recorded = contributionSteps
        let steps = recorded.isEmpty ? [] : ContributionSteps.recording(recorded, monthly: current, on: now,
                                                                        baseline: createdAt, calendar: calendar)
        return ContributionSchedule(plan: steps, actual: actualContributionSteps, fallback: current)
    }

    /// 그날부터 실제로 넣는 금액을 적는다. `monthly` 가 nil 이면 그날부터 다시 계획대로.
    /// **계획을 고친 것이 아니다** — `마지막 수정` 을 찍지 않고 계획선도 그대로다.
    func setActualContribution(_ monthly: Money?, from date: Date, calendar: Calendar = .app) {
        let next = ActualSteps.setting(actualContributionSteps, monthly: monthly, from: date, calendar: calendar)
        actualContributionStepsRaw = ActualSteps.encode(next, calendar: calendar)
    }

    /// 그 날짜의 줄을 지운다.
    func removeActualContribution(at date: Date, calendar: Calendar = .app) {
        actualContributionStepsRaw = ActualSteps.encode(ActualSteps.removing(actualContributionSteps, at: date),
                                                        calendar: calendar)
    }

    /// 가족 월 소득 — 구성원마다 적은 월급 · 기타 수입의 합, 아무도 안 적었으면 계획의 한 칸.
    /// 진단과 궤적(`수익 > 연봉`)이 같은 값을 쓴다.
    func familyMonthlyIncomeMinor(_ members: [Member]) -> Int {
        let memberIncome = members.reduce(0) { $0 + $1.monthlySalaryMinor + $1.otherIncomeMinor }
        return memberIncome > 0 ? memberIncome : monthlyIncomeMinor
    }

    /// **본인 부담만** — 저축률(선저축 비율) 진단이 쓴다. 회사가 넣어 주는 돈을 내 저축으로
    /// 세면 저축률이 실제보다 높게 나온다 (09-06 결정).
    func ownMonthlyContribution(members: [Member]) -> Money {
        guard usesMemberContributions else { return monthlyContribution }
        return Money(minorUnits: members.reduce(0) { $0 + $1.monthlyContributionMinor },
                     currency: .krw)
    }

    /// **한 사람 몫의 월 적립.** 구성원 궤적과 1페이지 미니 바차트가 함께 쓴다
    /// (docs/08-feedback.md 33번).
    ///
    /// 구성원별로 나눠 넣고 있으면 그 사람 칸의 값(본인 + 회사 매칭)이다.
    /// 안 나눠 넣고 있으면 계획에 한 덩어리로만 있으므로 **자산 비중대로**
    /// 나눈다 — 그러지 않으면 그 사람 몫이 0이 되어 궤적이 자라지 않는다.
    /// 자산이 없으면 0이다. 없는 돈을 나눠 줄 근거가 없다.
    ///
    /// `among` — 가구를 모르는 자료(체험 자료는 구성원이 가구에 안 매달려 있다)에서 함께 나눌 사람들.
    /// 가구를 알면 가구의 구성원이 먼저다.
    func memberMonthlyContributionMinor(_ member: Member, familyTotal: Money, among known: [Member]? = nil) -> Int {
        if usesMemberContributions {
            return member.monthlyContributionMinor + member.employerMatchMinor
        }
        let mine = member.netTotalMinor
        // **나누는 몫은 순자산이 양수인 사람끼리** (194번 E6). 음수인 사람(주담대만 있는
        // 사람)은 0 을 받는데 분모에는 그 음수가 들어가 있어서, 몫의 합이 100% 를 넘었다
        // (엄마 6억 · 아빠 −1억이면 엄마 120%). 가구의 구성원을 알면 양수끼리 더한다.
        let household = (member.household?.members as? Set<Member>).map { Array($0) }
        let family = (household ?? known)?.filter { !$0.isGone }
        let positiveTotal = family.map { $0.reduce(0) { $0 + max($1.netTotalMinor, 0) } }
            ?? familyTotal.minorUnits
        guard positiveTotal > 0, mine > 0 else { return 0 }
        // **몫의 합이 계획의 `매월 적립` 과 같아야 한다** (288번). 몫마다 만분율로 내림하면 합이 모자라
        // `이번 달 적립` 이 계획 100만원에 `99만원` 이라고 적혔다. 가구를 알면 최대잔여법으로 한꺼번에 나눈다 —
        // 만원 단위로 적은 금액은 몫도 만원 단위다. 순서는 id 로 정한다(어느 기기에서나 같은 답).
        if let family, !family.isEmpty {
            let ordered = family.sorted { $0.id.uuidString < $1.id.uuidString }
            if let index = ordered.firstIndex(where: { $0.id == member.id }) {
                let unit = monthlyContributionMinor % 10_000 == 0 ? 10_000 : 1
                return SafeMath.apportion(monthlyContributionMinor,
                                          weights: ordered.map { max($0.netTotalMinor, 0) }, unit: unit)[index]
            }
        }
        // 정수로만 센다 (ADR-0003 — 금액에 Double 을 쓰지 않는다).
        // **비중을 먼저** 내도 `mine × 10,000` 이 먼저 넘칠 수 있다 (159번).
        // `SafeMath.share` 가 넘칠 때만 `Decimal` 로 돌아간다.
        let shareBP = SafeMath.share(mine, times: 10_000, over: positiveTotal)
        return SafeMath.share(monthlyContributionMinor, times: shareBP, over: 10_000)
    }

    /// **한 사람 몫의 궤적.** 구성원 궤적 화면과 로드맵 분해 시트가 같은 계산을
    /// 쓴다 (85번). 은퇴 해를 넘겨 그려야 할 때(정거장이 그 사람 은퇴 뒤면)
    /// `through` 로 끝 해를 늘린다.
    func memberProjection(_ member: Member, balance: Money, monthlyMinor: Int,
                          through year: Int? = nil, calendar: Calendar = .app) -> ProjectionResult {
        Projection.run(memberProjectionInput(member, balance: balance, monthlyMinor: monthlyMinor,
                                             through: year, calendar: calendar),
                       calendar: calendar)
    }

    /// 굴리기 전의 **값**. 관리 객체를 안 들고 있으므로 주 스레드 밖으로
    /// 건넬 수 있고, `Hashable` 이라 `.task(id:)` 의 열쇠가 된다 (157번).
    func memberProjectionInput(_ member: Member, balance: Money, monthlyMinor: Int,
                               through year: Int? = nil,
                               calendar: Calendar = .app) -> ProjectionInput {
        let now = calendar.startOfDay(for: .now)
        let endYear = max(member.retirementYear, year ?? member.retirementYear)
        return ProjectionInput(
            startDate: now,
            endDate: Plan.endDate(retirementYear: endYear, notBefore: now, calendar: calendar),
            buckets: buckets(of: [member], total: balance),
            monthlyContribution: Money(minorUnits: monthlyMinor, currency: .krw),
            annualReturn: annualReturn,
            annualContributionGrowth: contributionGrowth,
            inflation: inflation,
            // **그 사람의 은퇴 해에서 적립을 멈춘다** (194번 3단계). 정거장이 은퇴 뒤면
            // 끝 해를 늘려 그리는데, 은퇴 날짜를 안 넘겨서 그 해까지 적립이 이어졌다.
            retirementDate: Plan.endDate(retirementYear: member.retirementYear, notBefore: now,
                                         calendar: calendar)
        )
    }

    /// 계산 직전의 입력. 시뮬레이션은 이걸 받아 손잡이만 바꿔 끼운다.
    ///
    /// `@Model` 은 `Sendable` 이 아니지만 `ProjectionInput` 은 값 타입이라
    /// 어디로든 넘길 수 있다. 시뮬레이션이 Plan 을 들고 다니지 않는 이유다.
    func projectionInput(
        from balance: Money,
        cashEvents: [CashEvent] = [],
        incomes: [IncomeStream] = [],
        members: [Member] = [],
        asOf: Date? = nil,
        calendar: Calendar = .app
    ) -> ProjectionInput {
        // `asOf` 는 **계획선**이 쓴다 (docs/08-feedback.md 37번) — 계획을 세운
        // 날에서 출발해 굴려야 "그때 계획대로면 지금쯤 여기" 가 나온다.
        // 비워 두면 오늘이다.
        let now = calendar.startOfDay(for: asOf ?? .now)
        let retirement = Plan.endDate(retirementYear: retirementYear, notBefore: now, calendar: calendar)
        // 은퇴 후 생활비를 넣지 않았으면 은퇴 시점에서 멈춘다. 인출을 가정하지
        // 않는 궤적에 20년을 더 그려 봐야 그냥 계속 오르는 선일 뿐이다.
        let horizon = monthlyRetirementSpending.minorUnits > 0
            ? Plan.endDate(retirementYear: max(horizonYear, retirementYear),
                           notBefore: retirement, calendar: calendar)
            : retirement
        // **계획선은 `이미 반영됨` 을 보지 않는다** (188번). 그 토글은 "**오늘**
        // 잔고에 이미 들어 있다" 는 뜻인데, 계획선은 과거의 한 주에서 출발한다 —
        // 그 사이에 받은 목돈은 출발 잔고에 없다. 예전에는 켜 두면 계획선에서
        // 빠져서, 달 중간에 받은 퇴직금 5천만(예시)이 "계획보다 5천만 앞서 있습니다" 로
        // 보였다. 앞으로의 궤적(`asOf` 없음)에서는 지난 날짜가 어차피 빠지므로
        // 토글은 **미리 받아 넣어 둔 앞으로의 목돈**에만 뜻이 있다.
        //
        // 날짜 견주기와 첫 달 처리는 `Projection.eventMonth` 가 한다 — 여기서
        // 또 거르면 두 곳의 규칙이 어긋난다.
        let isPlanLine = asOf != nil
        let pending = cashEvents
            .filter { isPlanLine || !$0.isAlreadyReflected }
            .map { CashEventInput(date: $0.date, amount: $0.amount, label: $0.label) }

        var input = ProjectionInput(
            startDate: now,
            endDate: horizon,
            buckets: buckets(of: members, total: balance),
            monthlyContribution: effectiveMonthlyContribution(members: members),
            annualReturn: annualReturn,
            annualContributionGrowth: contributionGrowth,
            inflation: inflation,
            cashEvents: pending,
            targetAmount: targetAmountMinor > 0 ? targetAmount : nil,
            // 진단과 같은 규칙 — 구성원 소득이 있으면 그 합이 먼저다 (194번 3단계).
            // 예전에는 계획의 한 칸만 봐서, 구성원 월급만 적은 집은 `수익 > 연봉` 이 안 떴다.
            annualIncome: Money(minorUnits: SafeMath.share(familyMonthlyIncomeMinor(members), times: 12, over: 1),
                                currency: .krw),
            retirementDate: retirement,
            monthlyRetirementSpending: monthlyRetirementSpending,
            incomes: incomes.sorted { $0.sortIndex < $1.sortIndex }.map(\.input),
            postRetirementReturn: postRetirementReturn
        )
        // **계획선은 적립 금액을 고친 날부터 새 금액을 쓴다** (288번). 예전에는 지금 금액 하나로 출발일부터 다시
        // 그려서, 적립을 올리면 지나온 계획선까지 올라갔다 — 결산의 `…으로 올리기` 를 누를수록 계획보다 뒤처져 보였다.
        // 이력이 비었으면(옛 자료 · 관리자가 아직 이 판을 안 열었음) 예전 그대로다. 지금에서 출발하는 궤적은 안 건드린다.
        if isPlanLine {
            let schedule = ContributionSteps.schedule(contributionSteps, from: now,
                                                      fallback: input.monthlyContribution, calendar: calendar)
            input.monthlyContribution = schedule.initial
            input.contributionSteps = schedule.later
        }
        return input
    }

    /// 순자산을 **자라는 속도별로 나눈다.**
    ///
    /// 예전에는 순자산 전액을 연 8% 로 굴렸다. 그래서 전월세보증금 2억이 23년 뒤
    /// 궤적에서 11.8억이 됐다 — 실제로는 2억 그대로인 돈인데도
    /// (docs/08-feedback.md 11번).
    ///
    /// 수익률이 같은 계좌끼리 한 덩어리로 묶는다. 계좌마다 금리를 따로 적으면
    /// 그만큼 덩어리가 늘어나는데, 예금 몇 개 수준이라 문제되지 않는다.
    func buckets(of members: [Member], total: Money) -> [BalanceBucket] {
        // `custom` — 계좌에 "이 계좌만 따로 정하기" 로 적은 수익률인가. 따로 적은
        // 덩어리는 계획의 수익률을 따르지 않으므로(`followsPlanRate == false`)
        // 시뮬레이션 손잡이가 건드리지 않고 적립도 그리로 안 간다 (63번).
        struct Key: Hashable { let profile: ReturnProfile; let bp: Int; let custom: Bool }
        var sums: [Key: Int] = [:]

        for member in members {
            for account in member.sortedAccounts where !account.isArchived {
                let profile = account.kind.returnProfile
                for holding in account.sortedHoldings where holding.valueMinor != 0 {
                    // 혼합형 펀드는 주식 몫 · 채권 몫을 따로 굴린다 (258번). 나누지 않으면 조각 하나.
                    for part in holding.assetClassParts where part.value != 0 {
                        let value = part.value
                        let key: Key
                        if let custom = account.expectedReturnBP {
                            // 계좌에 따로 적은 수익률이 그 안의 모든 종목에 이긴다.
                            key = Key(profile: profile, bp: custom, custom: true)
                        } else if profile == .investment,
                                  let rate = classReturnBP(for: part.assetClass) {
                            // **투자 계좌 안의 채권·금·예수금** (D6). 계좌는 투자자산인데
                            // 종목은 주식 속도로 안 자라는 것들 — 자산군의 수익률로
                            // 따로 굴리고, 계획 수익률 손잡이는 건드리지 않는다.
                            key = Key(profile: rate.profile, bp: rate.bp, custom: true)
                        } else {
                            key = Key(profile: profile, bp: defaultReturnBP(for: profile), custom: false)
                        }
                        // 부채는 음수로 담는다. 그래야 덩어리의 합이 순자산과 맞는다.
                        sums[key, default: 0] += account.kind.isLiability ? -value : value
                    }
                }
            }
        }

        var buckets = sums
            .map { BalanceBucket(profile: $0.key.profile,
                                 amount: Money(minorUnits: $0.value, currency: .krw),
                                 annualReturn: Ratio(basisPoints: $0.key.bp),
                                 followsPlanRate: !$0.key.custom) }
            .sorted {
                ($0.profile.drawdownOrder, $0.annualReturn.basisPoints)
                    < ($1.profile.drawdownOrder, $1.annualReturn.basisPoints)
            }

        // 적립과 목돈이 들어갈 자리 — **계획 수익률을 따르는 투자자산** — 가
        // 반드시 있어야 한다. 없으면(전월세보증금만 있는 초기 상태, 또는 투자
        // 계좌마다 수익률을 따로 적은 집) 빈 덩어리를 만들어 둔다.
        if !buckets.contains(where: { $0.profile == .investment && $0.followsPlanRate }) {
            buckets.insert(BalanceBucket(profile: .investment, amount: .zero(.krw),
                                         annualReturn: annualReturn), at: 0)
        }

        // 덩어리의 합이 화면의 순자산과 어긋나면 **화면이 거짓말을 한다.**
        // 소유자가 없는 계좌처럼 합계에 안 잡히는 경우가 있으므로 차액을
        // 계획 수익률 투자자산에 맞춰 넣는다.
        let sum = buckets.dropFirst().reduce(buckets[0].amount) { $0 + $1.amount }
        let gap = total - sum
        if !gap.isZero,
           let index = buckets.firstIndex(where: { $0.profile == .investment && $0.followsPlanRate }) {
            buckets[index].amount += gap
        }
        return buckets
    }

    private func defaultReturnBP(for profile: ReturnProfile) -> Int {
        switch profile {
        case .investment: return annualReturnBP
        case .lowYield: return lowYieldReturnBP
        case .realEstate: return realEstateReturnBP
        case .fixed: return 0
        }
    }

    /// 투자 계좌 안에서 **자산군이 정하는** 수익률 (D6). `nil` 이면 계좌의
    /// 프로필(계획 수익률)을 따른다 — 주식·ETF·암호화폐·기타가 그렇다.
    ///
    /// 기본값이 곧 대부분 사용자의 값이다 (사용자 결정 09-11). 채권 3.5% ·
    /// 금 3% · 예수금·예적금·보험 은 "예적금 · 연금보험" 값 · 부동산 은
    /// 부동산 값 · 보증금·받을 돈 은 0.
    func classReturnBP(for assetClass: AssetClass) -> (profile: ReturnProfile, bp: Int)? {
        switch assetClass {
        case .equity, .crypto, .other: return nil
        case .bond: return (.investment, bondReturnBP)
        case .commodity: return (.investment, commodityReturnBP)
        case .cash, .deposit, .insurance: return (.lowYield, lowYieldReturnBP)
        // 투자 계좌 안의 부동산은 리츠다 (257번) — 부동산 값으로 굴리되 꺼내 쓸 수 있는 투자자산으로 둔다.
        case .realEstate: return (.investment, realEstateReturnBP)
        case .leaseDeposit, .receivable: return (.fixed, 0)
        }
    }

    /// 은퇴 연도만 바꾼 종료 시점. 시뮬레이션에서 기간 손잡이가 쓴다.
    static func endDate(retirementYear: Int, notBefore start: Date,
                        calendar: Calendar = .app) -> Date {
        let end = calendar.date(from: DateComponents(year: retirementYear, month: 12, day: 31)) ?? start
        return max(end, start)
    }

    /// 진단에 넘길 입력을 만든다.
    ///
    /// `@Model` 은 여기서 끝난다 — 나가는 것은 값 타입뿐이라 계산이 영속 계층을
    /// 모르고, 시뮬레이터 없이 테스트된다 (ADR-0002).
    func diagnosticsInput(
        rollup: Rollup,
        accounts: [Account],
        projection: ProjectionResult?,
        members: [Member] = [],
        calendar: Calendar = .app
    ) -> DiagnosticsInput {
        // 진단의 "은퇴 시점 예상"은 궤적의 끝이 아니라 **은퇴 시점**이어야 한다.
        // 인출 구간까지 그리기 시작하면서 끝값이 은퇴 후 30년 뒤 잔고가 됐다.
        //
        // 그리고 **오늘 돈으로** 견준다 (docs/08-feedback.md 52번). 4% 규칙의
        // 필요액은 오늘 돈 기준 생활비 × 25 인데 예상액은 은퇴 해의 액면가였다.
        // 23년 · 물가 2% 면 액면가가 실질의 1.58배라, 진단이 실제보다 58%
        // 넉넉하다고 말했다. 같은 돈끼리 견줘야 한다.
        let atRetirement = projection?.point(inYear: retirementYear, calendar: calendar)?.real
            ?? projection?.last?.real
        // 부동산 · 전월세보증금 계좌만 (257번). 예전에는 `자산 − 투자자산` 이라 받을 돈까지 섞였는데
        // 머리줄은 "부동산 · 전월세보증금" 이라고 말했다. 리츠(투자 계좌의 부동산 자산군)도 안 든다.
        let illiquid = rollup.illiquid
        let year = calendar.component(.year, from: .now)
        // 올해가 시작되기 전 마지막 점검의 종목별 값 (260번) — 세제혜택 계좌의 "올해 증감".
        let lastYearValues: [UUID: Int]? = {
            guard let context = managedObjectContext,
                  let boundary = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) else { return nil }
            return HoldingRecord.lastValues(before: boundary, in: context)
        }()

        // **소득은 구성원 합이 먼저다** (docs/05-roadmap.md 마지막 묶음 3).
        // 사람마다 월급·기타 수입을 적었으면 그 합이 가족 월 소득이고, 아무도 안
        // 적었으면 예전처럼 계획의 한 칸을 쓴다.
        let familyIncome = Money(minorUnits: familyMonthlyIncomeMinor(members), currency: .krw)

        // **세 든 집** — 전월세보증금 계좌의 매매가·월세. 둘 이상이면 합으로 본다.
        let homes = accounts.filter { $0.kind == .leaseDeposit && !$0.isArchived }
        let homePrice = Money(minorUnits: homes.reduce(0) { $0 + $1.purchasePriceMinor }, currency: .krw)
        let monthlyRent = homes.reduce(0) { $0 + $1.monthlyRentMinor }
        let annualRent = Money(minorUnits: SafeMath.share(monthlyRent, times: 12, over: 1),
                               currency: .krw)

        var input = DiagnosticsInput(
            netWorth: rollup.netWorth,
            investable: rollup.investable,
            illiquid: illiquid,
            byCountry: rollup.byCountry,
            monthlySpending: monthlySpending,
            extraAnnualSpending: extraAnnualSpending,
            withdrawalRate: withdrawalRate,
            monthlyIncome: familyIncome,
            driftingHoldings: members.reduce(0) { $0 + $1.driftingHoldingCount(tolerance: driftTolerance) },
            untargetedHoldings: members.reduce(0) { $0 + $1.untargetedHoldingCount },
            totalHoldings: members.reduce(0) { $0 + $1.investableHoldingCount },
            // 저축률은 본인 부담만 (194번 E4).
            monthlyContribution: ownMonthlyContribution(members: members),
            savingsFloor: savingsFloor,
            annualReturn: annualReturn,
            illiquidCap: illiquidCap,
            usTarget: usTarget,
            mixTolerance: mixTolerance,
            yearsToRetirement: yearsToRetirement,
            projectedAtRetirement: atRetirement,
            currentYear: year,
            limitAccounts: accounts
                .filter { $0.kind.hasContributionLimit }
                .map { account -> LimitAccountInput in
                    // 작년 마지막 점검에서 지금 이 계좌 종목들의 값 (260번). 올해 생긴 종목은 0, 작년 점검이 없으면 nil.
                    // 보관한 계좌는 지금도 작년도 0 — 그 종류의 증감을 흔들지 않게.
                    let start = lastYearValues.map { values in
                        account.isArchived ? 0 : account.sortedHoldings.reduce(0) { $0 + (values[$1.id] ?? 0) }
                    }
                    return LimitAccountInput(
                        kind: account.kind,
                        name: account.name,
                        contributedThisYear: Money(minorUnits: account.contributedMinor(in: year), currency: .krw),
                        annualLimit: Money(minorUnits: account.annualLimitMinor, currency: .krw),
                        // 지금 평가액 (259번) — 계좌 줄에 보이는 그 합계. 보관한 계좌는 0(합계에 안 잡히는 돈이다)
                        balance: Money(minorUnits: account.isArchived ? 0 : account.totalMinor, currency: .krw),
                        yearStartBalance: start.map { Money(minorUnits: $0, currency: .krw) }
                    )
                },
            // 켜 둔 규칙과 채우는 순서는 계획에 저장된 사용자의 것이다 (47번).
            // **선언 순서와 같아야 한다** — 스위프트는 인자 순서를 지킨다.
            enabledKinds: enabledDiagnoses,
            contributionOrder: contributionOrder,
            homePrice: homePrice,
            annualRent: annualRent,
            // 주식 비중 (257번) — 투자자산의 자산군 분해와 가족 대표의 나이.
            byAssetClass: rollup.byAssetClass,
            headAge: members.familyHead?.age
        )
        // 분류 점검 (272번) — 이름과 어긋난 자산군 · 상품 종류 · 상장 국가 · 계좌 종류.
        let check = ClassificationCheck.issues(members)
        input.classificationIssues = check.lines
        input.checkedHoldings = check.checked
        input.keptClassifications = check.kept
        return input
    }

    /// **가족 대표의 은퇴 목표를 계획의 은퇴 연도로 삼는다** (168번). 바뀌었으면 `true`.
    ///
    /// 계획의 은퇴 연도와 대표의 은퇴 목표(구성원 폼의 `생년 + 나이`)는 **같은
    /// 값이어야 한다** — 사용자 결정. 대표가 바뀌거나(구성원 순서), 대표의 나이가
    /// 바뀌면(구성원 폼) 여기로 따라온다. 이미 지난 해는 올해로 끌어올린다
    /// (`Member.retirementYear`). 보는 기간이 은퇴보다 앞서면 35년 뒤로 민다 —
    /// 새 계획의 기본과 같다.
    @discardableResult
    func adoptRetirementYear(fromHeadOf members: [Member]) -> Bool {
        guard let head = members.familyHead else { return false }
        let year = head.retirementYear
        guard year != retirementYear else { return false }
        retirementYear = year
        if horizonYear <= year { horizonYear = year + 35 }
        touch()
        return true
    }

    /// 계획 탭에서 은퇴 목표를 바꾸면 **대표의 은퇴 나이도 같이** 바뀐다 (168번).
    /// 반대 방향은 `adoptRetirementYear`. 대표가 없으면 계획만 바뀐다.
    func setRetirementYear(_ year: Int, headOf members: [Member]) {
        if let head = members.familyHead {
            head.targetRetirementAge = max(0, year - head.birthYear)
        }
        retirementYear = year
        if horizonYear <= year { horizonYear = year + 35 }
    }

    /// **화면이 쓸 순서로 정렬한다** — 어느 기기에서 돌려도 같은 순서다 (167번).
    ///
    /// 만든 시각이 이른 것이 앞이다. **만든 시각이 같으면 가장 최근에 고친
    /// 것이 앞이다.** 백업 되돌리기는 `id` 와 만든 시각을 그대로 베끼므로
    /// 같은 계획이 두 객체가 될 수 있는데, 그때 `createdAt` 만으로 정렬하면
    /// 동점이고 동점은 기기마다 다르게 풀린다 — 아이폰은 하나, 아이패드는
    /// 다른 하나를 "첫 번째" 로 골라 서로 다른 계획을 고치고 있었다. 고친
    /// 시각은 두 기기가 같은 값을 받으므로 동점을 같은 쪽으로 푼다.
    static func ordered(_ plans: [Plan]) -> [Plan] {
        plans.sorted { a, b in
            if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
            let ua = a.updatedAt ?? .distantPast
            let ub = b.updatedAt ?? .distantPast
            if ua != ub { return ua > ub }
            if a.id != b.id { return a.id.uuidString < b.id.uuidString }
            // 여기까지 같으면 사실상 같은 계획이다. 그래도 순서는 고정한다.
            return a.objectID.uriRepresentation().absoluteString
                < b.objectID.uriRepresentation().absoluteString
        }
    }

    /// 화면이 쓰는 계획 하나. **모든 화면이 이것을 읽는다** — `plans.first` 가
    /// 아니라. 정렬 규칙은 `ordered(_:)` 하나다.
    static func primary(_ plans: [Plan]) -> Plan? {
        ordered(plans).first
    }

    /// 사람이 고친 적이 있나. `touch()` 가 찍는 `updatedAt` 이 기준이다 —
    /// 앱이 스스로 만든 계획은 값이 전부 기본값이고 이것이 비어 있다.
    var isUntouched: Bool { updatedAt == nil }

    /// **손 안 댄 계획을 치운다.** 치운 수를 돌려준다 (167번).
    ///
    /// 계획이 둘 이상인데 그중 하나는 사람이 한 번도 고치지 않았다면, 그것은
    /// 첫 실행이 가져오기보다 먼저 만든 빈 껍데기다 — 아이패드가 9/11 에
    /// 그렇게 하나 만들었다. 값이 전부 기본값이므로 지워도 잃는 것이 없다.
    /// 고친 적 있는 것끼리는 여기서 안 건드린다 — 어느 것이 맞는지는 사람이
    /// 고른다 (`PlanCleanupView`).
    static func pruneUntouchedDuplicates(in context: NSManagedObjectContext) -> Int {
        let plans = ordered(context.all(Plan.self))
        guard plans.count > 1, plans.contains(where: { !$0.isUntouched }) else { return 0 }
        var pruned = 0
        for plan in plans where plan.isUntouched {
            context.delete(plan)
            pruned += 1
        }
        return pruned
    }

    /// 저장소에 하나뿐인 계획을 꺼내고, 없으면 만든다.
    ///
    /// 둘 이상이면 **가장 오래된 가구의 계획 중 `ordered` 의 첫 번째**다.
    /// 화면의 `primary` 와 같은 규칙이어야 저장이 매다는 계획과 화면이 보는
    /// 계획이 같다. 정렬 없는 `.first` 는 순서를 보장하지 않아서, 참가자
    /// 기기에 잠깐 가구가 둘일 때 부를 때마다 다른 계획을 줄 수 있다.
    ///
    /// **만드는 것은 마지막 수단이다.** iCloud 에서 아직 안 왔을 뿐인데
    /// 여기서 만들면 계획이 둘이 된다 — 화면은 `MissingPlanView` 로 가져오기가
    /// 끝나기를 기다린 뒤에 부른다.
    static func current(in context: NSManagedObjectContext) -> Plan {
        let byAge = [NSSortDescriptor(key: "createdAt", ascending: true)]
        if let household = context.all(Household.self, sortedBy: byAge).first,
           let plans = household.plans as? Set<Plan>,
           let existing = primary(Array(plans)) {
            return existing
        }
        if let existing = primary(context.all(Plan.self)) {
            return existing
        }
        // Core Data 는 만드는 순간 컨텍스트에 들어간다 — `insert` 를 따로 안 부른다.
        let plan = Plan(context: context)
        // 새 계획의 제목은 "가족" 을 전제하지 않는다 (194번 U5). 모델 기본값
        // (`우리 가족 노후자금 준비`)은 스키마라 그대로 두고 여기서 덮는다 — 1~4단계는
        // 스키마를 건드리지 않는다. 이미 있는 계획의 제목은 안 바뀐다.
        plan.title = "노후자금 준비"
        // 구성원이 먼저 있었으면 은퇴 연도는 대표의 것이다 (168번).
        plan.adoptRetirementYear(fromHeadOf: context.all(Member.self))
        // **사람이 고친 것이 아니다** (194번 2단계). 따라 넣기가 `touch()` 를 불러
        // 새 계획이 태어나자마자 `손댄 계획` 이 되면, iCloud 의 진짜 계획이 늦게
        // 내려왔을 때 빈 계획 정리(`pruneUntouchedDuplicates`)가 이것을 못 치우고
        // 계획이 둘로 남는다.
        plan.updatedAt = nil
        return plan
    }
}
