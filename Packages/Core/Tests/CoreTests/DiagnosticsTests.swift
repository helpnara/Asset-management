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

    @Test("경계값은 정확히 — 딱 허용 오차 · 딱 80% 선 · 딱 90% 는 한 단계 나쁘게 읽지 않는다 (245번)")
    func exactBoundaries() {
        // 투자자산 7억, 목표 60%, 허용 ±3%p. 미국 4억 4,100만 = 정확히 63% → 지킴(Double 로는 0.030000000000000027 이라 주의였다)
        #expect(Diagnostics.run(input(us: 441_000_000, kr: 259_000_000, toleranceBP: 300))
                .diagnosis(.countryMix)?.status == .pass)
        // 정확히 −3%p(57%)도 지킴 — 양쪽이 같아야 한다
        #expect(Diagnostics.run(input(us: 399_000_000, kr: 301_000_000, toleranceBP: 300))
                .diagnosis(.countryMix)?.status == .pass)
        // 정확히 +6%p(66%) · −6%p(54%) 는 둘 다 주의
        #expect(Diagnostics.run(input(us: 462_000_000, kr: 238_000_000, toleranceBP: 300))
                .diagnosis(.countryMix)?.status == .watch)
        #expect(Diagnostics.run(input(us: 378_000_000, kr: 322_000_000, toleranceBP: 300))
                .diagnosis(.countryMix)?.status == .watch)
        // 저축률: 소득 800만, 기준 10% → 80% 선 64만 정확히 → 주의(Double 로는 조치였다)
        #expect(Diagnostics.run(input(monthlyContribution: 640_000))
                .diagnosis(.savingsRate)?.status == .watch)
        // 부동산: 순자산 10억, 상한 35%, 비유동 3억 5,000만 정확히 → 상한 안(주의 — 90% 넘음)
        #expect(Diagnostics.run(input(illiquid: 350_000_000))
                .diagnosis(.realEstateShare)?.status == .watch)
    }

    @Test("국가 비중 머리줄은 함께 반올림해 합이 100 을 넘지 않는다 (251번)")
    func countryHeadlineSumsTo100() throws {
        // 미국 50.5% · 한국 49.5% — 따로 반올림하면 51 + 50 = 101. 최대잔여법이면 같은 소수부는 앞(미국)에 → 51 · 49.
        let diagnosis = try #require(Diagnostics.run(input(us: 353_500_000, kr: 346_500_000)).diagnosis(.countryMix))
        #expect(diagnosis.headline.hasPrefix("미국 51% · 한국 49%"))
    }

    @Test("월 소득이 없을 때 안내는 구성원 편집으로 보낸다 (240 · 245번)")
    func savingsUnknownPointsToMembers() {
        let diagnosis = Diagnostics.run(input(monthlyIncome: 0)).diagnosis(.savingsRate)
        #expect(diagnosis?.action.contains("구성원 줄의 편집 → 월 소득") == true)
    }

    // MARK: - 4) 세제혜택 계좌

    private func account(_ kind: AccountKind, paid: Int, limit: Int) -> LimitAccountInput {
        LimitAccountInput(kind: kind, name: kind.label,
                          contributedThisYear: won(paid), annualLimit: won(limit))
    }

    @Test("세제혜택 계좌가 없으면 입력 필요 (239번)")
    func limitsUnknown() {
        #expect(Diagnostics.run(input()).diagnosis(.taxAdvantagedOrder)?.status == .unknown)
    }

    @Test("한도에 닿지 않은 넣은 돈은 제목 · 할 일을 바꾸지 않는다 — 남은 금액은 종류별 줄에만 (239 · 267번)")
    func limitsIgnorePaid() throws {
        // 입력 순서를 뒤집어 넣어도 사용자가 정한 순서(IRP → 연금저축 → ISA)로 말한다.
        // 한도에 닿지 않은 납입액은 판정을 바꾸지 않는다 — 닿으면 `올해 다 채움` 이다(265 · 267번, 아래 시험).
        let accounts = [
            account(.isa, paid: 0, limit: 20_000_000),
            account(.pensionSavings, paid: 2_000_000, limit: 6_000_000),
            account(.irp, paid: 1_000_000, limit: 3_000_000)
        ]
        let diagnosis = try #require(Diagnostics.run(input(accounts: accounts)).diagnosis(.taxAdvantagedOrder))
        // 한도 합계 2,000만 + 600만 + 300만 = 2,900만. 남은 금액(납입액에서 셈)은 말하지 않는다.
        #expect(diagnosis.headline == "세제혜택 계좌 3개 · 한도 합계 2,900만원")
        #expect(diagnosis.action.contains("IRP → 연금저축 → ISA"))
        #expect(!diagnosis.headline.contains("남음"))
        #expect(!diagnosis.action.contains("남음"))
        #expect(diagnosis.progress == nil)
        // 납입액을 바꿔도 결과가 같다.
        let paidDifferently = accounts.map { account($0.kind, paid: 0, limit: $0.annualLimit.minorUnits) }
        let other = try #require(Diagnostics.run(input(accounts: paidDifferently)).diagnosis(.taxAdvantagedOrder))
        #expect(other.headline == diagnosis.headline)
        #expect(other.action == diagnosis.action)
        // 평가액이 없어도 넣은 돈을 적었으면 종류별 줄 — IRP 100만 / 300만 → 200만 남음 · 연금저축 200만 / 600만 → 400만 남음.
        // ISA 는 0 이라 줄이 없다. 아무것도 안 적었으면 줄이 없다 (267번).
        #expect(diagnosis.detail == "IRP · 넣은 돈 100만원 / 300만원 · 200만원 남음\n연금저축 · 넣은 돈 200만원 / 600만원 · 400만원 남음")
        #expect(other.detail == nil)
    }

    @Test("넣은 돈은 종류별로 더하고 계좌마다 한도까지만 센다 · 다 채우면 `올해 다 채움` (267번)")
    func limitsContributionLines() throws {
        func line(_ kind: AccountKind, paid: Int, limit: Int, balance: Int) -> LimitAccountInput {
            LimitAccountInput(kind: kind, name: kind.label, contributedThisYear: won(paid),
                              annualLimit: won(limit), balance: won(balance))
        }
        // 아빠 IRP 300만 중 400만(넘친 100만은 안 셈 → 300만) + 엄마 IRP 300만 중 60만 = 360만 / 600만 → 240만 남음.
        // 연금저축 600만 / 600만 → 다 채움. ISA 0 → 붙는 말 없음 (파이썬으로 따로 셈).
        let accounts = [
            line(.irp, paid: 4_000_000, limit: 3_000_000, balance: 30_000_000),
            line(.irp, paid: 600_000, limit: 3_000_000, balance: 5_000_000),
            line(.pensionSavings, paid: 6_000_000, limit: 6_000_000, balance: 45_000_000),
            line(.isa, paid: 0, limit: 20_000_000, balance: 40_000_000),
        ]
        let diagnosis = try #require(Diagnostics.run(input(accounts: accounts)).diagnosis(.taxAdvantagedOrder))
        #expect(diagnosis.detail == "IRP 3,500만원 · 넣은 돈 360만원 / 600만원 · 240만원 남음\n연금저축 4,500만원 · 올해 다 채움\nISA 4,000만원\n올해 한도 합계 3,200만원\n넣은 돈은 진단 기준에 적어 둔 금액입니다. 증권사 앱 금액과 맞춰 보세요.")
    }

    @Test("지금 평가액을 보인다 — 합계 · 투자자산 비중 · 종류별(같은 종류는 더함) (259번)")
    func limitsShowBalance() throws {
        func balanced(_ kind: AccountKind, limit: Int, balance: Int) -> LimitAccountInput {
            LimitAccountInput(kind: kind, name: kind.label, contributedThisYear: won(0),
                              annualLimit: won(limit), balance: won(balance))
        }
        // 아빠 IRP 3,000만 · 엄마 IRP 500만 · 연금저축 4,500만 · ISA 4,000만 = 1억 2,000만. 투자자산 7억 중 17.14% → 17%.
        // 한도 300만 + 300만 + 600만 + 2,000만 = 3,200만 (파이썬으로 따로 셈).
        let accounts = [
            balanced(.isa, limit: 20_000_000, balance: 40_000_000),
            balanced(.irp, limit: 3_000_000, balance: 30_000_000),
            balanced(.pensionSavings, limit: 6_000_000, balance: 45_000_000),
            balanced(.irp, limit: 3_000_000, balance: 5_000_000),
        ]
        let diagnosis = try #require(Diagnostics.run(input(accounts: accounts)).diagnosis(.taxAdvantagedOrder))
        #expect(diagnosis.headline == "세제혜택 계좌 4개 · 평가액 1억 2,000만원 (투자자산의 17%)")
        // 작년 기록을 안 넘기면 올해 증감은 적지 않는다 — 종류마다 한 줄 · 한도 합계 · 증권사 앱 안내
        #expect(diagnosis.detail == "IRP 3,500만원\n연금저축 4,500만원\nISA 4,000만원\n올해 한도 합계 3,200만원\n올해 넣은 돈은 증권사 앱에서 확인하세요.")
        #expect(diagnosis.progress == nil)
    }

    @Test("작년 마지막 점검 대비 올해 증감 — 종류별 · 부호 · 넣은 돈 + 수익이라는 안내 (260번)")
    func limitsShowYearGrowth() throws {
        func line(_ kind: AccountKind, balance: Int, start: Int?) -> LimitAccountInput {
            LimitAccountInput(kind: kind, name: kind.label, contributedThisYear: won(0), annualLimit: won(0),
                              balance: won(balance), yearStartBalance: start.map { won($0) })
        }
        // IRP 3,000만(작년 말 2,700만) + 올해 연 IRP 500만(작년 말 0) → +800만 · 연금저축 4,500만(3,900만) → +600만 ·
        // ISA 4,000만(4,200만) → -200만 (파이썬으로 따로 셈). 한도를 안 적어 한도 합계 줄은 없다.
        let accounts = [
            line(.irp, balance: 30_000_000, start: 27_000_000),
            line(.irp, balance: 5_000_000, start: 0),
            line(.pensionSavings, balance: 45_000_000, start: 39_000_000),
            line(.isa, balance: 40_000_000, start: 42_000_000),
        ]
        let diagnosis = try #require(Diagnostics.run(input(accounts: accounts)).diagnosis(.taxAdvantagedOrder))
        #expect(diagnosis.detail == "IRP 3,500만원 · 올해 +800만원\n연금저축 4,500만원 · 올해 +600만원\nISA 4,000만원 · 올해 -200만원\n올해 증감은 넣은 돈과 수익을 합친 값입니다. 실제로 넣은 돈은 증권사 앱에서 확인하세요.")

        // ISA 만 작년 기록이 없으면 그 줄만 `작년 말 기록 없음`
        let partly = accounts.map { $0.kind == .isa ? line(.isa, balance: 40_000_000, start: nil) : $0 }
        let other = try #require(Diagnostics.run(input(accounts: partly)).diagnosis(.taxAdvantagedOrder))
        #expect(other.detail?.contains("ISA 4,000만원 · 작년 말 기록 없음") == true)
        #expect(other.detail?.contains("IRP 3,500만원 · 올해 +800만원") == true)
    }

    @Test("10 ~ 12월에만 주의, 그 밖은 지킴 · 문구가 계좌 종류에 맞다 (239번)")
    func limitsSeasonAndWording() {
        let all: [AccountKind] = [.irp, .pensionSavings, .isa]
        #expect(Diagnostics.taxStatus(monthsLeft: 3, kinds: all) == .watch)
        #expect(Diagnostics.taxStatus(monthsLeft: 1, kinds: all) == .watch)
        #expect(Diagnostics.taxStatus(monthsLeft: 4, kinds: all) == .pass)
        let both = Diagnostics.taxAction(kinds: [.irp, .pensionSavings, .isa], monthsLeft: 1)
        #expect(both.hasPrefix("올해가 1달 남았습니다. 증권사 앱에서 IRP → 연금저축 → ISA 순서로"))
        #expect(both.contains("해가 바뀌면 사라집니다"))
        #expect(both.contains("다음 해로 넘어갈 수 있어"))
        let isaOnly = Diagnostics.taxAction(kinds: [.isa], monthsLeft: 1)
        #expect(!isaOnly.contains("사라집니다"))
        #expect(isaOnly.contains("다음 해로 넘어갈 수 있어"))
        let early = Diagnostics.taxAction(kinds: [.irp], monthsLeft: 8)
        #expect(early.hasPrefix("다음 적립은 IRP 순서로 채웁니다."))
        // 한도를 0 으로 둔 계좌도 순서에는 든다 — 순서에는 한도가 필요 없다.
        #expect(Diagnostics.fillOrder([account(.isa, paid: 0, limit: 0), account(.irp, paid: 0, limit: 0)],
                                      order: Diagnostics.defaultContributionOrder) == [.irp, .isa])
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

    @Test("ISA 만 있으면 연말에도 주의를 띄우지 않는다 (265번)")
    func limitsIsaOnlyNoWatch() {
        #expect(Diagnostics.taxStatus(monthsLeft: 1, kinds: [.isa]) == .pass)
        #expect(Diagnostics.taxStatus(monthsLeft: 8, kinds: [.isa]) == .pass)
    }

    @Test("올해 다 채움 — 연금 계좌를 다 채우면 연말에도 지킴 · 같은 종류는 모두 채워야 · 한도가 없으면 채움이 아니다 (265 · 267번)")
    func limitsFilledThisYear() {
        // 채움 = 그해 넣은 돈이 한도에 닿음. 아빠 IRP 300만 채움 · 엄마 IRP 300만 아직 · 연금저축 600만 채움.
        let dadIRP = account(.irp, paid: 3_000_000, limit: 3_000_000)
        let momIRP = account(.irp, paid: 0, limit: 3_000_000)
        let pension = account(.pensionSavings, paid: 6_000_000, limit: 6_000_000)
        let isa = account(.isa, paid: 0, limit: 20_000_000)
        #expect(Diagnostics.filledKinds([dadIRP, momIRP, pension, isa]) == [.pensionSavings])
        #expect(Diagnostics.filledKinds([dadIRP, pension, isa]) == [.irp, .pensionSavings])
        // 한도를 안 적은 계좌는 납입액이 0 이어도 채운 것이 아니다
        #expect(Diagnostics.filledKinds([account(.irp, paid: 0, limit: 0)]).isEmpty)

        let all: [AccountKind] = [.irp, .pensionSavings, .isa]
        #expect(Diagnostics.taxStatus(monthsLeft: 1, kinds: all, filled: [.pensionSavings]) == .watch)
        #expect(Diagnostics.taxStatus(monthsLeft: 1, kinds: all, filled: [.irp, .pensionSavings]) == .pass)

        let some = Diagnostics.taxAction(kinds: all, monthsLeft: 1, filled: [.pensionSavings])
        #expect(some.hasPrefix("올해가 1달 남았습니다. 증권사 앱에서 IRP → ISA 순서로"))
        #expect(some.contains("올해 다 채움: 연금저축."))
        #expect(some.contains("올해 넣은 돈을 적어 두면 한도에 닿은 계좌는 다시 묻지 않습니다"))
        let pensionDone = Diagnostics.taxAction(kinds: all, monthsLeft: 1, filled: [.irp, .pensionSavings])
        #expect(pensionDone.hasPrefix("올해 다 채움: IRP · 연금저축. ISA 는"))
        let allDone = Diagnostics.taxAction(kinds: all, monthsLeft: 1, filled: Set(all))
        #expect(allDone == "올해 다 채움: IRP · 연금저축 · ISA. 올해 챙길 것이 없습니다 — 새해가 되면 넣은 돈이 0 부터 다시 셉니다.")
    }

    @Test("올해 한도 줄 — 진단이 주의일 때만, 채움 표시가 없는 연금 계좌를 순서대로 (282번)")
    func limitsYearEndRow() {
        // 아빠 IRP 채움 · 엄마 IRP 아직 · 연금저축 채움 · ISA 아직 → 12월(남은 달 1)에 IRP 만 남는다.
        let dadIRP = account(.irp, paid: 3_000_000, limit: 3_000_000)
        let momIRP = account(.irp, paid: 0, limit: 3_000_000)
        let pension = account(.pensionSavings, paid: 6_000_000, limit: 6_000_000)
        let isa = account(.isa, paid: 0, limit: 20_000_000)
        let order = Diagnostics.defaultContributionOrder
        let december = Diagnostics.yearEndLimit([dadIRP, momIRP, pension, isa], order: order, monthsLeft: 1)
        #expect(december?.kinds == [AccountKind.irp])
        #expect(december?.monthsLeft == 1)
        // 9월(남은 달 4)에는 줄이 없다 — 진단도 `지킴`.
        #expect(Diagnostics.yearEndLimit([dadIRP, momIRP, pension, isa], order: order, monthsLeft: 4) == nil)
        // 연금 계좌를 다 채웠으면 연말에도 없다 — ISA 는 넘어갈 수 있어 묻지 않는다.
        #expect(Diagnostics.yearEndLimit([dadIRP, pension, isa], order: order, monthsLeft: 1) == nil)
        #expect(Diagnostics.yearEndLimit([isa], order: order, monthsLeft: 1) == nil)
        #expect(Diagnostics.yearEndLimit([], order: order, monthsLeft: 1) == nil)
        // 아무것도 안 채웠으면 사용자가 정한 순서대로 — 연금저축을 앞에 두면 연금저축 먼저.
        let none = Diagnostics.yearEndLimit([momIRP, account(.pensionSavings, paid: 0, limit: 6_000_000), isa],
                                            order: [.pensionSavings, .irp, .isa], monthsLeft: 3)
        #expect(none?.kinds == [AccountKind.pensionSavings, AccountKind.irp])
        #expect(none?.monthsLeft == 3)
    }

    // MARK: - 3-2) 주식 비중 (257번)

    private func equityInput(equity: Int, age: Int?) -> DiagnosticsInput {
        var base = input()          // 투자자산 7억, 허용 오차 5%p → 기준 ±10%p
        base.byAssetClass = [.equity: won(equity), .bond: won(700_000_000 - equity)]
        base.headAge = age
        return base
    }

    @Test("50세 · 주식 60% → 기준 60% 지킴")
    func equityShareOnGuide() {
        let diagnosis = Diagnostics.run(equityInput(equity: 420_000_000, age: 50)).diagnosis(.equityShare)
        #expect(diagnosis?.status == .pass)
        #expect(diagnosis?.headline == "주식 · ETF 60% (기준 110 − 50세 = 60%)")
        #expect(diagnosis?.progress == 1)
    }

    @Test("기준 +10%p 는 경계 안 — 지킴, +15%p 는 주의 (조치는 내지 않는다)")
    func equityShareBand() {
        // 490 / 700 = 70% → 60 + 10 (경계)
        #expect(Diagnostics.run(equityInput(equity: 490_000_000, age: 50)).diagnosis(.equityShare)?.status == .pass)
        // 525 / 700 = 75%
        let over = Diagnostics.run(equityInput(equity: 525_000_000, age: 50)).diagnosis(.equityShare)
        #expect(over?.status == .watch)
        #expect(over?.action.contains("15%p 많습니다") == true)
        // 0% 여도 조치가 아니라 주의
        let none = Diagnostics.run(equityInput(equity: 0, age: 50)).diagnosis(.equityShare)
        #expect(none?.status == .watch)
        #expect(none?.action.contains("60%p 적습니다") == true)
    }

    @Test("나이를 모르면 판단하지 않는다")
    func equityShareNeedsAge() {
        #expect(Diagnostics.run(input()).diagnosis(.equityShare)?.status == .unknown)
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
