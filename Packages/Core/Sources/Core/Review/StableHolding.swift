import Foundation

/// **오래 안 바뀐 매주 종목** (237번 — 17 F 의 B, 12-04 사용자가 고름).
///
/// 예금 · 보험 · 연금처럼 10주 내내 같은 값인 종목을 매주 묻는 것은 손만 간다. 입력 주기 칸
/// (`매주` / `월 1회` / `고정`)은 이미 있다 — 알아채 주기만 한다. 바꾸는 것은 사람이다.
public enum StableHolding {
    /// 이만큼 연달아 같으면 묻는다.
    public static let weeks = 10

    /// 끝(가장 최근 주)에서부터 몇 주째 같은 값인가. `values` 는 **오래된 주가 앞**.
    public static func unchangedWeeks(_ values: [Int]) -> Int {
        guard let last = values.last else { return 0 }
        return values.reversed().prefix { $0 == last }.count
    }

    /// 최근 `weeks` 주가 모두 같고, 지금 값도 그대로인가. 기록이 `weeks` 주보다 적으면 묻지 않는다.
    public static func suggestsMonthly(_ values: [Int], current: Int) -> Bool {
        values.count >= weeks && values.last == current && unchangedWeeks(values) >= weeks
    }
}
