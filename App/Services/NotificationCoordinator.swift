import Core
import Foundation
import CoreData
import UserNotifications

/// 알림 응답 처리. 앱이 꺼져 있어도 총액 한 줄은 남길 수 있어야 한다.
///
/// 대리자 메서드는 어느 액터에도 속하지 않으므로 `self` 를 `@MainActor` 로 넘기면
/// 데이터 경합 위험으로 컴파일이 막힌다. 그래서 실제 처리는 **Sendable 한 값만 받는
/// 정적 메서드**로 뺐다. `@preconcurrency` 로 검사를 끄는 대신 실제로 안전한 형태를 골랐다.
final class NotificationCoordinator: NSObject, UNUserNotificationCenterDelegate {
    private let container: NSPersistentContainer

    init(container: NSPersistentContainer) {
        self.container = container
        super.init()
    }

    /// 앱이 떠 있을 때도 배너를 띄운다. 토요일 알림은 놓치면 그 주가 빈다.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        let category = response.notification.request.content.categoryIdentifier
        let identifier = response.notification.request.identifier
        let typed = (response as? UNTextInputNotificationResponse)?.userText
        let container = container   // 메인 컨텍스트만 건드린다 — 컨테이너를 async 경계 너머로 넘기지 않는다
        await MainActor.run {
            Self.handle(action: action, category: category, identifier: identifier, text: typed,
                        container: container)
        }
    }

    /// **CI 스크린샷용** (280번) — `-tapNotification <식별자>` 로 켜면 그 식별자의 알림을 누른 것과
    /// 같은 처리를 한 번 탄다. 알림을 실제로 누르는 일은 시뮬레이터 명령으로 할 수 없어서,
    /// "눌렀더니 어느 화면이 열리나" 를 그림으로 확인할 길이 이것뿐이다.
    @MainActor
    static func simulateTapIfAsked(container: NSPersistentContainer) {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-tapNotification"),
              arguments.indices.contains(index + 1) else { return }
        handle(action: UNNotificationDefaultActionIdentifier, category: "",
               identifier: arguments[index + 1], text: nil, container: container)
    }

    @MainActor
    private static func handle(action: String, category: String, identifier: String, text: String?,
                               container: NSPersistentContainer) {
        // **챙길 것 · 만기 알림은 본문이 말한 곳으로** (280번). 종류표 없이 나가는 알림이라
        // 여기서 가르지 않으면 아래 기본 동작이 주간 점검을 열어 버린다 — 일기 알림이 그랬던
        // 것과 같은 자리다(59번). 알림을 누른 것(기본 동작)일 때만 옮긴다.
        if action == UNNotificationDefaultActionIdentifier,
           let kind = TodoNotifications.kind(ofIdentifier: identifier) {
            switch kind {
            case .todo:
                // 계획 탭의 챙길 것 목록 — 현황판 `챙길 것` 카드와 같은 길(172번 · 281번).
                AppRoute.shared.wantsTodos = true
                AppRoute.shared.selectedTab = RootView.Tab.plan
            case .maturity:
                // "자산 탭에서 계좌를 열면 날짜가 보입니다" — 본문 그대로 자산 탭.
                AppRoute.shared.selectedTab = RootView.Tab.assets
            }
            return
        }
        // 일기 알림을 누르면 현황판 — 카드가 맨 위에 있다. 여기서 가르지 않으면
        // 기본 탭 동작이 주간 점검을 열어 버린다.
        if category == DiaryNotifications.Identifier.category {
            AppRoute.shared.selectedTab = RootView.Tab.dashboard
            return
        }
        // 월간 회고 알림 → 돌아보기 탭의 첫 화면(회고) (86번 · 281번).
        if category == RetrospectiveNotifications.category {
            AppRoute.shared.retrospectiveFromLastMonth = true
            AppRoute.shared.wantsRetrospective = true
            AppRoute.shared.selectedTab = RootView.Tab.lookBack
            return
        }
        switch action {
        case ReviewNotifications.Action.quickTotal:
            if let text { recordTotalOnly(text, container: container) }

        case ReviewNotifications.Action.openReview, UNNotificationDefaultActionIdentifier:
            AppRoute.shared.showReview = true

        default:
            break   // "다음 주에" 는 아무것도 하지 않는다
        }
    }

    /// 총액만 기록한다. 궤적의 점 하나는 남고 구성원별 분해는 비어 있다.
    /// 완벽한 한 주보다 이어지는 스무 주가 낫다 (ADR-0005).
    @MainActor
    private static func recordTotalOnly(_ text: String, container: NSPersistentContainer) {
        let digits = String(text.filter(\.isNumber).prefix(15))
        guard let value = Int(digits), value > 0 else { return }
        // **보기 전용이면 적지 않는다** (194번 E8). 주간 점검 화면은 막혀 있는데 이 길만
        // 열려 있었다 — 서버는 거부해도 이 기기에만 다른 총액의 점이 영구히 남았다.
        let sharing = FamilySharing.shared.state
        if sharing.isParticipant && !sharing.role.canEdit {
            AppRoute.shared.totalOnlyMessage = "보기 전용이라 기록하지 않았습니다. 이번 주 점검은 편집 권한이 있는 가족이 적습니다."
            return
        }

        let context = container.viewContext
        let anchor = ReviewWeek.anchor(for: .now)
        let allSessions = context.all(ReviewSession.self)

        let existing = allSessions.first { ReviewWeek.isSameWeek($0.weekAnchor, anchor) }
        guard existing?.isComplete != true else { return }

        let previous = allSessions
            .filter { $0.completedAt != nil && $0.weekAnchor < anchor }
            .max { $0.weekAnchor < $1.weekAnchor }

        let session = existing ?? ReviewSession(context: context, weekAnchor: anchor, totalCount: 0)
        session.isTotalOnly = true
        session.completedAt = .now
        session.totalValueMinor = value
        session.previousTotalValueMinor = previous?.totalValueMinor ?? 0

        _ = Snapshot(context: context,
            weekAnchor: anchor,
            netWorthMinor: value,
            investableMinor: 0,
            liabilitiesMinor: 0
        )

        // Autosave 를 거치지 않는 저장이라 매달기·저장소 배정을 직접 부른다 (④).
        // 참가자 폰에서 알림으로 총액만 적으면 그 주 기록이 개인 저장소로 가서
        // 가족에게 안 갔을 것이다.
        Household.attachNew(in: context)
        Autosave.shared.save(context)

        ReviewNotifications.cancelFollowUp()
        let amount = Won.abbreviated(
            Money(minorUnits: value, currency: .krw), suffix: "원"
        )
        AppRoute.shared.totalOnlyMessage =
            "총액 \(amount)을 기록했습니다. 종목별 내역은 다음 점검 때 채우면 됩니다."
    }
}
