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

/// **회고 한 줄 — 원칙대로 했나** (256번 B, 2026-12-06 사용자).
///
/// 월간 · 연간 회고는 숫자(넣은 돈 · 자란 돈 · 점검 주수)만 보여 줬다. 강의(장사건물주 강호동,
/// "씨앗을 파헤치지 말고 해야 할 일을 하며 기다린다")가 짚은 대로, 투자자가 할 일은
/// **원칙대로 했는지 돌아보고 안 된 것을 고치는 것**이다. 그 답을 적을 자리가 없어 이 그릇을 만들었다.
///
/// 기간(월 · 해) 하나에 가구가 **한 줄**을 함께 쓴다 — 가족 회고라서. 마지막에 고친 사람이
/// `actor` 에 남는다. 같은 기간에 두 기기가 동시에 처음 적으면 줄이 둘 생길 수 있어
/// 읽는 쪽(`RetroNote.find`)이 가장 최근 것을 고른다.
@objc(RetroNote)
class RetroNote: NSManagedObject, Identifiable {

    override func awakeFromInsert() {
        super.awakeFromInsert()
        id = UUID()
        updatedAt = Date.now
    }
}
