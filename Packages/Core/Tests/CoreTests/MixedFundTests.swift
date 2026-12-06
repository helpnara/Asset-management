import Foundation
import Testing
@testable import Core

/// 258번 — 혼합형 펀드 · TDF 를 주식 비중 하나로 나눠 센다.
/// 기댓값은 파이썬 `Decimal` 로 따로 계산했다(주식 몫 = 금액 × 비중 ÷ 10,000 을 0 쪽으로 버림, 채권 = 나머지).
@Suite("MixedFund — 혼합형 펀드 나눠 세기")
struct MixedFundTests {

    private func pairs(_ value: Int, _ assetClass: AssetClass, _ bp: Int) -> [String] {
        MixedFund.parts(value: value, assetClass: assetClass, equityShareBP: bp)
            .map { "\($0.assetClass.rawValue):\($0.value)" }
    }

    @Test("주식 비중만큼 주식, 나머지는 채권 — 두 조각의 합은 원래 금액")
    func splitsIntoEquityAndBond() {
        #expect(pairs(10_000_000, .equity, 7_000) == ["equity:7000000", "bond:3000000"])
        #expect(pairs(12_345_679, .equity, 6_500) == ["equity:8024691", "bond:4320988"])
        // 채권으로 분류해 둔 혼합형도 같은 뜻 — 적은 비중이 주식 몫이다
        #expect(pairs(12_345_679, .bond, 6_500) == ["equity:8024691", "bond:4320988"])
        // 1원은 주식 0 · 채권 1 — 버림이 1원을 잃지 않는다
        #expect(pairs(1, .equity, 5_000) == ["equity:0", "bond:1"])
        // 음수도 같은 식(0 쪽으로 버림)
        #expect(pairs(-1_000_001, .bond, 3_333) == ["equity:-333300", "bond:-666701"])
    }

    @Test("0 · 100% · 주식 채권 밖의 자산군은 나누지 않는다")
    func leavesOthersWhole() {
        #expect(pairs(10_000_000, .equity, 0) == ["equity:10000000"])
        #expect(pairs(10_000_000, .equity, 10_000) == ["equity:10000000"])
        #expect(pairs(10_000_000, .commodity, 5_000) == ["commodity:10000000"])
        #expect(pairs(10_000_000, .cash, 5_000) == ["cash:10000000"])
        #expect(MixedFund.isMixed(.equity, equityShareBP: 7_000))
        #expect(!MixedFund.isMixed(.deposit, equityShareBP: 7_000))
    }

    @Test("자산군 합계는 나눠 세고, 투자자산 · 국가 합계는 그대로")
    func rollUpSplitsAssetClassOnly() {
        let member = UUID(), account = UUID()
        func krw(_ value: Int) -> Money { Money(value, currency: .krw) }
        let positions = [
            // TDF 1,000만 — 주식 70%
            Position(memberID: member, accountID: account, assetClass: .equity, countryCode: "KR",
                     value: krw(10_000_000), isLiability: false, countsAsInvestable: true, equityShareBP: 7_000),
            Position(memberID: member, accountID: account, assetClass: .bond, countryCode: "US",
                     value: krw(5_000_000), isLiability: false, countsAsInvestable: true),
            Position(memberID: member, accountID: account, assetClass: .equity, countryCode: "US",
                     value: krw(20_000_000), isLiability: false, countsAsInvestable: true),
        ]
        let rollup = Valuation.rollUp(positions, base: .krw)
        #expect(rollup.investable == krw(35_000_000))
        #expect(rollup.byAssetClass[.equity] == krw(27_000_000))
        #expect(rollup.byAssetClass[.bond] == krw(8_000_000))
        #expect(rollup.byCountry["KR"] == krw(10_000_000))
        #expect(rollup.byCountry["US"] == krw(25_000_000))
    }
}
