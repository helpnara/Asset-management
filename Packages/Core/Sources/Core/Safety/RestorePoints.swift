import Foundation

/// **저절로 남는 되돌리기 지점** — 무엇을 남기고 무엇을 지우나 (284번 · K18).
///
/// 파일을 쓰고 읽는 일은 앱이 한다(`RestorePointStore`). 여기는 그 규칙만 든다 — 이름 짓기와 솎아 내기.
///
/// - **점검 지점**: 주간 점검을 끝낼 때 한 벌. **한 주에 하나**다 — 같은 주를 다시 열어 끝내면 그 주의 것을
///   갈아 끼운다(주간 기록이 그 주의 마지막 값을 드는 것과 같다). 최근 여덟 주를 둔다.
/// - **되돌리기 직전 지점**: 백업 파일이나 지점으로 되돌리기 바로 앞의 상태. 잘못 되돌렸을 때 돌아올 자리다.
///   최근 두 벌을 둔다.
public enum RestorePoints {

    public enum Kind: String, Sendable, Hashable {
        case weekly
        case beforeRestore
    }

    public struct Entry: Sendable, Hashable {
        /// 파일 이름 (확장자 포함).
        public let name: String
        public let kind: Kind
        /// 점검 지점이면 그 점검 주의 기준일 `yyyy-MM-dd`, 되돌리기 직전 지점이면 만든 때 `yyyyMMdd-HHmmss`.
        /// 둘 다 글자 순서가 곧 시간 순서다.
        public let stamp: String

        public init(name: String, kind: Kind, stamp: String) {
            self.name = name
            self.kind = kind
            self.stamp = stamp
        }
    }

    public static let weeklyLimit = 8
    public static let beforeRestoreLimit = 2

    static let weeklyPrefix = "weekly-"
    static let beforeRestorePrefix = "before-restore-"
    static let suffix = ".json"

    /// `weekly-2026-12-19.json` · `before-restore-20261219-153012.json`
    public static func fileName(kind: Kind, stamp: String) -> String {
        (kind == .weekly ? weeklyPrefix : beforeRestorePrefix) + stamp + suffix
    }

    /// 폴더에서 읽은 이름을 지점으로. 이 규칙으로 지은 이름이 아니면 `nil` — 모르는 파일은 건드리지 않는다.
    public static func entry(named name: String) -> Entry? {
        guard name.hasSuffix(suffix) else { return nil }
        let body = String(name.dropLast(suffix.count))
        if body.hasPrefix(weeklyPrefix) {
            let stamp = String(body.dropFirst(weeklyPrefix.count))
            return isStamp(stamp, lengths: [4, 2, 2]) ? Entry(name: name, kind: .weekly, stamp: stamp) : nil
        }
        if body.hasPrefix(beforeRestorePrefix) {
            let stamp = String(body.dropFirst(beforeRestorePrefix.count))
            return isStamp(stamp, lengths: [8, 6]) ? Entry(name: name, kind: .beforeRestore, stamp: stamp) : nil
        }
        return nil
    }

    /// `-` 로 나눈 조각이 전부 숫자이고 길이가 맞는가.
    private static func isStamp(_ stamp: String, lengths: [Int]) -> Bool {
        let parts = stamp.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == lengths.count else { return false }
        return zip(parts, lengths).allSatisfy { part, length in
            part.count == length && part.allSatisfy { $0.isASCII && $0.isNumber }
        }
    }

    /// 새것부터 — 화면이 그리는 순서.
    public static func newestFirst(_ entries: [Entry]) -> [Entry] {
        entries.sorted { ($0.stamp, $0.name) > ($1.stamp, $1.name) }
    }

    /// **지울 것.** 종류마다 새것부터 세어 한도를 넘은 것들이다.
    public static func expired(_ entries: [Entry]) -> [Entry] {
        func overflow(_ kind: Kind, limit: Int) -> [Entry] {
            Array(newestFirst(entries.filter { $0.kind == kind }).dropFirst(limit))
        }
        return overflow(.weekly, limit: weeklyLimit) + overflow(.beforeRestore, limit: beforeRestoreLimit)
    }
}
