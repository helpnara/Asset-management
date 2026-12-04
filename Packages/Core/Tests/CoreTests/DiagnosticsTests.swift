import Foundation
import Testing
@testable import Core

/// 진단은 "숫자를 만드는" 규칙과 "상태를 가르는" 규칙이 섞여 있다.
/// 숫자는 파이썬으로 대조한 값을 못 박고, 상태는 경계 양쪽을 눌러 확인한다.
@Suite("Diagnostics — 자산 진단")
struct DiagnosticsTests {

    private func won(_ value: Int) -> Money { Money(value, currency: .krw) }

    private func input(
        netWorth: Int = 1_000_000_000,
        investable: Int = 700_000_000,
        illiquid: Int = 300_000_000,
        us: Int = 420_000_000,
        kr: Int = 280_000_000,
        monthlySpending: Int = 4_000_000,
        withdrawalBP: Int = 400,
        monthlyIncome: Int = 8_000_000,
        monthlyContribution: Int = 2_000_000,
        savingsFloorBP: Int = 1_000,
        returnBP: Int = 800,
        illiquidCapBP: Int = 3_500,
        usTargetBP: Int = 6_000,
        toleranceBP: Int = 500,
        yearsToRetirement: Int = 23,
        projected: Int? = nil,
        accounts: [LimitAccountInput] = [],
        drifting: Int = 0,
        untargeted: Int = 0,
        totalHoldings: Int = 0,
        homePrice: Int = 0,
        annualRent: Int = 0
    ) -> DiagnosticsInput {
        DiagnosticsInput(
            netWorth: won(netWorth),
            investable: won(investable),
            illiquid: won(illiquid),
            byCountry: ["US": won(us), "KR": won(kr)],
            monthlySpending: won(monthlySpending),
            withdrawalRate: Ratio(basisPoints: withdrawalBP),
            monthlyIncome: won(monthlyIncome),
            driftingHoldings: drifting,
            untargetedHoldings: untargeted,
            totalHoldings: totalHoldings,
            monthlyContribution: won(monthlyContribution),
            savingsFloor: Ratio(basisPoints: savingsFloorBP),
            annualReturn: Ratio(basisPoints: returnBP),
            illiquidCap: Ratio(basisPoints: illiquidCapBP),
            usTarget: Ratio(basisPoints: usTargetBP),
            mixTolerance: Ratio(basisPoints: toleranceBP),
            yearsToRetirement: yearsToRetirement,
            projectedAtRetirement: projected.map(won),
            currentYear: 2026,
            limitAccounts: accounts,
            homePrice: won(homePrice),
            annualRent: won(annualRent)
        )
    }

    // MARK: - 8) 월세 적정성

    @Test("연 월세 ÷ 매매가 — 5% 안이면 통과, 6% 까지 주의, 그 위는 조치")
    func rentRatioBoundaries() {
        // 매매가 10억. 월 400만 = 연 4,800만 = 4.8% → 통과.
        // 월 500만 = 연 6,000만 = 6.0% → 상한의 1.2배 경계, 주의.
        // 월 600만 = 연 7,200만 = 7.2% → 조치. (파이썬으로 나눗셈 대조)
        #expect(Diagnostics.run(input(homePrice: 1_000_000_000, annualRent: 48_000_000))
            .diagnosis(.rentRatio)?.status == .pass)
        #expect(Diagnostics.run(input(homePrice: 1_000_000_000, annualRent: 60_000_000))
            .diagnosis(.rentRatio)?.status == .watch)
        #expect(Diagnostics.run(input(homePrice: 1_000_000_000, annualRent: 72_000_000))
            .diagnosis(.rentRatio)?.status == .act)
    }

    @Test("매매가가 없으면 모름, 전세(월세 0)면 통과")
    func rentRatioEdges() {
        #expect(Diagnostics.run(input()).diagnosis(.rentRatio)?.status == .unknown)
        #expect(Diagnostics.run(input(homePrice: 1_000_000_000)).diagnosis(.rentRatio)?.status == .pass)
    }

    @Test("월세 적정성 한 줄에 비율이 소수 첫째 자리까지 적힌다")
    func rentRatioHeadline() {
        let headline = Diagnostics.run(input(homePrice: 1_000_000_000, annualRent: 48_000_000))
            .diagnosis(.rentRatio)?.headline ?? ""
        #expect(headline.contains("4.8%"))
    }

    // MARK: - 1) 4% 규칙

    @Test("필요 자금은 연 생활비를 인출률로 나눈 값이다")
    func requiredNestEgg() {
        // 월 400만 → 연 4,800만. 4%면 12억, 3.5%면 13.7억, 3%면 16억.
        // 25배를 상수로 박으면 인출률을 바꿀 수 없다.
        #expect(Diagnostics.requiredNestEgg(monthlySpending: won(4_000_000),
                                            withdrawalRate: Ratio(basisPoints: 400))
                == won(1_200_000_000))
        #expect(Diagnostics.requiredNestEgg(monthlySpending: won(4_000_000),
                                            withdrawalRate: Ratio(basisPoints: 350))
                == won(1_371_428_571))
        #expect(Diagnostics.requiredNestEgg(monthlySpending: won(4_000_000),
                                            withdrawalRate: Ratio(basisPoints: 300))
                == won(1_600_000_000))
    }

    @Test("생활비나 인출률이 없으면 계산하지 않는다")
    func requiredNestEggMissing() {
        #expect(Diagnostics.requiredNestEgg(monthlySpending: won(0),
                                            withdrawalRate: Ratio(basisPoints: 400)) == nil)
        #expect(Diagnostics.requiredNestEgg(monthlySpending: won(4_000_000),
                                            withdrawalRate: .zero) == nil)
    }

    @Test("판단은 지금 잔고가 아니라 은퇴 시점 예상으로 한다")
    func retirementJudgedOnProjection() {
        // 지금 10억은 12억에 못 미치지만 아직 은퇴하지 않았다.
        // 여기서 겁을 주면 규칙이 무의미해진다.
        let enough = Diagnostics.run(input(projected: 1_500_000_000))
        #expect(enough.diagnosis(.retirementTarget)?.status == .pass)

        let short = Diagnostics.run(input(projected: 600_000_000))
        #expect(short.diagnosis(.retirementTarget)?.status == .act)

        // 90% 를 넘기면 조치가 아니라 주의다. 12억의 90%는 10.8억.
        let close = Diagnostics.run(input(projected: 1_100_000_000))
        #expect(close.diagnosis(.retirementTarget)?.status == .watch)
    }

    @Test("예측이 없으면 모른다고 한다")
    func retirementWithoutProjection() {
        #expect(Diagnostics.run(input()).diagnosis(.retirementTarget)?.status == .unknown)
    }

    @Test("생활비를 안 넣으면 은퇴 필요 자금을 판단하지 않는다")
    func retirementWithoutSpending() {
        let result = Diagnostics.run(input(monthlySpending: 0, projected: 5_000_000_000))
        #expect(result.diagnosis(.retirementTarget)?.status == .unknown)
    }

    // MARK: - 2) 부동산 비중

    @Test("부동산 비중은 상한의 90%부터 미리 알린다")
    func realEstateThresholds() {
        // 상한 35%. 부동산은 하루아침에 못 줄이므로 닿기 전에 알린다.
        #expect(Diagnostics.run(input(illiquid: 300_000_000))       // 30.0%
                .diagnosis(.realEstateShare)?.status == .pass)
        #expect(Diagnostics.run(input(illiquid: 320_000_000))       // 32.0% → 상한의 91%
                .diagnosis(.realEstateShare)?.status == .watch)
        #expect(Diagnostics.run(input(illiquid: 400_000_000))       // 40.0%
                .diagnosis(.realEstateShare)?.status == .act)
    }

    @Test("자산이 없으면 비중을 판단하지 않는다")
    func realEstateWithoutAssets() {
        #expect(Diagnostics.run(input(netWorth: 0, investable: 0, illiquid: 0))
                .diagnosis(.realEstateShare)?.status == .unknown)
    }

    // MARK: - 3) 국가 배분

    @Test("목표 ±허용오차 안이면 지킴, 두 배까지는 주의")
    func countryMixThresholds() {
        // 목표 미국 60%, 허용 ±5%p. 투자자산 7억 기준.
        #expect(Diagnostics.run(input(us: 420_000_000, kr: 280_000_000))   // 60.0%
                .diagnosis(.countryMix)?.status == .pass)
        #expect(Diagnostics.run(input(us: 469_000_000, kr: 231_000_000))   // 67.0% → +7%p
                .diagnosis(.countryMix)?.status == .watch)
        #expect(Diagnostics.run(input(us: 560_000_000, kr: 140_000_000))   // 80.0% → +20%p
                .diagnosis(.countryMix)?.status == .act)
        #expect(Diagnostics.run(input(us: 140_000_000, kr: 560_000_000))   // 20.0% → −40%p
                .diagnosis(.countryMix)?.status == .act)
    }

    @Test("비중끼리의 차이는 퍼센트포인트로 쓴다")
    func countryMixUsesPercentagePoints() throws {
        // 목표 60%, 실제 38.6% 의 간격은 21%p 이지 21% 가 아니다.
        // "21% 적다" 로 쓰면 "60%의 21%" = 12.6%p 로 읽힌다.
        // 스크린샷을 보고 잡은 자리다.
        //
        // 18번에서 비중을 정수로 바꾸면서 `21.4%p` 가 `21%p` 가 됐다.
        // **이 테스트가 지키는 것은 숫자가 아니라 단위다** — %p 여야 한다.
        let result = Diagnostics.run(input(us: 270_200_000, kr: 429_800_000))   // 미국 38.6%
        let diagnosis = try #require(result.diagnosis(.countryMix))
        #expect(diagnosis.action.contains("21%p"))
        #expect(!diagnosis.action.contains("21% "))
    }

    @Test("게이지의 1.0 은 목표다 — 절대 비중이 아니다")
    func countryMixGaugeIsRelativeToTarget() throws {
        // 다른 규칙은 progress 1.0 이 곧 기준선이다. 국가 배분만 절대 비중을
        // 넣으면 기준선이 "미국 100%" 라는 아무 의미 없는 곳을 가리킨다.
        let result = Diagnostics.run(input(us: 420_000_000, kr: 280_000_000))   // 60.0% = 목표
        let diagnosis = try #require(result.diagnosis(.countryMix))
        let progress = try #require(diagnosis.progress)
        #expect(abs(progress - 1.0) < 0.001)
    }

    @Test("목표를 바꾸면 판정도 따라 바뀐다 — 사용자가 정하는 값이다")
    func countryMixIsConfigurable() {
        let holdings = (us: 560_000_000, kr: 140_000_000)   // 미국 80%
        #expect(Diagnostics.run(input(us: holdings.us, kr: holdings.kr, usTargetBP: 6_000))
                .diagnosis(.countryMix)?.status == .act)
        #expect(Diagnostics.run(input(us: holdings.us, kr: holdings.kr, usTargetBP: 8_000))
                .diagnosis(.countryMix)?.status == .pass)
    }

    @Test("국가 배분 — 옮길 금액 · 적립으로 채울 금액 · 개월 수 (238번)")
    func countryMixRebalanceAmounts() throws {
        // 기댓값은 파이썬 Decimal(은행가 반올림)로 따로 셈했다.
        // 미국 2억 7,020만 / 투자자산 7억, 목표 60%: 옮기면 4.2억 − 2.702억 = 1억 4,980만,
        // 적립만으로는 1.498억 ÷ 0.4 = 3억 7,450만 → 월 200만이면 188개월(10년 넘음).
        let under = try #require(Diagnostics.run(input(us: 270_200_000, kr: 429_800_000)).diagnosis(.countryMix))
        #expect(under.action.contains("미국 쪽으로 약 1억 4,980만원을 옮기면 맞습니다."))
        #expect(under.action.contains("적립을 미국 쪽에만 넣어 맞추려면 약 3억 7,450만원"))
        #expect(under.action.contains("10년이 넘게"))
        // 미국 4억 6,900만(67%): 줄일 것 4,900만, 적립만으로는 4.69억 ÷ 0.6 − 7억 = 8,166만 6,667원 → 41개월.
        let over = try #require(Diagnostics.run(input(us: 469_000_000, kr: 231_000_000)).diagnosis(.countryMix))
        #expect(over.status == .watch)
        #expect(over.action.contains("미국 쪽에서 약 4,900만원을 줄이면 맞습니다."))
        #expect(over.action.contains("미국 밖(한국 등)에만 넣어 맞추려면 약 8,166만원"))
        #expect(over.action.contains("월 적립 200만원이면 약 41개월입니다."))
        // 목표 안(지킴)이면 금액을 말하지 않는다.
        let pass = try #require(Diagnostics.run(input(us: 420_000_000, kr: 280_000_000)).diagnosis(.countryMix))
        #expect(!pass.action.contains("옮기면"))
        // 월 적립이 0 이면 개월 수 없이.
        let noMonthly = try #require(Diagnostics.run(input(us: 270_200_000, kr: 429_800_000, monthlyContribution: 0))
            .diagnosis(.countryMix))
        #expect(noMonthly.action.hasSuffix("약 3억 7,450만원입니다."))
    }

    // MARK: - 4) 세제혜택 계좌

    private func account(_ kind: AccountKind, paid: Int, limit: Int) -> LimitAccountInput {
        LimitAccountInput(kind: kind, name: kind.label,
                          contributedThisYear: won(paid), annualLimit: won(limit))
    }

    @Test("한도를 다 채우면 지킴")
    func limitsFilled() {
        let result = Diagnostics.run(input(accounts: [
            account(.irp, paid: 3_000_000, limit: 3_000_000),
            account(.pensionSavings, paid: 6_000_000, limit: 6_000_000)
        ]))
        #expect(result.diagnosis(.taxAdvantagedOrder)?.status == .pass)
        #expect(result.diagnosis(.taxAdvantagedOrder)?.progress == 1)
    }

    @Test("한도를 안 넣으면 판단하지 않는다 — 앱이 세법을 따라가지 않는다")
    func limitsUnknown() {
        #expect(Diagnostics.run(input()).diagnosis(.taxAdvantagedOrder)?.status == .unknown)
        // 한도가 0인 계좌만 있어도 마찬가지다.
        #expect(Diagnostics.run(input(accounts: [account(.isa, paid: 0, limit: 0)]))
                .diagnosis(.taxAdvantagedOrder)?.status == .unknown)
    }

    @Test("남은 한도가 있으면 우선순위가 앞선 계좌부터 지목한다")
    func limitsPointToFirstUnfilled() throws {
        // 사용자가 정한 순서는 IRP → 연금저축 → ISA.
        // 입력 순서를 뒤집어 넣어도 IRP 를 먼저 지목해야 한다.
        let result = Diagnostics.run(input(accounts: [
            account(.isa, paid: 0, limit: 20_000_000),
            account(.pensionSavings, paid: 0, limit: 6_000_000),
            account(.irp, paid: 1_000_000, limit: 3_000_000)
        ]))
        let diagnosis = try #require(result.diagnosis(.taxAdvantagedOrder))
        #expect(diagnosis.action.contains("IRP"))
        #expect(diagnosis.status != .pass)
    }

    @Test("채운 비율은 한도를 넘겨 넣어도 100%를 넘지 않는다")
    func limitsOverpaidIsCapped() {
        // 한도 초과분까지 세면 "120% 채움" 같은 문장이 나온다.
        let result = Diagnostics.run(input(accounts: [
            account(.irp, paid: 5_000_000, limit: 3_000_000)
        ]))
        #expect(result.diagnosis(.taxAdvantagedOrder)?.progress == 1)
        #expect(result.diagnosis(.taxAdvantagedOrder)?.status == .pass)
    }

    @Test("ISA 만 남았으면 연말이어도 조치가 아니다 · 문구가 계좌 종류에 맞다 (239번)")
    func limitsISAIsNotUrgent() {
        let pensionLeft = [account(.irp, paid: 1_000_000, limit: 3_000_000),
                           account(.isa, paid: 0, limit: 20_000_000)]
        let onlyISA = [account(.irp, paid: 3_000_000, limit: 3_000_000),
                       account(.isa, paid: 0, limit: 20_000_000)]
        // 남은 달 3 이하(10 ~ 12월)
        #expect(Diagnostics.taxStatus(pensionLeft, monthsLeft: 1) == .act)
        #expect(Diagnostics.taxStatus(onlyISA, monthsLeft: 1) == .watch)
        // 남은 달이 넉넉하면 둘 다 주의
        #expect(Diagnostics.taxStatus(pensionLeft, monthsLeft: 6) == .watch)
        // 문구
        let irp = Diagnostics.taxAction(next: pensionLeft[0], monthsLeft: 1)
        #expect(irp.contains("IRP부터 채우세요 (200만원 남음)"))
        #expect(irp.contains("해가 바뀌면 사라집니다"))
        let isa = Diagnostics.taxAction(next: onlyISA[1], monthsLeft: 1)
        #expect(isa.contains("ISA부터 채우세요 (2,000만원 남음)"))
        #expect(isa.contains("다음 해로 넘어갈 수 있어"))
        #expect(!isa.contains("사라집니다"))
    }

    // MARK: - 6) 선저축

    @Test("저축률은 기준의 80%를 경계로 주의와 조치를 가른다")
    func savings() {
        // 기준 10%. 월 소득 800만이면 80만이 기준선, 64만이 80% 선.
        #expect(Diagnostics.run(input(monthlyContribution: 800_000))
                .diagnosis(.savingsRate)?.status == .pass)
        #expect(Diagnostics.run(input(monthlyContribution: 700_000))
                .diagnosis(.savingsRate)?.status == .watch)
        #expect(Diagnostics.run(input(monthlyContribution: 400_000))
                .diagnosis(.savingsRate)?.status == .act)
    }

    @Test("소득을 안 넣으면 저축률을 판단하지 않는다")
    func savingsWithoutIncome() {
        #expect(Diagnostics.run(input(monthlyIncome: 0)).diagnosis(.savingsRate)?.status == .unknown)
    }

    @Test("생활비는 소득에서 투자를 뺀 것 — 800만 소득에 200만 투자면 600만 (75%)")
    func livingCost() {
        // 파이썬 대조: 8_000_000 - 2_000_000 = 6_000_000, 6/8 = 75%
        let detail = Diagnostics.run(input()).diagnosis(.savingsRate)?.detail
        #expect(detail == "투자를 뺀 생활비: 월 600만원 (소득의 75%)")
        // 투자가 소득보다 크면 숫자를 지어내지 않고 입력을 의심한다
        let over = Diagnostics.run(input(monthlyContribution: 9_000_000)).diagnosis(.savingsRate)?.detail
        #expect(over?.contains("확인하세요") == true)
        // 다른 규칙에는 없다
        #expect(Diagnostics.run(input()).diagnosis(.rentRatio)?.detail == nil)
    }

    // MARK: - 목록

    @Test("규칙 전부를 돌려주고, 할 일이 위로 온다")
    func ordering() {
        let result = Diagnostics.run(input(
            illiquid: 400_000_000,              // act
            monthlyContribution: 400_000,       // act
            projected: 1_500_000_000            // pass
        ))
        #expect(result.diagnoses.count == DiagnosisKind.allCases.count)

        let statuses = result.sorted.map(\.status)
        #expect(statuses.first == .act)
        // 정렬은 안정적이어야 한다 — 같은 상태끼리는 규칙 순서를 지킨다.
        #expect(statuses == statuses.sorted { $0.priority < $1.priority })
    }

    @Test("모든 진단은 제목 · 결론 · 할 일 · 이유를 갖는다")
    func everyDiagnosisIsComplete() {
        for diagnosis in Diagnostics.run(input(projected: 1_500_000_000)).diagnoses {
            #expect(!diagnosis.title.isEmpty)
            #expect(!diagnosis.headline.isEmpty)
            #expect(!diagnosis.action.isEmpty)
            #expect(!diagnosis.rationale.isEmpty)
        }
    }

    // MARK: - 7) 목표 비중

    @Test("종목이 없으면 판단하지 않는다")
    func targetWeightsUnknown() {
        let result = Diagnostics.run(input(totalHoldings: 0))
        #expect(result.diagnoses.first { $0.kind == .targetWeights }?.status == .unknown)
    }

    @Test("목표를 안 정한 종목이 있으면 그것부터 말한다")
    func untargetedComesFirst() {
        // 어긋난 것이 없어도 목표가 없으면 조치다. 목표가 없으면 어긋났는지도
        // 알 수 없기 때문이다 — 모든 종목에 목표가 있어야 한다는 입장이다.
        let result = Diagnostics.run(input(drifting: 0, untargeted: 3, totalHoldings: 10))
        let diagnosis = result.diagnoses.first { $0.kind == .targetWeights }
        #expect(diagnosis?.status == .act)
        #expect(diagnosis?.progress == 0.7)
    }

    @Test("전부 목표 안이면 지킴")
    func allOnTrack() {
        let result = Diagnostics.run(input(drifting: 0, untargeted: 0, totalHoldings: 8))
        let diagnosis = result.diagnoses.first { $0.kind == .targetWeights }
        #expect(diagnosis?.status == .pass)
        #expect(diagnosis?.progress == 1)
    }

    @Test("절반 넘게 어긋나면 주의가 아니라 조치다")
    func manyDriftsEscalate() {
        let few = Diagnostics.run(input(drifting: 2, untargeted: 0, totalHoldings: 10))
        let many = Diagnostics.run(input(drifting: 5, untargeted: 0, totalHoldings: 10))
        #expect(few.diagnoses.first { $0.kind == .targetWeights }?.status == .watch)
        #expect(many.diagnoses.first { $0.kind == .targetWeights }?.status == .act)
    }
}

/// 은퇴 목표 금액 자동 계산 (docs/08-feedback.md 154번).
///
/// **기댓값은 파이썬으로 따로 계산해 대조했다** (CLAUDE.md 규칙).
/// (300만 × 12 + 600만 + 300만) = 4,500만, ÷ 4% = 11억 2,500만.
@Suite("requiredNestEgg — 해마다 나가는 돈까지")
struct RequiredNestEggTests {

    /// 이 저장소의 테스트가 쓰는 꼴 — `Money(원, currency: .krw)`.
    private func won(_ value: Int) -> Money { Money(value, currency: .krw) }

    @Test("월 생활비만 넣으면 연 생활비의 25배 (4%)")
    func monthlyOnly() {
        let need = Diagnostics.requiredNestEgg(
            monthlySpending: won(3_000_000),
            withdrawalRate: Ratio(basisPoints: 400)
        )
        #expect(need?.minorUnits == 900_000_000)
    }

    @Test("해마다 나가는 돈은 12로 나누지 않고 그대로 더한다")
    func withExtraAnnual() {
        let need = Diagnostics.requiredNestEgg(
            monthlySpending: won(3_000_000),
            extraAnnual: won(9_000_000),
            withdrawalRate: Ratio(basisPoints: 400)
        )
        // 파이썬 대조: (3_000_000 * 12 + 9_000_000) / 0.04 = 1_125_000_000
        #expect(need?.minorUnits == 1_125_000_000)
    }

    @Test("인출률을 바꾸면 배수가 따라간다 — 25를 박지 않는 이유")
    func followsWithdrawalRate() {
        let need = Diagnostics.requiredNestEgg(
            monthlySpending: won(3_000_000),
            extraAnnual: won(9_000_000),
            withdrawalRate: Ratio(basisPoints: 350)
        )
        // 파이썬 대조: 45_000_000 / 0.035 = 1_285_714_285.71… → 은행가 반올림 1_285_714_286
        #expect(need?.minorUnits == 1_285_714_286)
    }

    @Test("셋 다 0이면 계산하지 않는다")
    func nothingToCount() {
        let need = Diagnostics.requiredNestEgg(
            monthlySpending: won(0),
            extraAnnual: won(0),
            withdrawalRate: Ratio(basisPoints: 400)
        )
        #expect(need == nil)
    }
}
