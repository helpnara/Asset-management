import Foundation
import Testing
@testable import Core

/// 이름으로 분류 짐작하기 (272번).
@Suite("NameClassifier — 이름과 분류가 어긋난 곳")
struct NameClassifierTests {

    @Test("`금` 한 글자는 따로 쓰일 때만 — 예금 · 연금 · 현금 · 금융은 금이 아니다")
    func goldNeedsItsOwnWord() {
        #expect(NameClassifier.hint(forHolding: "금")?.assetClass == .commodity)
        #expect(NameClassifier.hint(forHolding: "KRX 금현물")?.assetClass == .commodity)
        #expect(NameClassifier.hint(forHolding: "센골드")?.assetClass == .commodity)
        #expect(NameClassifier.hint(forHolding: "예금")?.assetClass == .deposit)
        #expect(NameClassifier.hint(forHolding: "현금")?.assetClass == .cash)
        #expect(NameClassifier.hint(forHolding: "연금저축펀드") == nil)
        #expect(NameClassifier.hint(forHolding: "금융주") == nil)
        #expect(NameClassifier.hint(forHolding: "지금은 보유") == nil)
        #expect(NameClassifier.hint(forHolding: "누적금액") == nil)
    }

    @Test("국내 ETF 상표는 첫 낱말일 때 — 이름에 미국이 있어도 상장은 한국")
    func koreanETFBrands() {
        let sp = NameClassifier.hint(forHolding: "TIGER 미국S&P500")
        #expect(sp?.instrumentType == .etf)
        #expect(sp?.countryCode == "KR")
        #expect(sp?.assetClass == nil)
        let gold = NameClassifier.hint(forHolding: "KODEX 골드선물(H)")
        #expect(gold?.assetClass == .commodity)
        #expect(gold?.instrumentType == .etf)
        #expect(gold?.countryCode == "KR")
        let bond = NameClassifier.hint(forHolding: "TIGER 미국채10년선물")
        #expect(bond?.assetClass == .bond)
        #expect(NameClassifier.hint(forHolding: "ACE 미국배당")?.countryCode == "KR")
    }

    @Test("미국 티커는 낱말이 통째로 같을 때 — 티커마다 자산군이 다르다")
    func usTickers() {
        let voo = NameClassifier.hint(forHolding: "VOO")
        #expect(voo?.assetClass == .equity)
        #expect(voo?.instrumentType == .etf)
        #expect(voo?.countryCode == "US")
        #expect(NameClassifier.hint(forHolding: "TLT")?.assetClass == .bond)
        #expect(NameClassifier.hint(forHolding: "GLD")?.assetClass == .commodity)
    }

    @Test("단서가 없으면 아무 말도 하지 않는다")
    func noClue() {
        #expect(NameClassifier.hint(forHolding: "삼성전자") == nil)
        #expect(NameClassifier.hint(forHolding: "") == nil)
        #expect(NameClassifier.mismatches(.init(accountName: "일반", accountKind: .general, holdingName: "삼성전자",
                                                assetClass: .cash, instrumentType: .cash, countryCode: "KR")).isEmpty)
    }

    @Test("금 계좌의 이름 없는 종목 — 계좌 이름 · 기관으로 금 · 원자재를 짐작한다")
    func goldAccountContext() {
        let input = NameClassifier.Input(memberName: "엄마", accountName: "금투자", institution: "실물, 센골드",
                                         accountKind: .other, holdingName: "실물",
                                         assetClass: .cash, instrumentType: .cash, countryCode: "KR")
        let found = NameClassifier.mismatches(input)
        #expect(found == [NameClassifier.Mismatch(field: .assetClass, current: "현금", suggested: "금 · 원자재")])
        #expect(NameClassifier.line(member: "엄마", account: "금투자", holding: "실물", found)
                == "엄마 · 금투자 · 실물 — 자산군 현금 → 금 · 원자재")
    }

    @Test("청약이 받을 돈 계좌에 있으면 — 계좌 종류는 계좌에서 한 번, 종목은 자산군만")
    func housingSubscription() {
        #expect(NameClassifier.accountMismatch(name: "주택청약종합저축", kind: .receivable)
                == NameClassifier.Mismatch(field: .accountKind, current: "받을 돈", suggested: "예적금 · 현금"))
        #expect(NameClassifier.accountMismatch(name: "주택청약종합저축", kind: .deposit) == nil)
        let found = NameClassifier.mismatches(.init(accountName: "주택청약종합저축", accountKind: .receivable,
                                                    holdingName: "주택청약", assetClass: .receivable,
                                                    instrumentType: .cash, countryCode: "KR"))
        #expect(found.map(\.field) == [.assetClass])
    }

    @Test("투자 계좌에서 고를 수 없는 자산군이면 말하지 않는다 — 연금저축의 정기예금")
    func pensionDepositIsQuiet() {
        #expect(NameClassifier.mismatches(.init(accountName: "연금", accountKind: .pensionSavings,
                                                holdingName: "정기예금", assetClass: .cash,
                                                instrumentType: .cash, countryCode: "KR")).isEmpty)
    }

    @Test("맞게 적었으면 빈 목록 · 상장 국가만 틀리면 그것만")
    func countryOnly() {
        #expect(NameClassifier.mismatches(.init(accountName: "위탁", accountKind: .general,
                                                holdingName: "KODEX 골드선물(H)", assetClass: .commodity,
                                                instrumentType: .etf, countryCode: "KR")).isEmpty)
        let found = NameClassifier.mismatches(.init(accountName: "위탁", accountKind: .general,
                                                    holdingName: "TIGER 미국S&P500", assetClass: .equity,
                                                    instrumentType: .etf, countryCode: "US"))
        #expect(found == [NameClassifier.Mismatch(field: .country, current: "미국", suggested: "한국")])
    }

    @Test("TDF 인데 주식 비중을 안 적었으면 — 적었으면 조용히")
    func mixedFundShare() {
        func input(_ bp: Int) -> NameClassifier.Input {
            .init(accountName: "IRP", accountKind: .irp, holdingName: "미래에셋 TDF2045",
                  assetClass: .equity, instrumentType: .fund, countryCode: "KR", equityShareBP: bp)
        }
        #expect(NameClassifier.mismatches(input(0)).map(\.field) == [.equityShare])
        #expect(NameClassifier.mismatches(input(6_000)).isEmpty)
    }

    @Test("계좌 이름이 말하는 종류")
    func accountKinds() {
        #expect(NameClassifier.accountKind(forAccount: "주택청약종합저축")?.0 == .deposit)
        #expect(NameClassifier.accountKind(forAccount: "IRP 계좌")?.0 == .irp)
        #expect(NameClassifier.accountKind(forAccount: "가족통장") == nil)
    }

    @Test("기타 계좌의 새 종목은 기타 — 현금이 아니다")
    func otherAccountDefault() {
        #expect(AccountKind.other.defaultAssetClass == .other)
        #expect(Set(AccountKind.other.allowedAssetClasses) == Set(AssetClass.allCases))
    }

    @Test("분류 점검 카드 — 없으면 지킴, 있으면 주의, 많으면 줄인다")
    func diagnosisCard() {
        func run(_ issues: [String], checked: Int) -> Diagnosis? {
            var input = DiagnosticsInput(
                netWorth: .zero(.krw), investable: .zero(.krw), illiquid: .zero(.krw), byCountry: [:],
                monthlySpending: .zero(.krw), withdrawalRate: Ratio(basisPoints: 400), monthlyIncome: .zero(.krw),
                monthlyContribution: .zero(.krw), savingsFloor: Ratio(basisPoints: 2_000),
                annualReturn: Ratio(basisPoints: 500), illiquidCap: Ratio(basisPoints: 5_000),
                usTarget: Ratio(basisPoints: 5_000), mixTolerance: Ratio(basisPoints: 500),
                yearsToRetirement: 20, currentYear: 2026)
            input.enabledKinds = [.classification]   // 이 카드만 — 다른 규칙은 0 원 입력을 판단하지 않게
            input.classificationIssues = issues
            input.checkedHoldings = checked
            return Diagnostics.run(input).diagnosis(.classification)
        }
        #expect(run([], checked: 0)?.status == .unknown)
        #expect(run([], checked: 5)?.status == .pass)
        let one = run(["엄마 · 금투자 · 실물 — 자산군 현금 → 금 · 원자재"], checked: 5)
        #expect(one?.status == .watch)
        #expect(one?.headline == "1곳의 분류를 확인하세요")
        #expect(one?.action.hasPrefix("엄마 · 금투자 · 실물 — 자산군 현금 → 금 · 원자재\n") == true)
        let many = run((1...8).map { "줄 \($0)" }, checked: 8)
        #expect(many?.action.contains("그 밖 2곳") == true)
        #expect(many?.action.contains("줄 7") == false)
    }
}

/// 투자 국가 (273번) — 상장은 한국이어도 돈이 걸린 나라.
@Suite("NameClassifier — 투자 국가")
struct InvestmentCountryTests {

    @Test("국내 상장 미국 지수 ETF 는 상장 한국 · 투자 미국")
    func koreanListedUSIndex() {
        let hint = NameClassifier.hint(forHolding: "TIGER 미국S&P500")
        #expect(hint?.countryCode == "KR")
        #expect(hint?.investmentCountryCode == "US")
        #expect(NameClassifier.hint(forHolding: "KODEX 미국나스닥100")?.investmentCountryCode == "US")
        #expect(NameClassifier.hint(forHolding: "VOO")?.investmentCountryCode == "US")
    }

    @Test("여러 나라 · 한국 밖은 기타, 국내 지수는 한국")
    func globalAndKorea() {
        #expect(NameClassifier.hint(forHolding: "ACE 글로벌반도체")?.investmentCountryCode == "XX")
        #expect(NameClassifier.hint(forHolding: "KODEX 코스피")?.investmentCountryCode == "KR")
    }

    @Test("회사 이름의 낱말은 나라가 아니다 — 신세계 · 다우기술")
    func companyNames() {
        #expect(NameClassifier.hint(forHolding: "신세계") == nil)
        #expect(NameClassifier.hint(forHolding: "다우기술") == nil)
    }

    @Test("금 · 현금성은 나라를 묻지 않는다")
    func nationless() {
        #expect(NameClassifier.hint(forHolding: "KODEX 미국 골드")?.investmentCountryCode == nil)
        #expect(NameClassifier.hint(forHolding: "GLD")?.investmentCountryCode == nil)
    }

    @Test("투자 국가가 한국으로 적힌 미국 지수 ETF — 투자 국가만 짚는다")
    func mismatch() {
        let input = NameClassifier.Input(accountName: "연금저축", accountKind: .pensionSavings,
                                         holdingName: "TIGER 미국S&P500", assetClass: .equity,
                                         instrumentType: .etf, countryCode: "KR", investmentCountryCode: "KR")
        let found = NameClassifier.mismatches(input)
        #expect(found == [NameClassifier.Mismatch(field: .investmentCountry, current: "한국", suggested: "미국")])
        #expect(NameClassifier.line(member: "", account: "연금저축", holding: "TIGER 미국S&P500", found)
                == "연금저축 · TIGER 미국S&P500 — 투자 국가 한국 → 미국")
        var fixed = input
        fixed.investmentCountryCode = "US"
        #expect(NameClassifier.mismatches(fixed).isEmpty)
    }
}

/// `유지` 한 곳 (274번) — 줄에서는 빠지고 수만 밝힌다.
@Suite("분류 점검 — 유지한 곳")
struct KeptClassificationTests {
    private func run(_ issues: [String], kept: Int) -> Diagnosis? {
        var input = DiagnosticsInput(
            netWorth: .zero(.krw), investable: .zero(.krw), illiquid: .zero(.krw), byCountry: [:],
            monthlySpending: .zero(.krw), withdrawalRate: Ratio(basisPoints: 400), monthlyIncome: .zero(.krw),
            monthlyContribution: .zero(.krw), savingsFloor: Ratio(basisPoints: 2_000),
            annualReturn: Ratio(basisPoints: 500), illiquidCap: Ratio(basisPoints: 5_000),
            usTarget: Ratio(basisPoints: 5_000), mixTolerance: Ratio(basisPoints: 500),
            yearsToRetirement: 20, currentYear: 2026)
        input.enabledKinds = [.classification]
        input.classificationIssues = issues
        input.checkedHoldings = 5
        input.keptClassifications = kept
        return Diagnostics.run(input).diagnosis(.classification)
    }

    @Test("다 유지했으면 지킴 — 유지한 곳 수를 밝힌다")
    func allKept() {
        let d = run([], kept: 2)
        #expect(d?.status == .pass)
        #expect(d?.headline == "종목 5개 — 이름과 어긋난 분류가 없습니다 · 유지한 곳 2")
    }

    @Test("남은 곳이 있으면 주의 · 유지한 곳은 머리줄에만")
    func someKept() {
        let d = run(["줄 1"], kept: 1)
        #expect(d?.status == .watch)
        #expect(d?.headline == "1곳의 분류를 확인하세요 · 유지한 곳 1")
        #expect(d?.action.contains("한 번에 고치기") == true)
    }

    @Test("유지한 곳이 없으면 머리줄은 그대로")
    func noneKept() {
        #expect(run([], kept: 0)?.headline == "종목 5개 — 이름과 어긋난 분류가 없습니다")
    }
}
