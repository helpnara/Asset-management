import Core
import CoreData
import SwiftUI
import UserNotifications

@main
struct SlowRichApp: App {
    private let container: NSPersistentContainer
    private let notifications: NotificationCoordinator
    /// 저장소를 끝내 못 열었으면 그 이유 (docs/18 5-4). 그때는 안내 화면만 그린다.
    private let storeFailure: String?

    @Environment(\.scenePhase) private var scenePhase
    @State private var lock = AppLock.shared
    /// 체험 모드 (133번). 켜져 있으면 화면 전체가 체험 저장소를 본다.
    @State private var trial = TrialMode.shared

    /// 초대 링크를 받으려면 씬 델리게이트가 있어야 한다 (`ShareAcceptance.swift`).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    /// 첫 실행에만 환영 화면을 띄운다. RootView 가 아니라 여기에 두는 이유는
    /// RootView 가 이미 주간 점검용 `fullScreenCover` 를 쓰고 있어서,
    /// 같은 뷰에 둘을 겹치면 서로를 막기 때문이다.
    @AppStorage("onboarding.completed") private var onboardingCompleted = false

    init() {
        _ = LaunchTiming.start
        // 처음 깐 기기에는 `새로워진 것` 을 띄우지 않는다 (281번) — 환영 화면을 지나기 전에 적어 둔다.
        WhatsNew.skipForNewInstall()
        // 현황판의 `이번 주 점검` · `챙길 것` 이 `지금 할 일` 한 장이 됐다 (282번) — 숨김 설정을 한 번 맞춘다.
        DashboardCard.migrateNowCard()
        let store = Persistence.shared
        LaunchTiming.mark("저장소 열기 · 체험 자료 채우기")
        let container = store.container
        self.container = container
        self.notifications = NotificationCoordinator(container: container)
        self.storeFailure = store.failure

        UNUserNotificationCenter.current().delegate = notifications
        ReviewNotifications.registerCategories()
        // 못 열었으면 감시 · 저장을 켜지 않는다 — 쥐고 있는 것은 빈 인메모리 저장소다.
        guard store.failure == nil else { return }
        // 동기화가 **실제로** 되는지 지켜본다. 저장소가 iCloud 모드로 열리고
        // 계정이 붙어 있어도 밀어 넣기는 전부 실패하고 있을 수 있다
        // (Production 스키마에 레코드 타입이 없을 때가 그렇다).
        MainActor.assumeIsolated { CloudKitSyncMonitor.shared.start() }
        // **저장을 켠다.** Core Data 는 스스로 저장하지 않는다 —
        // SwiftData 에서 갈아탈 때 조용히 사라진 것이다 (Autosave 참고).
        MainActor.assumeIsolated { Autosave.shared.start(container.viewContext) }
        // **같은 숫자를 두 번 굴리지 않는다** (157번). 자료가 바뀔 때까지는
        // 가족 전체 자산을 한 번만 셈한다.
        MainActor.assumeIsolated { ValuationCache.shared.start() }
        // CI 스크린샷 — 알림을 누른 것과 같은 길을 태운다 (280번). 평소에는 아무 일도 없다.
        MainActor.assumeIsolated { NotificationCoordinator.simulateTapIfAsked(container: container) }
    }

    private var mainContent: some View {
        ZStack {
            RootView()
                // 체험을 켜고 끌 때 화면을 통째로 새로 만든다 — `@FetchRequest`
                // 가 컨텍스트를 바꿔 물게 하는 가장 확실한 길이다.
                .id(trial.isActive)
                .fullScreenCover(isPresented: .constant(needsOnboarding)) {
                    WelcomeView(onFinish: { onboardingCompleted = true },
                                onTrial: {
                                    trial.begin()
                                    onboardingCompleted = true
                                })
                }

            // 잠금은 화면 위를 통째로 덮는다. 아래를 흐리게만 두면
            // 앱 전환기 미리보기에 금액이 그대로 남는다.
            // **진짜 잠금은 `LockWindow` 의 별도 창이다** (194번 P1) — 시트 · 알림창까지
            // 덮는다. 이것은 그 창이 붙기 전 첫 화면을 덮는 안전망으로 남긴다.
            if !lock.isUnlocked {
                LockedOverlay()
            }
        }
    }

    /// 잠금 · 가림막 창을 지금 상태에 맞춘다 (194번 P1 · P4).
    ///
    /// - 잠겨 있으면 잠금 화면
    /// - 잠금을 켠 사람이 앱 전환기 · 제어 센터에 올렸으면 가림막(인증은 안 건드린다)
    /// - 그 밖에는 걷는다. 잠금을 끈 사람에게는 가림막도 없다 — 열면 바로 보이는 앱이다
    private func refreshCover(_ phase: ScenePhase) {
        if !lock.isUnlocked {
            LockWindow.shared.show(.lock)
        } else if phase != .active && AppLock.isEnabled {
            LockWindow.shared.show(.privacy)
        } else {
            LockWindow.shared.show(.none)
        }
    }

    /// CI 스크린샷은 매 실행마다 환영 화면에 막히면 안 되므로 실행 인자로 건너뛴다.
    private var needsOnboarding: Bool {
        !onboardingCompleted && !ProcessInfo.processInfo.arguments.contains("-skipOnboarding")
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let storeFailure {
                    // 저장소 · 관리 객체를 하나도 안 쓰는 화면 (docs/18 5-4 · R3).
                    StoreFailureView(reason: storeFailure)
                } else {
                    mainContent
                }
            }
            // 날짜 고르기 · 날짜 글자가 기기 달력(일본력 · 불기 …)을 따르지 않게 (194번 D2).
            .environment(\.calendar, .app)
            .onChange(of: lock.isUnlocked, initial: true) { _, _ in refreshCover(scenePhase) }
        }
        .onChange(of: scenePhase) { _, phase in
            // **`.background` 에서만 잠근다.** `.inactive` 는 앱 전환기·제어 센터뿐
            // 아니라 **Face ID 창이 뜰 때도** 온다. 거기서 잠그면 인증하려는 순간
            // 스스로 판을 엎고, 시스템이 그 평가를 취소한다 — 실제로
            // "인증이 취소되었습니다" 가 반복해서 났다 (docs/08-feedback.md 4번).
            if phase == .background { lock.lock() }
            // 앱 전환기에 올라간 순간(`.inactive`)부터 가린다 (194번 P4).
            refreshCover(phase)
            // 앞으로 왔으면 그때 한 번 묻는다 (195번). 잠금 창은 백그라운드에서 만들어져
            // 거기서는 못 물었다.
            if phase == .active { Task { await lock.unlockAutomaticallyIfNeeded() } }
            // **내려가기 전에 쓴다.** `.inactive` 부터 잡는다 — 앱 전환기에
            // 올라간 순간 사용자가 쓸어 올려 끝낼 수 있고, 그때는 `.background`
            // 가 안 올 수도 있다. 모아 둔 것이 없으면 아무 일도 안 한다.
            if phase != .active {
                // 커서가 있는 금액 칸은 글자만 들고 있다 — 손 떼기 전에 앱이 내려가면 그 값은
                // 모델에 없었다(199번 A4). 먼저 쓰고 저장한다. 잠금 창이 커서를 가져가며 쓰는 것보다 앞선다.
                MoneyKeyboard.shared.commitActive()
                Autosave.shared.flush()
            }
        }
        // SwiftData 의 `.modelContainer(_:)` 자리. Core Data 는 컨텍스트를
        // 환경으로 내리고, `@Fetched` 가 그것을 읽는다.
        .environment(\.managedObjectContext, (trial.container ?? container).viewContext)
    }
}
