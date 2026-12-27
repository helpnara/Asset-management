import Foundation
import Observation

/// 알림에서 앱으로 들어올 때 어느 화면을 열지 전달한다.
///
/// 알림 대리자는 SwiftUI 밖에 있어서 뷰 상태를 직접 못 만진다. 이 객체가 다리다.
@Observable
@MainActor
final class AppRoute {
    static let shared = AppRoute()

    /// 주간 점검 창. **현황판의 `지금 입력` 도 이것을 세운다** (199번 C4). 예전에는 현황판이 제 `@State` 로
    /// 띄워서, 아이패드를 돌려 탭 구조가 다시 만들어지면 그 값이 처음으로 돌아가 점검 창이 닫혔다.
    /// CI 스크린샷은 `-startReview` 로 바로 연다.
    var showReview = ProcessInfo.processInfo.arguments.contains("-startReview")
    /// 점검 한 번의 장부 (199번 A1 후속) — 점검 창이 닫힐 때 `RootView` 가 비운다.
    let reviewLedger = ReviewLedger()
    /// 자산 탭의 `이번 주 점검에서 고치기` 가 점검을 열며 건네는 종목 (145번). 점검은
    /// 이 줄을 큐에 넣고(월 1회라 이미 빠졌어도) 커서를 여기에 둔 뒤 비운다.
    var reviewFocusID: UUID?
    /// 현황판 빈 상태에서 "구성원 추가"를 누르면 자산 탭으로 보낸다.
    /// 탭 선택을 RootView 의 `@State` 로만 두면 다른 화면에서 바꿀 길이 없다.
    var selectedTab = RootView.initialTab
    /// 계획 탭 안에서 지금 보는 쪽 — `계획` 또는 `만약에` (281번). 여기 두는 까닭은 탭 선택과 같다:
    /// 밖에서(현황판 카드 · 알림) `계획` 쪽으로 돌려야 할 때가 있다.
    var planMode = PlanMode.initial
    /// 현황판의 `계획 다시 보기` · 시작하기의 `계획` · 결산의 계획 줄이 세운다 (288번) — 계획 탭에 올려 둔 화면(챙길 것 등)을
    /// 내리고 계획 맨 앞을 보여 준다. 탭만 바꾸면 전에 열어 둔 화면이 그대로 보였다.
    var wantsPlanRoot = false

    /// 계획 탭의 계획 화면 맨 앞으로 — `만약에` 를 보던 채였어도, 안쪽 화면을 열어 둔 채였어도.
    func openPlan() {
        planMode = .plan
        wantsPlanRoot = true
        selectedTab = RootView.Tab.plan
    }
    /// 현황판의 [구성원 추가하기] 는 탭만 바꾸는 게 아니라 편집 시트까지 연다.
    /// 탭으로 보내 놓고 다시 + 를 찾게 하면 "다음 한 걸음"이 두 걸음이 된다.
    var wantsNewMember = false
    /// 현황판의 진단 요약을 누르면 돌아보기 탭의 진단 화면까지 밀어 넣는다.
    var wantsDiagnostics = false
    /// 월간 회고 알림이나 현황판 카드를 누르면 돌아보기 탭의 첫 화면(회고)으로 간다 (86번 · 281번).
    var wantsRetrospective = false
    /// 회고 화면을 **지난달에서** 열라는 표시 (194번 D1). 알림 · 현황판 카드는 이름이
    /// "지난달 회고" 인데 화면은 141번 이후 이번 달에서 시작해서, 1일 아침에 누르면
    /// 기록 없는 새 달이 열렸다. 돌아보기 탭을 직접 열 때는 세우지 않는다 — 이번 달 그대로.
    var retrospectiveFromLastMonth = false
    /// 현황판의 오늘의 운용 원칙을 누르면 계획 탭의 원칙 목록까지 밀어 넣는다 (148번 · 281번).
    var wantsPrinciples = false
    /// 현황판의 챙길 것 줄 · 챙길 것 알림을 누르면 계획 탭의 챙길 것 목록까지 밀어 넣는다 (172 · 280 · 281번).
    var wantsTodos = false
    /// 현황판 `지금 할 일` 의 `계획보다 … 덜 넣는 중` 줄을 누르면 계획 탭의 `실제 넣는 금액` 까지 밀어 넣는다 (292번).
    var wantsActualContribution = false
    /// 현황판 `지금 할 일` 의 `이번 달 적립` · 점검 완료의 `다음에 볼 것` 을 누르면 자산 탭에서 이번 달 적립 시트까지 연다 (282번).
    /// CI 스크린샷은 `-startContribution` 으로 바로 연다.
    var wantsContribution = ProcessInfo.processInfo.arguments.contains("-startContribution")
    /// 점검 완료의 `비중이 어긋난 종목` 을 누르면 자산 탭을 `비중 어긋남` 보기로 좁혀 연다 (282번).
    /// 보기는 자산 탭이 제 `@AppStorage` 로 바꾼다 — 밖에서 저장값을 직접 쓰지 않는다.
    var wantsDriftFilter = false
    /// 회고 화면을 **이번 달로** 돌려 열라는 표시 (282번) — 점검 완료의 `n월 회고`. 돌아보기 탭이 지난달 · 연간을
    /// 보던 채였어도 이번 달이 열린다. `retrospectiveFromLastMonth` 의 짝이다.
    var retrospectiveFromThisMonth = false
    /// **점검 창이 다 내려간 뒤에 열 것** (282번). 점검 완료의 `다음에 볼 것` 이 **시트를 여는 곳**(이번 달 적립)으로 보낼 때
    /// 맡겨 둔다 — 내려가는 창 위로는 시트가 못 선다. `RootView` 가 창이 다 내려간 순간 `reviewDidClose()` 로 한 번 열고 비운다.
    var afterReview: AfterReview?

    struct AfterReview {
        enum Stop {
            case contribution
            /// 그해의 마지막 점검을 끝낸 자리에서 누른 `결산` (283번).
            case yearEnd(YearEndRoute)
        }
        let stop: Stop
        /// 맡긴 시각 — 오래된 것은 열지 않는다.
        let at: Date
    }

    /// 점검 창이 다 내려갔다. 맡아 둔 것이 있으면 연다 — 5초가 넘은 것은 버린다(창이 그 일로 닫힌 것이 아니다).
    func reviewDidClose() {
        guard let pending = afterReview else { return }
        afterReview = nil
        guard Date.now.timeIntervalSince(pending.at) < 5 else { return }
        switch pending.stop {
        case .contribution: wantsContribution = true
        case .yearEnd(let target): yearEnd = target
        }
    }
    /// **한 해 결산** 창 (283번 · K4). 현황판 `지금 할 일` · 점검 완료 · 회고의 결산 줄이 세우고 `RootView` 가 탭 바깥에서
    /// 띄운다 — 점검 창 · 궤적 크게 보기와 같은 까닭이다(탭 안의 `@State` 로 띄우면 아이패드를 돌릴 때 닫힌다, 199번 C4).
    var yearEnd: YearEndRoute?
    /// 순자산 궤적 **크게 보기** 창 (204번). 현황판 · 구성원 궤적의 돋보기가 세우고 `RootView` 가 탭 바깥에서
    /// 띄운다 — 탭 안의 `@State` 로 띄우면 아이패드를 돌릴 때 닫힌다(199번 C4). 크게 볼 일이 많은 것이 가로다.
    var expandedTrajectory: TrajectoryChart.Expanded?
    /// 알림에서 총액만 기록한 직후 보여줄 안내.
    var totalOnlyMessage: String?

    private init() {}
}
