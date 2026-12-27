import Foundation

/// **실제로 넣는 금액 — 계획과 다르게 넣고 있을 때만 적는 한 줄** (docs/08-feedback.md 292번).
///
/// 2026-12-27 사용자: *"계획은 수정하지 않고 실제로 넣은 금액에 대한 변경사항을 반영하는 것 … 계획이 자주 바뀌면 안되고,
/// 수립된 계획을 잘 따라가는지를 점검할 수 있는 앱이 되어야"*.
///
/// 계획의 `매월 적립`(과 그것을 고친 날 — `ContributionStep`, 288번)은 **계획선**이 읽는다. 여기 적는 것은 그와
/// 따로다 — 넣은 돈 · 자란 돈 어림과 "계획을 따라가고 있나" 가 읽고, **계획선은 읽지 않는다.** 그래서 실제를 적어도
/// 계획은 움직이지 않는다. 달마다 적는 것이 아니라 달라진 날만 적는다(12-16 에 뺀 K3 과 다른 점).
public struct ActualStep: Sendable, Hashable {
    /// 그날 0시부터.
    public var date: Date
    /// 그날부터 실제로 넣는 월 금액. **nil 이면 "다시 계획대로"** 다.
    public var monthly: Money?

    public init(date: Date, monthly: Money?) {
        self.date = date
        self.monthly = monthly
    }
}

public enum ActualSteps {

    /// `계획대로` 를 적는 글자 — `2026-12-01=p`.
    static let followsPlan = "p"

    /// `2026-09-01=2000000;2026-12-01=p` — 날짜=원 또는 날짜=p. 읽을 수 없는 토막은 건너뛴다. 날짜 순으로 돌려준다.
    public static func parse(_ raw: String, calendar: Calendar = .app) -> [ActualStep] {
        var steps: [ActualStep] = []
        for token in raw.split(separator: ";") {
            let sides = token.split(separator: "=")
            guard sides.count == 2 else { continue }
            let parts = sides[0].split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                  let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            else { continue }
            let day = calendar.startOfDay(for: date)
            if sides[1] == followsPlan {
                steps.append(ActualStep(date: day, monthly: nil))
            } else if let amount = Int(sides[1]), amount >= 0 {
                steps.append(ActualStep(date: day, monthly: Money(minorUnits: amount, currency: .krw)))
            }
        }
        return normalized(steps)
    }

    public static func encode(_ steps: [ActualStep], calendar: Calendar = .app) -> String {
        normalized(steps).map { step in
            let day = calendar.dateComponents([.year, .month, .day], from: step.date)
            let value = step.monthly.map { String($0.minorUnits) } ?? followsPlan
            return String(format: "%04d-%02d-%02d=", day.year ?? 0, day.month ?? 0, day.day ?? 0) + value
        }
        .joined(separator: ";")
    }

    /// 날짜 순으로 세우고 군더더기를 뺀다 — 같은 날 두 줄이면 뒤의 것, 맨 앞의 `계획대로`(적지 않은 것과 같다),
    /// 앞줄과 같은 금액의 줄.
    public static func normalized(_ steps: [ActualStep]) -> [ActualStep] {
        var byDate: [ActualStep] = []
        for step in steps.enumerated().sorted(by: { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) })
            .map(\.element) {
            if let last = byDate.last, last.date == step.date {
                byDate[byDate.count - 1] = step
            } else {
                byDate.append(step)
            }
        }
        var result: [ActualStep] = []
        for step in byDate {
            if let last = result.last {
                if last.monthly == step.monthly { continue }
            } else if step.monthly == nil {
                continue
            }
            result.append(step)
        }
        return result
    }

    /// 그날부터의 금액을 적는다(같은 날 줄이 있으면 덮어쓴다). `monthly` 가 nil 이면 그날부터 다시 계획대로.
    public static func setting(_ steps: [ActualStep], monthly: Money?, from date: Date,
                               calendar: Calendar = .app) -> [ActualStep] {
        normalized(steps + [ActualStep(date: calendar.startOfDay(for: date), monthly: monthly)])
    }

    /// 그 날짜의 줄을 지운다.
    public static func removing(_ steps: [ActualStep], at date: Date) -> [ActualStep] {
        normalized(steps.filter { $0.date != date })
    }
}

/// **계획 금액과 실제 넣는 금액을 함께 읽는 자리** (292번).
///
/// 넣은 돈 어림은 예전에 **오늘의** `매월 적립` 하나를 지난 기간 전체에 깔았다. 그래서 금액을 올리면 지난 회고의
/// 넣은 돈 · 자란 돈이 함께 움직였고, 계획과 다르게 넣은 달도 계획대로 넣은 것으로 셌다. 여기서는 기간을 금액이
/// 바뀐 날로 잘라 **그때의 금액**으로 센다.
public struct ContributionSchedule: Sendable, Hashable {
    /// 계획의 `매월 적립` 을 고친 날들 — 첫 줄은 "처음부터 이 금액" 이라는 뜻이다(`ContributionSteps`).
    public let plan: [ContributionStep]
    /// 실제 넣는 금액 — 적지 않았으면 비어 있고, 그러면 늘 계획대로다.
    public let actual: [ActualStep]
    /// 계획 이력이 비었을 때 쓰는 금액 — 지금의 계획 금액.
    public let fallback: Money

    public init(plan: [ContributionStep] = [], actual: [ActualStep] = [], fallback: Money) {
        self.plan = plan.sorted { $0.date < $1.date }
        self.actual = ActualSteps.normalized(actual)
        self.fallback = fallback
    }

    /// 묻기까지의 달 수 — 이만큼 이어서 계획과 다르게 넣으면 "계획대로 넣을지 · 계획을 고칠지" 를 한 번 묻는다.
    public static let reviewAfterMonths = 6

    // MARK: - 그날의 금액

    /// 그날의 **계획** 금액. 첫 줄보다 앞이면 첫 줄의 금액이다("처음부터").
    public func planned(on date: Date) -> Money {
        if let step = plan.last(where: { $0.date <= date }) { return step.monthly }
        return plan.first?.monthly ?? fallback
    }

    /// 그날 **실제로 넣는** 금액 — 적은 줄이 없거나 `계획대로` 면 계획 금액.
    public func paid(on date: Date) -> Money {
        if let step = actual.last(where: { $0.date <= date }), let monthly = step.monthly { return monthly }
        return planned(on: date)
    }

    // MARK: - 기간의 합

    /// `start` 에서 `end` 까지 **실제로 넣은 것으로 어림한** 금액 — 구간마다 `그때의 금액 × 날수 ÷ 30.4375`.
    /// 금액이 바뀌지 않는 기간이면 예전 셈(`월 적립 × 날수 ÷ 30.4375`)과 같은 값이다.
    public func contributed(from start: Date, to end: Date, calendar: Calendar = .app) -> Money {
        total(from: start, to: end, calendar: calendar) { paid(on: $0) }
    }

    /// 같은 기간에 **계획대로였다면** 넣었을 금액.
    public func plannedContribution(from start: Date, to end: Date, calendar: Calendar = .app) -> Money {
        total(from: start, to: end, calendar: calendar) { planned(on: $0) }
    }

    /// **덜 넣은 몫** — 실제 − 계획. 덜 넣었으면 음수, 더 넣었으면 양수.
    public func shortfall(from start: Date, to end: Date, calendar: Calendar = .app) -> Money {
        contributed(from: start, to: end, calendar: calendar)
            - plannedContribution(from: start, to: end, calendar: calendar)
    }

    private func total(from start: Date, to end: Date, calendar: Calendar,
                       rate: (Date) -> Money) -> Money {
        let days = max(calendar.dateComponents([.day], from: start, to: end).day ?? 0, 0)
        guard days > 0 else { return .zero(fallback.currency) }
        // 금액이 바뀌는 날들을 기간 안의 날 번호로 — 구간의 날수를 더하면 꼭 전체 날수가 되게 한다.
        var cuts: [(offset: Int, date: Date)] = [(0, start)]
        for date in Set(plan.map(\.date) + actual.map(\.date)).sorted() where date > start && date < end {
            let offset = min(max(calendar.dateComponents([.day], from: start, to: date).day ?? 0, 0), days)
            if offset > (cuts.last?.offset ?? 0) { cuts.append((offset, date)) }
        }
        var sum = Money.zero(fallback.currency)
        for (index, cut) in cuts.enumerated() {
            let next = index + 1 < cuts.count ? cuts[index + 1].offset : days
            let span = next - cut.offset
            guard span > 0 else { continue }
            sum = sum + rate(cut.date).scaled(by: Decimal(span) / ChangeAttribution.daysPerMonth)
        }
        return sum
    }

    // MARK: - 계획을 따라가고 있나

    /// 지금 계획과 다르게 넣고 있는 상태.
    public struct Deviation: Sendable, Hashable {
        public let planned: Money
        public let paid: Money
        /// 어긋나기 시작한 날.
        public let since: Date
        /// 그날부터 꽉 찬 달 수.
        public let months: Int

        /// 실제 − 계획. 덜 넣는 중이면 음수.
        public var delta: Money { paid - planned }
        public var isUnder: Bool { delta.minorUnits < 0 }
        /// 오래 어긋났나 — 이때 계획대로 넣을지 · 계획을 고칠지 묻는다.
        public var needsReview: Bool { months >= ContributionSchedule.reviewAfterMonths }
    }

    /// 오늘 실제 넣는 금액이 계획과 다르면 그 차이와 언제부터인지. 같으면 nil.
    public func deviation(asOf today: Date, calendar: Calendar = .app) -> Deviation? {
        let plannedNow = planned(on: today)
        let paidNow = paid(on: today)
        guard plannedNow != paidNow else { return nil }
        // 오늘에서 거꾸로 — 금액이 바뀐 날마다 그날에도 어긋나 있었는지 본다.
        var since = today
        for date in Set(plan.map(\.date) + actual.map(\.date)).filter({ $0 <= today }).sorted().reversed() {
            guard planned(on: date) != paid(on: date) else { break }
            since = date
        }
        let months = max(calendar.dateComponents([.month], from: since, to: today).month ?? 0, 0)
        return Deviation(planned: plannedNow, paid: paidNow, since: since, months: months)
    }
}
