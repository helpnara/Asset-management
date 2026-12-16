import Foundation
import CoreData

/// 무엇이 언제 바뀌었는지 남긴다 (docs/08-feedback.md 29번).
///
/// `ChangeLog` 모델은 2차부터 있었는데 **쓰는 곳이 하나도 없어서 늘 비어 있었다.**
/// "공유가 없어도 쓸모가 있다 — 지난주에 내가 무엇을 고쳤는지 돌아볼 수 있다" 고
/// 주석에 적어 놓고 그 쓸모를 안 만든 것이다. 4차(가족 공유)를 기다릴 이유가
/// 없다 — 지금부터 쌓아야 그때 볼 이력이 있다.
///
/// **전부 기록하지 않는다.** 주간 점검 · 구성 변경(계좌·종목·구성원 추가와 삭제) ·
/// 계획 값 변경 셋만 남긴다. 모든 편집을 남기면 금세 쓸모없이 길어지고,
/// 정작 "무엇이 달라졌나" 를 못 찾는다.
@MainActor
enum ChangeLogger {

    /// 남겨 두는 최대 줄 수. 주간 점검이 한 주에 한 줄이라도 몇 해면 쌓인다.
    /// 넘치면 오래된 것부터 지운다 — 이력이 저장 공간을 갉아먹으면 안 된다.
    private static let limit = 500

    /// 누가 고쳤나 — 이 기기에서 정한 이름 (`ActorName`, 74번). 예전의
    /// `UIDevice.current.name` 은 iOS 16 부터 그냥 "iPhone" 이라 쓸모가 없었다.
    static var actor: String { ActorName.current }

    static func record(_ kind: ChangeKind, subject: String, summary: String,
                       in context: NSManagedObjectContext) {
        guard !subject.isEmpty || !summary.isEmpty else { return }
        _ = ChangeLog(context: context, kind: kind, subject: subject, summary: summary, actor: actor)
        prune(context)
    }

    /// 계좌·종목·구성원이 늘거나 줄었을 때.
    static func structureChanged(_ what: String, _ how: String, in context: NSManagedObjectContext) {
        record(.structure, subject: what, summary: how, in: context)
    }

    /// 계획 값 변경. **한 줄로 뭉친다.**
    ///
    /// 금액 칸은 글자 하나를 칠 때마다 값이 달라지므로 그대로 남기면 `410만`
    /// 하나 고치는 데 이력이 일곱 줄 생긴다. 몇 분 안의 계획 변경은 **같은
    /// 한 줄에 항목만 더한다** — 사람이 느끼기에도 그게 한 번의 편집이다.
    static func planChanged(labels: [String], in context: NSManagedObjectContext) {
        guard !labels.isEmpty else { return }
        let recent = context.all(
            ChangeLog.self,
            sortedBy: [NSSortDescriptor(key: "at", ascending: false)],
            predicate: NSPredicate(format: "kindRaw == %@", "planValue"),
            limit: 1
        ).first
        if let recent, Date.now.timeIntervalSince(recent.at) < mergeWindow {
            var names = Self.names(of: recent.summary)
            // 이름을 통째로 견준다 (283번) — 예전에는 ` · ` 로 쪼갠 조각과 견줘서, 이름 안에 ` · ` 가 있는
            // `연 취미 · 여행` 은 3분 안에 다시 고칠 때마다 같은 줄에 또 적혔다.
            for label in labels where !Self.lists(label, in: names) {
                names += (names.isEmpty ? "" : " · ") + label
            }
            recent.summary = Self.changedPrefix + names
            recent.at = .now
            return
        }
        record(.planValue, subject: "계획",
               summary: Self.changedPrefix + labels.joined(separator: " · "),
               in: context)
    }

    /// **조사를 쓰지 않는다** (152번 1-4). `월 적립 · 연 기대수익률 을(를)
    /// 고쳤습니다` 는 앞말에 따라 조사가 갈려 `을(를)` 로 적을 수밖에 없었고,
    /// 그 괄호가 기계가 적은 티를 냈다. 항목을 뒤로 빼면 조사가 필요 없다.
    static let changedPrefix = "고친 것 — "

    /// 이력 한 줄에서 항목 이름들만 — `고친 것 — 월 적립 · 연 기대수익률` → `월 적립 · 연 기대수익률`.
    /// 옛 판이 적어 둔 줄(`… 을(를) 고쳤습니다`, 152번 1-4 이전 꼴)도 같은 꼴로 읽는다.
    static func names(of summary: String) -> String {
        summary
            .replacingOccurrences(of: changedPrefix, with: "")
            .replacingOccurrences(of: " 을(를) 고쳤습니다", with: "")
    }

    /// **그 이름이 이 줄에 적혀 있나** — ` · ` 로 이어진 항목 가운데 하나와 통째로 같을 때만.
    /// `목표 금액` 은 `목표 금액 자동 계산` 에 걸리지 않고, 이름 안에 ` · ` 가 있는 `연 취미 · 여행` 도 찾는다.
    /// 결산의 `매월 적립을 이번 창에서 고쳤나`(283번)도 이것으로 읽는다.
    static func lists(_ label: String, in names: String) -> Bool {
        (" · " + names + " · ").contains(" · " + label + " · ")
    }

    /// 이 시간 안의 계획 변경은 한 번으로 본다.
    private static let mergeWindow: TimeInterval = 180

    private static func prune(_ context: NSManagedObjectContext) {
        let logs = context.all(ChangeLog.self,
                               sortedBy: [NSSortDescriptor(key: "at", ascending: false)],
                               limit: limit * 2)
        guard logs.count > limit else { return }
        for log in logs.dropFirst(limit) { context.delete(log) }
    }
}
