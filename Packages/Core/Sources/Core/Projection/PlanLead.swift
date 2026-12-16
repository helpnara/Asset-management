import Foundation

/// **계획보다 몇 달 앞인가** (284번 · K10).
///
/// `계획보다 2,300만원 앞서 있습니다` 는 금액이다. 같은 2,300만원이 자산 3억인 집과 30억인 집에서 뜻이 다르고,
/// 남에게 건넬 때는 금액을 말하기 어렵다. 그래서 **계획선 위의 자리**로도 적는다 — 지금 실제 금액이 계획선의
/// 몇 달 뒤 자리와 같은가(앞), 몇 달 전 자리와 같은가(뒤).
///
/// 계획선의 점은 한 달에 하나다(`ProjectionResult.points`). 점 사이는 곧게 이어 읽고 달 수는 반올림한다.
/// **계획선이 내려가는 구간을 지나야 하면 내지 않는다** — 은퇴 뒤 인출 구간이나 큰 지출이 낀 달에서는
/// "몇 달 앞" 이 뜻을 잃는다(같은 금액이 계획선 위에 두 번 나온다).
public enum PlanLead {

    /// - Parameters:
    ///   - values: 계획선의 점(최소 단위), 한 달에 하나.
    ///   - nowIndex: 오늘이 속한 점 — 오늘 이전의 마지막 점.
    ///   - onPlan: 오늘 자리의 계획 값. 보통 `values[nowIndex]` 이고, 점 사이의 목돈을 날짜대로 맞춘 값이다.
    ///   - actual: 실제 금액.
    /// - Returns: 앞이면 양수, 뒤면 음수의 달 수. 한 달이 안 되거나 낼 수 없으면 `nil`.
    public static func months(values: [Int], nowIndex: Int, onPlan: Int, actual: Int) -> Int? {
        guard values.indices.contains(nowIndex), actual != onPlan else { return nil }
        let found: Int? = actual > onPlan
            ? ahead(values: values, nowIndex: nowIndex, onPlan: onPlan, actual: actual)
            : behind(values: values, nowIndex: nowIndex, onPlan: onPlan, actual: actual).map { -$0 }
        guard let months = found, months != 0 else { return nil }
        return months
    }

    /// 앞으로 걸어가며 계획선이 실제 금액에 닿는 자리를 찾는다.
    private static func ahead(values: [Int], nowIndex: Int, onPlan: Int, actual: Int) -> Int? {
        var lower = onPlan
        var index = nowIndex
        while index + 1 < values.count {
            let upper = values[index + 1]
            guard upper >= lower else { return nil }
            if upper >= actual {
                return (index - nowIndex) + half(part: actual - lower, of: upper - lower)
            }
            lower = upper
            index += 1
        }
        // 계획선의 끝까지 가도 못 닿는다 — 계획의 마지막 금액보다 많다.
        return nil
    }

    /// 뒤로 걸어가며 계획선이 실제 금액이던 자리를 찾는다.
    private static func behind(values: [Int], nowIndex: Int, onPlan: Int, actual: Int) -> Int? {
        var upper = onPlan
        var index = nowIndex
        while index > 0 {
            let lower = values[index - 1]
            guard lower <= upper else { return nil }
            if lower <= actual {
                return (nowIndex - index) + half(part: upper - actual, of: upper - lower)
            }
            upper = lower
            index -= 1
        }
        // 계획선이 출발한 금액보다 적다 — 견줄 자리가 없다.
        return nil
    }

    /// 한 달 안에서의 자리(`part / span`)를 반올림한 0 또는 1. 곱이 `Int` 를 넘지 않게 나눠 센다.
    private static func half(part: Int, of span: Int) -> Int {
        guard span > 0 else { return 0 }
        return part >= span - part ? 1 : 0
    }

    /// `약 4개월` · `약 1년` · `약 2년 3개월`. 부호는 보지 않는다 — `앞` · `뒤` 는 부르는 쪽이 붙인다.
    public static func text(months: Int) -> String {
        let count = abs(months)
        guard count >= 12 else { return "약 \(count)개월" }
        let years = count / 12
        let rest = count % 12
        return rest == 0 ? "약 \(years)년" : "약 \(years)년 \(rest)개월"
    }
}

extension ProjectionResult {
    /// 오늘(`date`) 실제 금액이 이 계획선의 몇 달 앞 · 뒤 자리인가 (284번 · K10). `PlanLead.months` 에 점을 넘긴다.
    public func leadMonths(actual: Money, at date: Date, calendar: Calendar = .app) -> Int? {
        let day = calendar.startOfDay(for: date)
        guard let index = points.lastIndex(where: { $0.date <= day }),
              let onPlan = nominal(at: date, calendar: calendar) else { return nil }
        return PlanLead.months(values: points.map(\.nominal.minorUnits), nowIndex: index,
                               onPlan: onPlan.minorUnits, actual: actual.minorUnits)
    }
}

extension ProjectionInput {
    /// **시장이 빠진 데서 다시 굴린 사본** (284번 · K12 — `만약에` 의 `시장이 30% 빠지면`).
    ///
    /// 줄이는 것은 **계획 수익률로 굴리는 투자자산 덩어리**다 — 수익률 손잡이가 걸리는 것과 같은 덩어리
    /// (`settingInvestmentReturn`). 채권 · 금 · 예적금 · 부동산 · 보증금과 계좌에 수익률을 따로 적은 덩어리는
    /// 그대로 두고, 빚(음수 덩어리)도 줄이지 않는다. 한 번 빠지고 그 뒤는 가정대로 굴린다 — 회복을 가정하지 않는다.
    public func droppingInvestments(by drop: Ratio) -> ProjectionInput {
        guard drop.basisPoints > 0 else { return self }
        let keep = Ratio(basisPoints: max(0, 10_000 - drop.basisPoints))
        var copy = self
        for index in copy.buckets.indices
        where copy.buckets[index].profile == .investment && copy.buckets[index].followsPlanRate
            && copy.buckets[index].amount.minorUnits > 0 {
            copy.buckets[index].amount = copy.buckets[index].amount.scaled(by: keep)
        }
        return copy
    }
}
