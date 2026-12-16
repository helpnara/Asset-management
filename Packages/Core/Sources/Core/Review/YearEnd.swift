import Foundation

/// **기간의 증감을 재는 두 끝** (docs/08-feedback.md 283번).
///
/// 회고는 "기간 앞의 마지막 기록 → 기간 안의 마지막 기록" 으로 증감을 잰다. 그런데 **앱을 쓰기 시작한 달 · 해**에는
/// 앞 기록이 없어서, 석 달을 적었어도 연간 회고가 `증감을 낼 수 없습니다` 였다(2026년이 우리 가족의 첫 해다).
/// 앞 기록이 없으면 **기간 안의 첫 기록**에서 잰다 — 둘 이상 적혔을 때만. 하나뿐이면 견줄 것이 없다.
///
/// 회고 요약(`Retrospective.summarize`)과 달 막대(`PeriodBars.months`)가 **같은 규칙**을 쓴다 —
/// 그래야 열두 달 막대의 증감을 더한 값이 그해의 증감과 같다.
public enum PeriodEnds {

    public struct Ends<Item> {
        /// 견줄 기준 — 기간 앞의 마지막 기록. 없으면 기간 안의 첫 기록(둘 이상 적혔을 때).
        public let base: Item?
        /// 기간 안의 마지막 기록.
        public let last: Item?
        /// 기준이 **기간 안의 첫 기록**인가 — 그러면 증감은 "첫 기록부터" 다.
        public let startsInside: Bool
    }

    /// `start ..< end` 의 두 끝. `items` 는 순서가 섞여 있어도 된다.
    public static func find<Item>(in items: [Item], from start: Date, to end: Date,
                                  date: (Item) -> Date) -> Ends<Item> {
        let sorted = items.sorted { date($0) < date($1) }
        let inside = sorted.filter { date($0) >= start && date($0) < end }
        if let before = sorted.last(where: { date($0) < start }) {
            return Ends(base: before, last: inside.last, startsInside: false)
        }
        guard inside.count >= 2, let first = inside.first else {
            return Ends(base: nil, last: inside.last, startsInside: false)
        }
        return Ends(base: first, last: inside.last, startsInside: true)
    }
}

/// **한 해 결산 · 새해 계획** 의 셈 (docs/08-feedback.md 283번 · docs/17 K4).
///
/// 화면(`YearEndView`)이 그리는 것 가운데 날짜와 금액이 걸린 판정만 여기 둔다 — 시뮬레이터 없이 시험된다.
public enum YearEnd {

    /// 기준일(토요일)이 속한 해. `days` 를 더한 날의 해도 잰다.
    ///
    /// **기기 시간대가 달라도 같은 토요일이면 같은 답**이어야 한다(194번 D3). 기준일은 적은 기기의 토요일 자정이라,
    /// 다른 시간대의 기기에서 그대로 읽으면 금요일 오후가 된다 — 1월 1일이 토요일인 해(2028년)에는 해가 갈린다.
    /// 그래서 `ReviewWeek.dayKey` 의 날 번호로 읽는다.
    static func year(ofAnchor anchor: Date, addingDays days: Int = 0) -> Int {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? utc.timeZone
        let day = Date(timeIntervalSince1970: Double(ReviewWeek.dayKey(anchor) + days) * 86_400)
        return utc.component(.year, from: day)
    }

    /// **그해의 마지막 점검 주인가.** 기록은 주(토요일 기준일)마다 하나라, 다음 주 기준일이 새해면 이 주가 마지막이다.
    /// 2026년은 12월 26일(토)의 주다 — 그 주는 1월 1일(금)까지다.
    public static func isClosingWeek(_ anchor: Date) -> Bool {
        year(ofAnchor: anchor, addingDays: 7) != year(ofAnchor: anchor)
    }

    /// 기준일이 그해의 마지막 주면 그해, 아니면 nil.
    public static func closedYear(byWeek anchor: Date) -> Int? {
        isClosingWeek(anchor) ? year(ofAnchor: anchor) : nil
    }

    /// **지금 닫을 해** — 결산을 `지금 할 일` 에 올리는 때(12-16 사용자가 고른 권장안).
    ///
    /// - 12월: 그해의 마지막 점검을 끝낸 뒤부터 그해.
    /// - 1월 1일 ~ 31일: 지난해. 마지막 점검을 걸렀어도 해는 넘어갔다.
    /// - 그 밖의 달: 없다.
    ///
    /// `now` 는 보는 사람의 달력으로 읽는다 — 그 사람의 1월이 1월이다.
    public static func closingYear(asOf now: Date, completedAnchors: [Date],
                                   calendar: Calendar = .app) -> Int? {
        let year = calendar.component(.year, from: now)
        switch calendar.component(.month, from: now) {
        case 1:
            return year - 1
        case 12:
            return completedAnchors.contains { closedYear(byWeek: $0) == year } ? year : nil
        default:
            return nil
        }
    }

    /// **새해 월 적립** — 지금 값에 계획의 `적립액 연 증가율` 을 한 번 곱해 **만원 단위**로 맞춘 값.
    ///
    /// 계획선은 월 적립이 해마다 이만큼 는다고 가정하고 굴러간다. 실제 적립을 그대로 두면 해가 갈수록 계획선에서
    /// 멀어지는데, 그것을 알려 주는 자리가 없었다. 올릴 것이 없으면 nil — 증가율이 0 이거나, 적립이 없거나,
    /// 만원 단위로 맞췄더니 지금과 같을 때.
    ///
    /// 만원은 원화 기준이다(최소 단위 1원 × 10,000) — 이 앱의 금액은 모두 원화다.
    public static func raisedContribution(_ monthly: Money, growth: Ratio) -> Money? {
        guard monthly.minorUnits > 0, growth.basisPoints > 0 else { return nil }
        let unit = 10_000
        let grown = Decimal(monthly.minorUnits) * (1 + growth.fraction) / Decimal(unit)
        // 금액 칸의 한도 안에서만 — 넘치는 값으로 죽지 않는다.
        guard grown < Decimal(Int.max / unit) else { return nil }
        let raised = Decimals.roundedInt(grown, rounding: .bankers) * unit
        return raised > monthly.minorUnits ? Money(minorUnits: raised, currency: monthly.currency) : nil
    }

    /// **가장 많이 자란 달 · 가장 많이 줄어든 달** — 달 막대의 `자란 돈`(증감 − 넣은 돈)으로 고른다.
    ///
    /// 자란 달이 없으면 `best` 가, 줄어든 달이 없으면 `worst` 가 없다. 값이 같으면 앞선 달이다.
    /// 잴 수 있는 달이 하나뿐이면 견줄 것이 없어 둘 다 없다.
    public static func extremes(of bars: [MonthBar]) -> (best: MonthBar?, worst: MonthBar?) {
        let measured = bars.filter { $0.attribution != nil }.sorted { $0.monthStart < $1.monthStart }
        guard measured.count >= 2 else { return (nil, nil) }
        var best: MonthBar?
        var worst: MonthBar?
        for bar in measured {
            let gained = bar.attribution?.gained.minorUnits ?? 0
            if gained > 0, gained > (best?.attribution?.gained.minorUnits ?? 0) { best = bar }
            if gained < 0, gained < (worst?.attribution?.gained.minorUnits ?? 0) { worst = bar }
        }
        return (best, worst)
    }
}
