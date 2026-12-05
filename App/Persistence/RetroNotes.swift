import CoreData
import Foundation

/// 회고 한 줄 — 원칙대로 했나 (256번 B). 쓰는 길은 `write(...)` 하나, 읽는 길은 `find(...)` 다.
extension RetroNote {

    /// 원칙대로 했나. 0 은 아직 안 고름.
    enum Kept: Int, CaseIterable, Identifiable, Sendable {
        case unset = 0
        case kept = 1
        case partly = 2
        case missed = 3

        var id: Int { rawValue }

        var label: String {
            switch self {
            case .unset: return "아직"
            case .kept: return "지켰다"
            case .partly: return "일부"
            case .missed: return "못 지켰다"
            }
        }

        /// 고르는 칸에 내는 셋 (`아직` 은 처음 상태라 고르지 않는다).
        static var choices: [Kept] { [.kept, .partly, .missed] }
    }

    var kept: Kept { Kept(rawValue: keptRaw) ?? .unset }

    /// 저장에 쓰는 기간 이름. 화면 글자(`월간`)는 바뀔 수 있어 따로 둔다.
    static func key(for scope: Retrospective.Scope) -> String {
        switch scope {
        case .month: return "month"
        case .year: return "year"
        }
    }

    /// 이 기간의 한 줄. 없으면 nil.
    ///
    /// **날짜는 하루 반 안쪽이면 같은 기간으로 본다.** 기간의 첫날은 기기 시간대로
    /// 잡히므로(`Calendar.app`), 시간대가 다른 기기가 적은 줄은 몇 시간 어긋날 수
    /// 있다. 달과 달 사이는 28일 넘게 떨어져 있어 헷갈릴 일이 없다.
    /// 두 기기가 같은 기간에 동시에 처음 적어 줄이 둘이면 **가장 최근에 고친 것**.
    static func find(_ period: Retrospective.Period, in notes: [RetroNote]) -> RetroNote? {
        let key = key(for: period.scope)
        return notes
            .filter { !$0.isDeleted && $0.scopeRaw == key
                && abs($0.periodStart.timeIntervalSince(period.start)) < 36 * 3600 }
            .max { ($0.updatedAt, $0.id.uuidString) < ($1.updatedAt, $1.id.uuidString) }
    }

    /// 이 기간의 한 줄을 고친다 — 없으면 만든다. 바뀐 것이 없으면 아무것도 안 한다
    /// (열어 보기만 했는데 `actor` 가 바뀌면 안 된다).
    @MainActor
    @discardableResult
    static func write(_ period: Retrospective.Period, kept: Kept? = nil, body: String? = nil,
                      existing: [RetroNote], in context: NSManagedObjectContext) -> RetroNote? {
        let note = find(period, in: existing)
        let newKept = kept ?? note?.kept ?? .unset
        let newBody = body ?? note?.body ?? ""
        if let note, note.kept == newKept, note.body == newBody { return note }
        if note == nil, newKept == .unset,
           newBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }

        let target = note ?? {
            let created = RetroNote(context: context)
            created.scopeRaw = key(for: period.scope)
            created.periodStart = period.start
            return created
        }()
        target.keptRaw = newKept.rawValue
        target.body = newBody
        target.actor = ActorName.current
        target.updatedAt = .now
        return target
    }

    /// `2026.12.06 · 아빠` — 마지막에 고친 때와 사람.
    var stamp: String {
        let day = DateText.full(updatedAt)
        return actor.isEmpty ? day : "\(day) · \(actor)"
    }
}
