import Foundation

/// **적립 금액을 고친 날과 그때의 월 적립** (288번).
///
/// 계획선은 계획을 세운 뒤 첫 기록에서 출발해 `매월 적립` 을 넣으며 굴러간다. 예전에는 그 금액을 **지금 값 하나**로만
/// 알아서, 적립을 올리면 계획선이 "첫 주부터 올린 금액을 넣어 온 것" 으로 통째로 다시 그려졌다 — 올린 날 이전의
/// 계획선까지 올라가, 올릴수록 계획보다 뒤처져 보였다. 고친 날을 함께 적어 두면 계획선은 **그날부터** 새 금액을 쓴다.
public struct ContributionStep: Sendable, Hashable {
    /// 고친 날 (그날 0시).
    public var date: Date
    /// 그날부터의 월 적립 — 가족 합계(회사 매칭 포함).
    public var monthly: Money

    public init(date: Date, monthly: Money) {
        self.date = date
        self.monthly = monthly
    }
}

public enum ContributionSteps {

    // MARK: - 저장 꼴

    /// `2026-09-19=4120000;2027-01-05=4240000` — 날짜=원, `;` 로 잇는다. 읽을 수 없는 토막은 건너뛴다.
    /// 날짜 순으로 돌려준다.
    public static func parse(_ raw: String, calendar: Calendar = .app) -> [ContributionStep] {
        var steps: [ContributionStep] = []
        for token in raw.split(separator: ";") {
            let sides = token.split(separator: "=")
            guard sides.count == 2, let amount = Int(sides[1]), amount >= 0 else { continue }
            let parts = sides[0].split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                  let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            else { continue }
            steps.append(ContributionStep(date: calendar.startOfDay(for: date),
                                          monthly: Money(minorUnits: amount, currency: .krw)))
        }
        return steps.sorted { $0.date < $1.date }
    }

    public static func encode(_ steps: [ContributionStep], calendar: Calendar = .app) -> String {
        steps.sorted { $0.date < $1.date }.map { step in
            let day = calendar.dateComponents([.year, .month, .day], from: step.date)
            return String(format: "%04d-%02d-%02d=%d", day.year ?? 0, day.month ?? 0, day.day ?? 0,
                          step.monthly.minorUnits)
        }
        .joined(separator: ";")
    }

    // MARK: - 적기

    /// **지금 금액을 이력에 맞춘다.** 달라진 것이 없으면 그대로 돌려준다.
    ///
    /// - 이력이 비었으면 `baseline` 날짜로 첫 줄을 적는다 — "이 금액은 처음부터" 라는 뜻이다. 그래서 이 칸이 없던
    ///   자료는 올린 날에도 계획선이 한 칸도 안 움직인다.
    /// - 마지막 줄과 금액이 같으면 아무것도 안 한다.
    /// - 마지막 줄이 오늘(또는 그 뒤) 것이면 덮어쓴다 — 하루에 여러 번 고쳐도 한 줄이다. 덮어썼더니 그 앞 줄과
    ///   같아졌으면 지운다(올렸다 도로 내린 날).
    /// - 아니면 오늘 날짜로 한 줄 더한다.
    public static func recording(_ steps: [ContributionStep], monthly: Money, on today: Date,
                                 baseline: Date, calendar: Calendar = .app) -> [ContributionStep] {
        var result = steps.sorted { $0.date < $1.date }
        let day = calendar.startOfDay(for: today)
        guard let last = result.last else {
            return [ContributionStep(date: min(calendar.startOfDay(for: baseline), day), monthly: monthly)]
        }
        if last.monthly == monthly { return result }
        if last.date >= day {
            result[result.count - 1].monthly = monthly
            if result.count >= 2, result[result.count - 2].monthly == monthly { result.removeLast() }
            return result
        }
        result.append(ContributionStep(date: day, monthly: monthly))
        return result
    }

    // MARK: - 계획선이 읽는 꼴

    /// 출발일에서 본 **출발 금액**과 **그 뒤에 고친 날들.**
    ///
    /// 출발일까지의 마지막 줄이 출발 금액이다. 그런 줄이 없으면(이력의 첫 줄이 출발일보다 뒤) 첫 줄을 출발 금액으로
    /// 쓴다 — 첫 줄은 "처음부터 이 금액" 이라는 뜻이라 고친 날로 세지 않는다. 이력이 비었으면 `fallback`.
    public static func schedule(_ steps: [ContributionStep], from start: Date, fallback: Money,
                                calendar: Calendar = .app) -> (initial: Money, later: [ContributionStep]) {
        let sorted = steps.sorted { $0.date < $1.date }
        let origin = calendar.startOfDay(for: start)
        if let index = sorted.lastIndex(where: { $0.date <= origin }) {
            return (sorted[index].monthly, Array(sorted[(index + 1)...]))
        }
        guard let first = sorted.first else { return (fallback, []) }
        return (first.monthly, Array(sorted.dropFirst()))
    }
}
