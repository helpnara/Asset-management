import Foundation

/// **시간 축에 세울 눈금 고르기** (docs/08-feedback.md 290번).
///
/// 2026-12-26 사용자: *"순자산 궤적을 보면 연도 축에 처음과 끝뿐이라 중간에 년도가 더 세분화되어 나왔으면 좋겠어.
/// 1년 보기 모드라면 월까지 표기되면 좋을 것 같고."*
///
/// 예전 규칙은 화면 안에 있었고 기간(해 수)만 보고 간격을 골랐다 — 9년짜리 기간은 5년 간격이 되고,
/// 안쪽 눈금 둘(2025 · 2030)이 "양 끝에서 반 칸 안" 이라 다 빠져 양 끝 해만 남았다. 시험이 없어 아무도 몰랐다.
///
/// 이제는 **그림의 폭과 글씨의 폭**으로 고른다. 한 칸이 글씨 하나와 틈보다 넓어지는 가장 촘촘한 간격을 쓰고,
/// 양 끝 글씨와 포개지는 눈금만 뺀다. 그래서 넓은 화면 · 좁혀 본 구간에서는 저절로 촘촘해지고,
/// 큰 글씨 설정에서는 저절로 성겨진다. 셈만 여기 두어 원격 세션에서도 시험으로 누른다.
public enum TimeAxisTicks {

    /// 눈금 하나. 글씨를 어느 쪽으로 붙일지는 `kind` 로 정한다.
    public struct Tick: Equatable, Sendable {
        public enum Kind: Sendable {
            /// 첫 점 — 글씨를 오른쪽으로 뻗는다(그림 왼쪽 끝에 붙어 있다).
            case start
            /// 딱 떨어지는 해 · 달 — 글씨를 가운데에 단다.
            case inner
            /// 끝 점 — 글씨를 왼쪽으로 뻗는다.
            case end
        }

        public let date: Date
        public let kind: Kind

        public init(date: Date, kind: Kind) {
            self.date = date
            self.kind = kind
        }
    }

    /// **간격 고르기.** `candidates`(오름차순) 가운데 한 칸의 폭이 `minSpacing` 포인트 이상이 되는 가장 작은 것.
    /// 어느 것도 안 되면 가장 큰 것.
    ///
    /// - Parameters:
    ///   - units: 보이는 기간의 길이 — 해 눈금이면 해 수, 달 눈금이면 달 수.
    ///   - width: 그림 안쪽의 폭(포인트).
    public static func stride(units: Double, width: Double, minSpacing: Double, candidates: [Int]) -> Int {
        guard let widest = candidates.last else { return 1 }
        guard units.isFinite, width.isFinite, minSpacing.isFinite, units > 0, width > 0 else { return widest }
        let perUnit = width / units
        return candidates.first { perUnit * Double($0) >= minSpacing } ?? widest
    }

    /// **달 눈금을 쓸 만큼 짧은 기간인가** — 두 해와 한 달 안. `1년` 보기(오늘 앞뒤 한 해)가 여기 든다.
    public static func prefersMonths(from first: Date, to last: Date) -> Bool {
        let seconds = last.timeIntervalSince(first)
        return seconds > 0 && seconds <= 761 * 86_400
    }

    /// **해 눈금.** 첫 점의 해를 늘 적고(`start`), 그 뒤로 `step` 해마다 딱 떨어지는 해의 1월 1일(`inner`),
    /// 그리고 끝 해를 적는다.
    ///
    /// - 끝 해가 `step` 에 딱 떨어지고 그 1월 1일이 끝에서 글씨 반 개보다 떨어져 있으면 **그 자리에** 적는다.
    ///   아니면 끝 점에 적는다(`end`). 끝 점에 늘 적으면 `2030 ········ 2031` 처럼 마지막 칸만 두 배로 벌어졌다.
    /// - 양 끝 글씨와 포개지는 안쪽 눈금은 뺀다 — 끝 글씨는 한쪽으로 뻗고 안쪽 글씨는 가운데에 달리므로
    ///   글씨 **하나 반**(`labelSpan × 1.5`)은 떨어져야 한다.
    ///
    /// - Parameter labelSpan: 글씨 하나의 폭을 시간으로 바꾼 값(초) — `글씨 폭 ÷ 그림 폭 × 기간`.
    public static func yearTicks(from first: Date, to last: Date, step: Int,
                                 labelSpan: TimeInterval, calendar: Calendar) -> [Tick] {
        guard first < last else { return [] }
        let step = max(1, step)
        let span = labelSpan.isFinite ? max(0, labelSpan) : 0
        let edgeGap = span * 1.5
        let firstYear = calendar.component(.year, from: first)
        let lastYear = calendar.component(.year, from: last)

        func newYear(_ year: Int) -> Date? {
            calendar.date(from: DateComponents(year: year, month: 1, day: 1))
        }

        // 끝 해를 제자리(1월 1일)에 적을 수 있나.
        var endYearTick: Date?
        if lastYear > firstYear, lastYear % step == 0, let date = newYear(lastYear),
           date.timeIntervalSince(first) >= edgeGap,
           last.timeIntervalSince(date) >= span * 0.6 {
            endYearTick = date
        }

        var ticks = [Tick(date: first, kind: .start)]
        var year = (firstYear / step + 1) * step
        while year < lastYear {
            if let date = newYear(year), date > first,
               date.timeIntervalSince(first) >= edgeGap,
               endYearTick != nil || last.timeIntervalSince(date) >= edgeGap {
                ticks.append(Tick(date: date, kind: .inner))
            }
            year += step
        }
        if let endYearTick {
            ticks.append(Tick(date: endYearTick, kind: .inner))
        } else if lastYear != firstYear {
            ticks.append(Tick(date: last, kind: .end))
        }
        return ticks
    }

    /// **달 눈금.** `step` 달마다 딱 떨어지는 달(1월 기준 — 3이면 1 · 4 · 7 · 10월)의 1일.
    /// 양 끝에서 `edgeGap` 초 안쪽은 뺀다 — 글씨가 그림 밖으로 반쯤 나간다. 양 끝 점에는 세우지 않는다:
    /// 구간 첫날과 바로 다음 달 1일이 붙어 글씨가 포갰다(215번, 11-08 CI 스크린샷 37).
    public static func monthTicks(from first: Date, to last: Date, step: Int,
                                  edgeGap: TimeInterval, calendar: Calendar) -> [Date] {
        guard first < last else { return [] }
        let step = max(1, step)
        let gap = edgeGap.isFinite ? max(0, edgeGap) : 0
        var ticks: [Date] = []
        guard var cursor = calendar.date(from: calendar.dateComponents([.year, .month], from: first)) else {
            return []
        }
        while cursor < last {
            let parts = calendar.dateComponents([.year, .month], from: cursor)
            let index = (parts.year ?? 0) * 12 + (parts.month ?? 1) - 1
            if index % step == 0, cursor > first,
               cursor.timeIntervalSince(first) >= gap, last.timeIntervalSince(cursor) >= gap {
                ticks.append(cursor)
            }
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor), next > cursor else { break }
            cursor = next
        }
        return ticks
    }
}
