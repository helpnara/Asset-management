import Foundation

/// 주 하나의 순자산 — 회고의 달별 그림이 받는 값 (276번).
public struct WeeklyValue: Sendable, Hashable {
    public let date: Date
    public let value: Money
    public init(date: Date, value: Money) {
        self.date = date
        self.value = value
    }
}

/// 날짜가 있는 목돈 (`CashEvent` 를 값으로).
public struct DatedAmount: Sendable, Hashable {
    public let date: Date
    public let amount: Money
    public init(date: Date, amount: Money) {
        self.date = date
        self.amount = amount
    }
}

/// **한 달 막대** — 월봉이 주던 것(어디서 끝났나 · 얼마나 흔들렸나)에 **왜 움직였나**(넣은 돈 · 자란 돈)를 더한 것.
public struct MonthBar: Sendable, Hashable, Identifiable {
    public let monthStart: Date
    public var id: Date { monthStart }
    /// 그 달 마지막 점검의 순자산.
    public let endValue: Money
    /// 직전 기록(앞 달의 마지막 주)부터의 증감 · 넣은 돈 · 자란 돈. 앞 기록이 없는 첫 달은 **그 달의 첫 기록부터**
    /// 잰다(283번) — 그 달에 한 번만 적었으면 견줄 것이 없어 nil.
    public let attribution: ChangeAttribution?
    /// 그 달 점검 값의 최저 · 최고 — 봉의 꼬리 몫.
    public let low: Money
    public let high: Money
    /// 그 달에 적힌 주의 수.
    public let weeks: Int
    /// **그 달의 목돈** (291번) — 들어온 것은 양수, 나간 것은 음수. 없으면 0. `attribution.contributed` 에 이미 들어 있다.
    /// 막대에는 이 몫을 넣지 않는다: 목돈 든 달 하나가 눈금을 다 써서 나머지 달이 납작해졌다(12-26 사용자의 첫 결산).
    public let lumpSum: Money

    /// **막대에 그리는 넣은 돈** — 달마다 넣는 몫(월 적립의 날수 어림). 목돈은 뺀다.
    public var steadyContribution: Money? {
        attribution.map { $0.contributed - lumpSum }
    }

    /// 쌓은 막대의 위 끝 · 아래 끝(최소 단위). 양수끼리 위로, 음수끼리 아래로 쌓인다. 증감을 못 나눈 달은 0.
    public var stackTop: Int {
        guard let attribution, let steady = steadyContribution else { return 0 }
        return max(steady.minorUnits, 0) + max(attribution.gained.minorUnits, 0)
    }

    public var stackBottom: Int {
        guard let attribution, let steady = steadyContribution else { return 0 }
        return min(steady.minorUnits, 0) + min(attribution.gained.minorUnits, 0)
    }
}

/// **월 · 연 단위로 묶어 보기** (276번, 12-15 사용자: *"주단위로 값이 나오니깐 월봉, 연봉 처럼"* → *"회고가 가장 좋은 것 같아"*).
///
/// 봉차트 대신 막대다 — 순자산은 넣은 돈 · 꺼내 쓴 돈 · 시장이 함께 움직여서, 봉의 오르내림만으로는 까닭을 모른다.
/// 넣은 돈은 회고와 같은 어림(`ChangeAttribution` — 계획의 월 적립을 날수로 나눔 + 목돈)이다. 기록이 없는 달은 막대가 없다.
public enum PeriodBars {

    /// `start ..< end` 의 달마다 막대 하나. 연간 회고면 열두 달.
    /// **목돈 표시를 둘 높이** (291번) — 가장 높은 막대 위로 막대 전체 높이의 `headroom` 만큼 띄운다.
    /// 목돈 든 달이 없으면 nil — 표시도, 띄울 자리도 필요 없다. 막대가 다 0 이면 목돈 크기에서 어림한다.
    public static func lumpMarkerLevel(_ bars: [MonthBar], headroom: Double = 0.22) -> Double? {
        let lumps = bars.filter { $0.attribution != nil && $0.lumpSum.minorUnits != 0 }
        guard !lumps.isEmpty else { return nil }
        let top = Double(bars.map(\.stackTop).max() ?? 0)
        let bottom = Double(bars.map(\.stackBottom).min() ?? 0)
        let largestLump = Double(lumps.map { abs($0.lumpSum.minorUnits) }.max() ?? 0)
        let range = max(top - bottom, largestLump / 20, 1)
        return top + range * headroom
    }

    public static func months(from start: Date, to end: Date, points: [WeeklyValue],
                              monthlyContribution: Money, schedule: ContributionSchedule? = nil,
                              lumps: [DatedAmount] = [],
                              calendar: Calendar = .app) -> [MonthBar] {
        // 일정을 받으면 달마다 그때의 금액으로 센다 (292번). 없으면 예전처럼 금액 하나로.
        let schedule = schedule ?? ContributionSchedule(fallback: monthlyContribution)
        let sorted = points.sorted { $0.date < $1.date }
        var bars: [MonthBar] = []
        var cursor = start
        while cursor < end {
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            let inMonth = sorted.filter { $0.date >= cursor && $0.date < next }
            defer { cursor = next }
            guard let last = inMonth.last else { continue }
            // 앞 기록이 없는 첫 달은 그 달의 첫 기록에서 잰다 — 회고 요약과 같은 규칙(`PeriodEnds`, 283번).
            let base = PeriodEnds.find(in: sorted, from: cursor, to: next, date: \.date).base
            var attribution: ChangeAttribution?
            var lumpSum = Money.zero(last.value.currency)
            if let base {
                // 회고와 같은 규칙 — 목돈은 날짜로 견준다(기준 토요일 다음 날부터 마지막 토요일까지).
                let lump = lumps
                    .filter {
                        let day = calendar.startOfDay(for: $0.date)
                        return day > base.date && day <= last.date
                    }
                    .reduce(Money.zero(last.value.currency)) { $0 + $1.amount }
                lumpSum = lump
                attribution = ChangeAttribution.estimate(from: base.value, to: last.value,
                                                         schedule: schedule, since: base.date, until: last.date,
                                                         lumpSums: lump, calendar: calendar)
            }
            let values = inMonth.map(\.value.minorUnits)
            bars.append(MonthBar(
                monthStart: cursor,
                endValue: last.value,
                attribution: attribution,
                low: Money(minorUnits: values.min() ?? 0, currency: last.value.currency),
                high: Money(minorUnits: values.max() ?? 0, currency: last.value.currency),
                weeks: inMonth.count,
                lumpSum: lumpSum))
        }
        return bars
    }
}
