import Foundation

/// 목표 비중과 실제 비중의 차이.
///
/// **비중은 네 층으로 잰다** (docs/08-feedback.md 15번).
///
/// | 층 | 무엇을 나누나 | 분모 | 목표 |
/// |---|---|---|---|
/// | 가족 | 구성원 | 가족 자산 합계 | 없음 |
/// | 구성원 | 계좌 | 그 사람의 자산 합계 | 없음 |
/// | 계좌 | 종목 | **그 계좌의 합계** | **있음 — 합이 100%** |
/// | (별도) | 지역 · 자산군 | 가족 자산 합계 | 있음 |
///
/// 목표가 붙는 곳은 **계좌 안의 종목**뿐이다. 계좌마다 투자 목적과 규모가 다르니
/// "이 계좌를 무엇으로 채울 것인가" 가 실제로 사람이 정하는 단위이기 때문이다.
/// 위의 두 층(가족→구성원, 구성원→계좌)은 목표를 둘 수 없다 — 계좌 잔고는
/// 급여와 한도가 정하는 것이라 사람이 비율로 고를 수 있는 값이 아니다.
///
/// 그와 **별개로** 가족 전체를 지역(미국·한국)과 자산군(부동산·주식·채권·금·연금)
/// 으로 갈라 본다. 이쪽은 계좌 구조를 가로지르는 질문이다.
///
/// **목표는 적은 그대로 쓴다 — 정규화하지 않는다.** 한때 목표 합으로 나눠
/// 비례 배분했는데, 그러면 20% 라고 적은 종목이 화면에는 33% 로 보였다.
/// 사용자가 요구한 표기는 `15/20%` — 적은 값이 그대로 보여야 한다.
/// 합이 100%가 아니면 숨기지 말고 **합계를 눈에 띄게 적는다**.
public enum Allocation {

    /// 한 줄의 판정 결과. 자산군 줄과 종목 줄이 같은 모양을 쓴다.
    public struct Slice: Sendable, Hashable, Identifiable {
        /// 이 덩어리를 가리키는 열쇠. **화면이 되찾을 때 쓴다.**
        /// 종목 층에서는 이름과 같고, 계좌·구성원 층에서는 그 개체의 UUID 다
        /// (docs/08-feedback.md 30번).
        public let key: String
        /// 자산군이면 자산군 이름, 종목이면 종목 이름.
        public let label: String
        /// 같은 이름으로 합친 실제 금액.
        public let amount: Money
        /// 실제 비중. 0.0~1.0
        public let actual: Decimal
        /// 목표 비중. **적은 그대로**다 (정규화하지 않는다).
        /// 없으면 nil — 그 자체가 알림거리다.
        public let target: Decimal?
        /// 화면에 적는 정수 퍼센트. **같은 층의 합이 정확히 100 이 되도록**
        /// 최대잔여법으로 맞춰 둔다 (docs/08-feedback.md 18번).
        ///
        /// 줄마다 따로 반올림하면 `32 + 8 + 16 + 7 + 38 = 101` 처럼 어긋난다.
        /// 비중 화면에서 합이 100 이 아닌 것은 그 자체로 틀려 보인다.
        public let actualPercent: Int
        /// 목표의 정수 퍼센트. 입력이 1%p 단위라 반올림이 필요 없다.
        public let targetPercent: Int?
        public let status: DriftStatus

        public var id: String { key }

        /// 목표에서 얼마나 벗어났나. 목표가 없으면 nil.
        public var drift: Decimal? {
            target.map { actual - $0 }
        }

        /// 사용자가 요구한 표기 — `15/20%`. 목표가 없으면 실제만 `15%`.
        ///
        /// 한 줄에 실제와 목표가 같이 서야 "지금 어떤 상황인지" 를 배지 없이도
        /// 읽을 수 있다. 조치·주의만으로는 얼마나 벗어났는지 알 수 없었다.
        public var comparisonLabel: String {
            guard let targetPercent else { return "\(actualPercent)%" }
            return "\(actualPercent)/\(targetPercent)%"
        }
    }

    /// 목표 대비 어느 쪽으로 얼마나 벗어났나 (docs/08-feedback.md 20번).
    ///
    /// 예전에는 `주의`·`조치` 두 단계였는데, **어느 쪽으로 벗어났는지**를
    /// 말해 주지 않아서 배지를 봐도 무엇을 해야 할지 알 수 없었다.
    /// 이제 방향을 말한다 — 넘쳤으면 `초과`, 모자라면 `부족`.
    ///
    /// **허용 오차 안이면 아무 말도 안 한다.** 지킴 배지를 달면 화면이
    /// 배지로 뒤덮이는데, 지키고 있는 것은 원래 조용해야 한다.
    public enum DriftStatus: Sendable, Hashable {
        /// 허용 오차 안. **화면에 아무것도 안 띄운다.**
        case onTrack
        /// 목표보다 많다.
        case over
        /// 목표보다 적다.
        case under
        /// 목표를 아직 안 정했다. **조용히 넘어가지 않는다** — 목표를 세우는
        /// 연습을 시키는 것도 이 앱이 하는 일이다.
        case noTarget

        public var label: String {
            switch self {
            case .onTrack: return ""
            case .over: return "초과"
            case .under: return "부족"
            case .noTarget: return "목표 없음"
            }
        }

        /// 목표에서 벗어났나. 진단이 셀 때 쓴다.
        public var isDrifting: Bool { self == .over || self == .under }
    }

    /// 판정 기준 — **퍼센트포인트 하나**다 (docs/08-feedback.md 20번).
    ///
    /// 예전에는 절대와 상대 중 큰 쪽을 썼는데, 두 숫자가 어떻게 맞물리는지
    /// 설명하기 어렵고 사용자가 조절하기도 어려웠다. **목표 비중을 지키는 것이
    /// 중요하다**는 것이 사용자의 판단이라, 기준은 좁고 단순한 편이 낫다.
    ///
    /// 기본 ±3%p — 목표 20%인 종목은 17~23% 안에 있으면 지키는 것으로 본다.
    public struct Tolerance: Sendable, Hashable {
        /// 허용 오차 (퍼센트포인트). 기본 3%p.
        public var absolute: Ratio

        public init(absolute: Ratio = Ratio(basisPoints: 300)) {
            self.absolute = absolute
        }

        /// 실제로 허용되는 폭. 목표 크기와 무관하게 같다.
        public var allowed: Decimal { absolute.fraction }
    }

    /// 비중을 잴 한 덩어리.
    ///
    /// **합치는 열쇠(`key`)와 화면에 적는 이름(`label`)은 다른 것이다.**
    /// 층마다 "같다" 의 뜻이 다르기 때문이다 (docs/08-feedback.md 30번).
    ///
    /// | 층 | 무엇이 같으면 합치나 | `key` |
    /// |---|---|---|
    /// | 계좌 안 종목 | **같은 종목**이면 합친다 — IRP·연금저축·ISA 에 흩어져 있어도 하나 | 이름 |
    /// | 구성원 안 계좌 | 합치지 않는다 — 이름이 같아도 **다른 계좌**다 | 계좌 UUID |
    /// | 가족 안 구성원 | 합치지 않는다 — 이름이 같아도 **다른 사람**이다 | 구성원 UUID |
    ///
    /// 열쇠를 안 주면 이름이 열쇠가 된다. 종목 층이 그 기본을 쓴다.
    public struct Entry: Sendable, Hashable {
        /// 합치는 열쇠. 같은 열쇠끼리 합쳐진다.
        public let key: String
        /// 화면에 적는 이름. 열쇠와 달라도 된다.
        public let label: String
        public let amount: Money
        /// 이 덩어리의 목표. 여럿이 같은 열쇠면 **합쳐서** 목표가 된다.
        public let targetBP: Int?

        public init(key: String? = nil, label: String, amount: Money, targetBP: Int?) {
            self.key = key ?? label
            self.label = label
            self.amount = amount
            self.targetBP = targetBP
        }
    }

    /// 한 층을 잰다.
    ///
    /// 목표의 합이 100%가 아니어도 막지 않는다. 대신 **적은 그대로** 판정하고,
    /// 합이 얼마인지는 `targetSumBP` 로 따로 알려 화면이 눈에 띄게 적게 한다.
    /// 정규화하지 않는 이유는 이 타입 맨 위에 적어 두었다.
    public static func slices(_ entries: [Entry],
                              tolerance: Tolerance = Tolerance()) -> [Slice] {
        guard !entries.isEmpty else { return [] }
        let currency = entries[0].amount.currency

        // 같은 **열쇠**를 합친다. 금액도 목표도 함께 더한다.
        // 이름이 아니라 열쇠인 이유는 `Entry` 에 적어 두었다.
        var order: [String] = []
        var labels: [String: String] = [:]
        var amounts: [String: Int] = [:]
        var targets: [String: Int?] = [:]
        for entry in entries {
            if amounts[entry.key] == nil {
                order.append(entry.key)
                labels[entry.key] = entry.label
                amounts[entry.key] = 0
                targets[entry.key] = Int?.none
            }
            amounts[entry.key]! += entry.amount.minorUnits
            if let bp = entry.targetBP {
                targets[entry.key] = (targets[entry.key] ?? nil).map { $0 + bp } ?? bp
            }
        }

        let total = amounts.values.reduce(0, +)
        guard total > 0 else { return [] }

        // 정수 퍼센트는 **줄마다 따로** 반올림하면 합이 100 이 안 된다.
        // 최대잔여법으로 한꺼번에 맞춘다.
        let percents = integerPercents(order.map { Decimal(amounts[$0] ?? 0) / Decimal(total) })

        return zip(order, percents).map { key, percent in
            let amount = amounts[key] ?? 0
            let actual = Decimal(amount) / Decimal(total)
            let bp = targets[key] ?? nil
            let target: Decimal? = bp.map { Decimal($0) / 10_000 }
            return Slice(
                key: key,
                label: labels[key] ?? key,
                amount: Money(minorUnits: amount, currency: currency),
                actual: actual,
                target: target,
                actualPercent: percent,
                targetPercent: bp.map { Int((Double($0) / 100).rounded()) },
                status: status(actual: actual, target: target, tolerance: tolerance)
            )
        }
    }

    /// 비율들을 정수 퍼센트로 바꾸되 **합이 정확히 100 이 되게** 한다.
    ///
    /// 최대잔여법(Hamilton). 먼저 다 내림하고, 남은 자리를 소수부가 큰 것부터
    /// 하나씩 나눠 준다. 선거구 의석을 나누는 그 방법이고, 여기서 필요한 성질도
    /// 같다 — **각자 제 값에 가장 가깝게, 그러면서 총합이 딱 맞게.**
    ///
    /// 합이 100 이 아닌 값들(예: 목표를 덜 적어 60%뿐)에는 쓰지 않는다.
    /// 그때는 100 으로 부풀리는 것이 거짓말이 된다.
    public static func integerPercents(_ fractions: [Decimal]) -> [Int] {
        guard !fractions.isEmpty else { return [] }
        let sum = fractions.reduce(Decimal(0), +)
        // 합이 1 이 아니면(=한 층이 아니면) 그냥 각자 반올림한다.
        guard abs(sum - 1) < Decimal(string: "0.0001")! else {
            return fractions.map { Decimals.roundedInt($0 * 100, rounding: .plain) }
        }

        let scaled = fractions.map { $0 * 100 }
        var result = scaled.map { Decimals.roundedInt($0, rounding: .down) }
        var remaining = 100 - result.reduce(0, +)
        guard remaining > 0 else { return result }

        // 소수부가 큰 것부터. 같으면 앞선 것에 준다 — 순서가 정해져야 결과가 늘 같다.
        //
        // 한 줄짜리 map+sorted 로 쓰면 컴파일러가 타입 추론을 못 끝낸다
        // ("unable to type-check this expression in reasonable time").
        // Decimal 연산과 튜플이 겹치면 그렇게 된다. 풀어 쓴다.
        var remainders: [(index: Int, fraction: Decimal)] = []
        remainders.reserveCapacity(scaled.count)
        for index in scaled.indices {
            let fraction: Decimal = scaled[index] - Decimal(result[index])
            remainders.append((index: index, fraction: fraction))
        }
        remainders.sort { left, right in
            if left.fraction == right.fraction { return left.index < right.index }
            return left.fraction > right.fraction
        }

        for entry in remainders {
            guard remaining > 0 else { break }
            result[entry.index] += 1
            remaining -= 1
        }
        return result
    }

    /// 적어 둔 목표의 합 (basis point). 100%(10,000)가 아니면 화면이 그렇게 적는다.
    ///
    /// 같은 열쇠는 합쳐서 센다 — `slices` 와 같은 규칙이어야 화면의 두 숫자가
    /// 어긋나지 않는다.
    public static func targetSumBP(_ entries: [Entry]) -> Int {
        var byKey: [String: Int] = [:]
        for entry in entries {
            guard let bp = entry.targetBP else { continue }
            byKey[entry.key, default: 0] += bp
        }
        return byKey.values.reduce(0, +)
    }

    static func status(actual: Decimal, target: Decimal?, tolerance: Tolerance) -> DriftStatus {
        guard let target else { return .noTarget }
        let gap = actual - target
        if abs(gap) <= tolerance.allowed { return .onTrack }
        return gap > 0 ? .over : .under
    }

    /// **팔지 않고 적립으로 맞춘다.**
    ///
    /// 리밸런싱은 보통 비싼 것을 팔아 싼 것을 사지만, 매도는 세금과 수수료가
    /// 들고 무엇을 팔지는 앱이 판단할 일이 아니다. 대신 이번에 넣을 돈을
    /// **어디에 얼마씩 나누면 목표에 가장 가까워지는지**를 답한다.
    ///
    /// 방법은 단순하다. 넣고 난 뒤의 목표 금액(`(총액 + 적립) × 목표비중`)에서
    /// 지금 금액을 뺀 **모자란 만큼**에 비례해 나눈다. 이미 목표를 넘긴 곳에는
    /// 넣지 않는다 — 그게 자연스럽게 비중을 되돌린다.
    public static func contributionSplit(_ slices: [Slice],
                                         contribution: Money) -> [(label: String, amount: Money)] {
        guard contribution.minorUnits > 0 else { return [] }
        let currency = contribution.currency
        let total = slices.reduce(0) { $0 + $1.amount.minorUnits }
        let after = Decimal(total + contribution.minorUnits)

        // 넣고 난 뒤 있어야 할 금액에서 지금을 뺀 부족분.
        var shortfalls: [(String, Decimal)] = []
        for slice in slices {
            guard let target = slice.target else { continue }
            let want = after * target
            let gap = want - Decimal(slice.amount.minorUnits)
            if gap > 0 { shortfalls.append((slice.label, gap)) }
        }
        let sum = shortfalls.reduce(Decimal(0)) { $0 + $1.1 }
        guard sum > 0 else { return [] }

        // 비례 배분 뒤 1원 단위 잔돈은 가장 많이 모자란 곳에 얹는다.
        var result: [(label: String, amount: Money)] = []
        var assigned = 0
        for (label, gap) in shortfalls {
            let share = Decimals.roundedInt(Decimal(contribution.minorUnits) * gap / sum,
                                            rounding: .bankers)
            result.append((label, Money(minorUnits: share, currency: currency)))
            assigned += share
        }
        if let index = shortfalls.enumerated().max(by: { $0.element.1 < $1.element.1 })?.offset {
            let remainder = contribution.minorUnits - assigned
            if remainder != 0 {
                result[index].amount += Money(minorUnits: remainder, currency: currency)
            }
        }
        return result.filter { $0.amount.minorUnits > 0 }
    }

    /// **분모가 줄어든 축으로 목표를 옮긴다** (257번 — 자산군 비중을 가족 자산 전체에서 투자자산으로 바꿀 때).
    ///
    /// 예전 목표는 부동산 · 전월세보증금 · 받을 돈까지 든 전체를 100% 로 두고 적은 값이다. 빠지는 칸(`excluded`)의 목표
    /// 합을 E 라 하면, 남는 칸은 `T × 10,000 ÷ (10,000 − E)` 로 늘린다 — 남는 칸끼리의 비율은 그대로이고, 예전 합이
    /// 100% 였으면 새 합도 100% 다(예전에 덜 적었으면 덜 적은 비율 그대로 남는다). 사용자에게 다시 적게 하지 않으려고
    /// 앱이 대신 한다(12-06 사용자).
    ///
    /// 값은 `unit`(기본 1%p = 100bp) 단위로 맞춘다 — 손잡이가 1%p 씩 움직이므로 61.54% 같은 값을 남기지 않는다.
    /// 새 합은 은행가 반올림, 나누기는 최대잔여법(`integerPercents` 와 같은 방법, 같으면 키 이름 순). 빠지는 칸이 없거나
    /// 빠지는 칸만으로 100% 이상이면 남는 칸을 그대로 둔다. 빠지는 칸은 결과에 없다.
    public static func rebasedTargets(_ targets: [String: Int], dropping excluded: Set<String>,
                                      unit: Int = 100) -> [String: Int] {
        let dropped = targets.filter { excluded.contains($0.key) }.reduce(0) { $0 + max($1.value, 0) }
        let kept = targets.filter { !excluded.contains($0.key) }
        guard dropped > 0, dropped < 10_000, unit > 0, !kept.isEmpty else { return kept }

        let keys = kept.keys.sorted()
        let scale = Decimal(10_000) / Decimal(10_000 - dropped)
        var raw: [Decimal] = []
        for key in keys {
            let value: Decimal = Decimal(max(kept[key] ?? 0, 0)) * scale / Decimal(unit)
            raw.append(value)
        }
        let keptSum = keys.reduce(0) { $0 + max(kept[$1] ?? 0, 0) }
        let total = Decimals.roundedInt(Decimal(keptSum) * scale / Decimal(unit), rounding: .bankers)
        var units = raw.map { Decimals.roundedInt($0, rounding: .down) }

        // 남은 자리는 소수부가 큰 칸부터. 풀어 쓴다 — Decimal 과 튜플이 겹치면 타입 추론이 끝나지 않는다.
        var order: [(index: Int, fraction: Decimal)] = []
        for index in keys.indices {
            let fraction: Decimal = raw[index] - Decimal(units[index])
            order.append((index, fraction))
        }
        order.sort { lhs, rhs in
            if lhs.fraction != rhs.fraction { return lhs.fraction > rhs.fraction }
            return lhs.index < rhs.index
        }
        var remaining = total - units.reduce(0, +)
        var cursor = 0
        while remaining > 0, !order.isEmpty {
            units[order[cursor % order.count].index] += 1
            remaining -= 1
            cursor += 1
        }

        var result: [String: Int] = [:]
        for (index, key) in keys.enumerated() {
            result[key] = min(units[index] * unit, 10_000)
        }
        return result
    }
}
