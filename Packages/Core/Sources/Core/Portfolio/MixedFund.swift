import Foundation

/// **혼합형 펀드 · TDF 나눠 세기** (258번, 모델 5판).
///
/// 주식과 채권이 섞인 펀드(TDF 2045 · 자산배분형 등)를 종목 하나로 적으면 자산군이 하나뿐이라,
/// 주식 70% 짜리 TDF 가 통째로 "주식" 이나 "채권" 으로 셌다 — 자산군 막대 · 주식 비중 진단 · 궤적 수익률이 모두 기울었다.
/// 종목에 **주식 비중** 하나(`equityShareBP`)를 적으면 그 비율만큼 주식, 나머지를 채권으로 나눠 센다.
///
/// 칸을 하나만 둔 까닭(12-06 사용자: A안) — 혼합형의 대부분은 주식 + 채권이고, 입력이 한 번이다.
/// 나눠 세는 것은 **자산군 쪽 계산만**이다. 국가 · 계좌 · 구성원 합계는 종목 하나 그대로다.
public enum MixedFund {

    /// 나눌 수 있는 자산군 — 주식 · 채권. 다른 자산군(금 · 현금 …)에 적힌 비중은 무시한다.
    public static func canMix(_ assetClass: AssetClass) -> Bool {
        assetClass == .equity || assetClass == .bond
    }

    /// 비중이 나누는 값인가 — 0 은 "나누지 않음", 100% 이상도 나눌 것이 없다.
    public static func isMixed(_ assetClass: AssetClass, equityShareBP: Int) -> Bool {
        canMix(assetClass) && equityShareBP > 0 && equityShareBP < 10_000
    }

    /// 금액을 자산군 조각으로 나눈다. 나누지 않으면 `[(자산군, 금액)]` 하나.
    ///
    /// 주식 몫은 0 쪽으로 버림(`SafeMath.share`), 채권 몫은 나머지 — 두 조각의 합이 언제나 원래 금액이다
    /// (합계 화면과 자산군 합이 1원도 어긋나지 않게). 음수(부채)도 같은 식으로 나뉜다.
    public static func parts(value: Int, assetClass: AssetClass,
                             equityShareBP: Int) -> [(assetClass: AssetClass, value: Int)] {
        guard isMixed(assetClass, equityShareBP: equityShareBP) else { return [(assetClass, value)] }
        let equity = SafeMath.share(value, times: equityShareBP, over: 10_000)
        return [(.equity, equity), (.bond, value - equity)]
    }
}
