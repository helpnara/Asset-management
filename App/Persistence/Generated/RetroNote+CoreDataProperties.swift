// **이 파일은 이제 손으로 고친다.** 예전에는 생성물이었다.
//
// 4차 1b-2 로 `@Model` 이 사라지면서 원본이 `App/SlowRich.xcdatamodeld` 가
// 됐다. 그런데 모델 파일에는 주석 칸이 없다 — 아래 `///` 들은 "왜 이 칸이
// 있나" 를 적어 둔 이 저장소의 자산인데, 모델에서 다시 뽑으면 **전부
// 날아간다.** 그래서 `generate-managed-classes.py` 는 더 돌리지 않는다
// (돌리면 스스로 막는다).
//
// 칸을 더할 때는 **셋을 함께** 고친다:
//   App/SlowRich.xcdatamodeld · 이 파일 · Tools/cloudkit/slowrich.ckdb
// CI 가 서로 대조하므로 하나만 고치면 빌드가 막힌다.

import CoreData
import Foundation


extension RetroNote {

    @nonobjc class func fetchRequest() -> NSFetchRequest<RetroNote> {
        NSFetchRequest<RetroNote>(entityName: "RetroNote")
    }

    @NSManaged var id: UUID

    /// `Retrospective.Scope.rawValue` — 월간 / 연간.
    @NSManaged var scopeRaw: String

    /// 그 기간의 첫날 (`Retrospective.Period.start`). 기간을 이 둘로 찾는다.
    @NSManaged var periodStart: Date

    /// 0 아직 · 1 지켰다 · 2 일부 · 3 못 지켰다 (`RetroNote.Kept`).
    @NSManaged var keptRaw: Int

    /// 안 된 것 · 왜 · 다음엔. 비어 있어도 된다.
    @NSManaged var body: String

    /// 마지막에 고친 사람 (`ActorName`).
    @NSManaged var actor: String

    @NSManaged var updatedAt: Date

    /// 공유의 뿌리 (docs/09-family-sharing.md 2단계). 옵셔널인 것은 CloudKit 제약이다.
    @NSManaged var household: Household?

}
