import Core
import CoreData
import SwiftUI

struct RootView: View {
    @State private var route = AppRoute.shared
    @State private var sharing = FamilySharing.shared
    @State private var monitor = CloudKitSyncMonitor.shared
    /// 저장 실패를 위쪽 띠로 (192번 A).
    @State private var autosave = Autosave.shared
    /// 가져오기 뒤 이번 주 맞추기를 한 박자 미뤄 모은다 (193번).
    @State private var reconcileTask: Task<Void, Never>?
    @State private var catchUpTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.managedObjectContext) private var context
    @Environment(\.openURL) private var openURL
    /// 역할 확인을 이만큼은 기다린다. 그 뒤에는 아는 대로 연다 — 오프라인
    /// 첫 실행에서 영영 잠긴 채 서 있으면 안 된다 (76번).
    @State private var roleWaitExpired = false
    /// 체험 모드 (docs/10 §2-1 · 133번).
    @State private var trial = TrialMode.shared
    @State private var isEndingTrial = false
    /// 새 판 알림창 (143번). 띠는 늘 보이고, 창은 새 빌드마다 한 번.
    @State private var showsUpdateAlert = false
    /// `새로워진 것` 시트 (281번 · K19) — 업데이트한 뒤 첫 실행에 한 번.
    @State private var showsWhatsNew = false
    /// 화면이 가로로 누웠나 (161번). 아이패드는 **세로도 "넓은" 등급**이라
    /// 너비 등급만으로는 가로/세로를 가를 수 없다 — 실제 크기를 재서 가른다.
    @State private var isLandscape = false
    @Environment(\.horizontalSizeClass) private var widthClass


    @Fetched private var holdings: [Holding]
    @Fetched private var sessions: [ReviewSession]
    @Fetched(sort: \TodoItem.sortIndex) private var todos: [TodoItem]
    @Fetched private var accounts: [Account]
    @Fetched(sort: \DiaryEntry.day, order: .reverse) private var diary: [DiaryEntry]
    @Fetched private var households: [Household]
    // 적립 금액이 달라진 것을 본다 (288번) — `contributionStamp`.
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched(sort: \Member.sortIndex) private var members: [Member]

    /// **역할은 `CKShare` 가 정한다** (docs/09-family-sharing.md 4단계). 초대를
    /// 받아들인 기기는 참가자 권한대로, 나머지는 소유자다. 실행 인자는 CI 가
    /// 보기 전용 화면을 찍을 때만 쓴다 — 기기에서 역할을 흉내 내는 토글은
    /// 실제 공유가 확인된 뒤 지웠다 (2026-09-10).
    private var role: FamilyRole {
        if let preview = RolePreview.launchArgument { return preview }
        // 체험 저장소는 내 것이다 — 참가자 폰에서도 다 만져 볼 수 있어야 한다.
        if trial.isActive { return .owner }
        // **아직 모르는 동안은 잠근다** (76번). 이 기기가 한 번도 역할을 판정한
        // 적이 없고 가져오기도 안 끝났으면, 참가자 폰의 첫 실행일 수 있다 —
        // 그때 소유자로 열어 두면 남의 것을 고치다 나중에 잠긴다.
        if isRolePending { return .viewer }
        if sharing.state.isParticipant { return sharing.state.role }
        return .owner
    }

    /// 첫 실행에서 역할 판정이 끝나기를 기다리는 중인가. iCloud 모드에서만,
    /// 기억한 역할이 없을 때만, 그리고 20초까지만.
    private var isRolePending: Bool {
        guard Persistence.mode == .cloudKit, !roleWaitExpired,
              UserDefaults.standard.string(forKey: FamilySharing.roleKey) == nil else { return false }
        // 공유 저장소까지 받은 뒤에 판정한다 (199번 A5).
        return !sharing.state.isResolved || !monitor.hasFinishedSharedImport
    }

    /// **iCloud 에서 자료가 오고 있나** (160번).
    ///
    /// 기기를 새로 깔거나 앱을 다시 설치하면 자료가 **한 번에 오지 않는다.**
    /// 구성원만 먼저 오고 계좌·종목·기록이 뒤따르는 동안, 예전에는 아무 말도
    /// 없어서 "내 기록이 어디 갔지?" 가 됐다. 빈 화면일 때만 뜨던 안내
    /// (`SyncLoadingHint`, 53번)는 **일부만 온 동안에는 안 보였다.**
    ///
    /// 그래서 띠는 자료가 있든 없든, 어느 탭에 있든 뜬다. 가져오기가 끝나면
    /// 스스로 사라진다.
    private var isImporting: Bool {
        guard Persistence.mode == .cloudKit, !trial.isActive else { return false }
        return monitor.importsInFlight > 0 || !monitor.hasFinishedImport
    }

    /// 참가자였는데 공유가 사라졌다 — 가져오기가 끝난 뒤에도 그렇다면 진짜다 (79번).
    private var isShareLost: Bool {
        sharing.state.shareLost && monitor.hasFinishedImport
    }

    /// 가족 기기 중 하나가 더 새 빌드를 쓰고 있으면 그 번호 (143번). `@Fetched` 라
    /// iCloud 로 번호가 내려오는 순간 띠가 뜬다. 체험 저장소는 안 본다.
    private var newerBuild: Int? {
        guard !trial.isActive else { return nil }
        let latest = households.map(\.latestBuild).max() ?? 0
        return latest > AppUpdate.currentBuild ? latest : nil
    }

    /// **계획의 은퇴 연도를 가족 대표의 것으로 맞춘다** (168번). 앱이 뜰 때와
    /// 가져오기가 끝난 뒤. 다른 기기에서 대표나 대표의 나이를 바꿨을 때 이
    /// 기기의 계획 탭을 열지 않아도 현황판 · 1페이지가 새 값으로 그려지게.
    /// 관리자 기기에서만 — 참가자는 계획을 못 고친다.
    private func syncHeadRetirement() {
        // `role` 은 역할 판정 중이면 보기 전용이다 — 모르는 동안은 계획을 안 만진다 (194번 2단계).
        guard !trial.isActive, role == .owner else { return }
        let context = Persistence.viewContext
        guard let plan = Plan.primary(context.all(Plan.self)),
              plan.adoptRetirementYear(fromHeadOf: context.all(Member.self)) else { return }
        Autosave.shared.save(context)
    }

    /// **손 안 댄 계획을 치운다** (167번). 가져오기가 끝난 뒤 한 번.
    ///
    /// 첫 실행이 가져오기 전에 만든 빈 계획은 값이 전부 기본값이라 지워도
    /// 잃는 것이 없다. 고친 적 있는 계획끼리는 여기서 안 건드린다 — 그건
    /// `설정 → 가족 → 계획 정리` 에서 사람이 고른다. 참가자 기기는 공유
    /// 존의 계획을 못 지우므로 관리자 기기에서만 한다.
    private func pruneUntouchedPlans() {
        guard !trial.isActive, role == .owner else { return }
        let context = Persistence.viewContext
        let pruned = Plan.pruneUntouchedDuplicates(in: context)
        guard pruned > 0 else { return }
        ChangeLogger.record(.other, subject: "계획 정리",
                            summary: "손대지 않은 빈 계획 \(pruned)개를 지웠습니다",
                            in: context)
        // 바로 저장하는 문은 매달기를 안 한다 — 방금 넣은 이력을 가구에 매단다 (194번 2단계).
        Household.attachNew(in: context)
        Autosave.shared.save(context)
    }

    /// **자산군 목표를 투자자산 기준으로 옮긴다 — 한 번** (257번). 가져오기가 끝난 뒤라 옛 목표가 다 와 있다.
    /// 가족 목표는 관리자가 정하는 값이라 관리자 기기에서만 한다(참가자 · 체험 자료는 안 쓴다).
    private func rebaseFamilyTargets() {
        guard !trial.isActive, role == .owner else { return }
        let context = Persistence.viewContext
        guard let plan = Plan.primary(context.all(Plan.self)), !plan.assetClassTargetsAreInvestableBased else { return }
        if FamilyAllocation.rebaseAssetClassTargetsIfNeeded(in: context) {
            ChangeLogger.record(.other, subject: "가족 자산 배분",
                                summary: "자산군 목표를 투자자산 기준으로 옮겼습니다 — 부동산 · 전월세보증금 · 받을 돈 목표를 빼고 나머지를 같은 비율로 늘렸습니다",
                                in: context)
            Household.attachNew(in: context)
        }
        Autosave.shared.save(context)
    }

    /// **같은 주 정리 + 이번 주 요약 맞추기** (96번 · 193번).
    ///
    /// 가져오기 끝 알림은 받은 것이 화면 문맥에 합쳐지기 **전에** 올 수 있어 한 박자
    /// 미룬다. 연달아 오면 마지막 것 하나만 돈다. 보기 전용 기기 · 체험 자료 ·
    /// 역할 확인 중에는 안 쓴다 — 서버가 거부할 쓰기를 만들지 않는다. 고친 것은
    /// 자동 저장이 쓴다(새 줄을 가구에 매다는 것도 거기서 한다).
    private func scheduleReconcile() {
        reconcileTask?.cancel()
        reconcileTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, !trial.isActive, role != .viewer else { return }
            // 둘이면 하나로 먼저 — 맞추기는 남은 하나만 본다.
            WeekDedup.run(in: context)
            ThisWeekReconcile.run(in: context)
        }
    }

    /// **되돌리기 지점 따라잡기를 한참 뒤로 미룬다** (284번 · 288번). 연달아 부르면 마지막 것 하나만 돈다.
    ///
    /// - **체험 자료로는 남기지 않는다.** CI 의 인메모리뿐 아니라 사용자가 들어온 체험도다
    ///   (`RestorePointStore.holdsSampleData`) — 예전에는 뒤쪽을 놓쳐 체험 가족이 진짜 지점 폴더에 적혔다.
    /// - **iCloud 에서 받는 중에는 남기지 않는다.** 새로 깐 폰은 자료가 여러 번에 나뉘어 온다(160번).
    ///   그 사이에 남기면 반쪽짜리가 그 주의 지점이 되고, 그 주 지점이 있으니 다시 남기지도 않는다.
    ///   가져오기가 끝날 때마다 시계를 다시 걸어, 8초 동안 조용해진 뒤에 본다.
    private func scheduleCatchUp() {
        catchUpTask?.cancel()
        catchUpTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, !RestorePointStore.holdsSampleData, !isImporting else { return }
            RestorePointStore.catchUp(from: context)
        }
    }

    /// **가로로 누운 넓은 화면이면 왼쪽에 메뉴를 세운다** (161번).
    ///
    /// 아이폰은 가로로 눕혀도 좁은 등급이라 여기 걸리지 않는다 — 아래 탭
    /// 그대로다. 아이패드 세로도 그대로다 (사용자 결정).
    private var usesSidebar: Bool {
        isLandscape && widthClass == .regular
    }

    var body: some View {
        tabs
            // **점검 창은 탭 바깥에 단다** (199번 C4). `tabs` 는 아이패드 가로 · 세로에 따라 다른 갈래라,
            // 돌리는 순간 `TabView` 와 그 안의 화면 상태가 통째로 새로 만들어진다. 점검 창이 그 안에
            // 달려 있으면 함께 닫히거나(현황판 `지금 입력`), 다시 열리며 열 때 값을 잃었다(알림).
            .fullScreenCover(isPresented: Binding(
                // 알림을 눌러 들어오는 길도 막는다 — 보기 전용이면 적을 화면이 없다.
                get: { route.showReview && role.canEdit },
                set: { shown in
                    route.showReview = shown
                    // 닫힐 때 장부를 비운다 — 다음에 열면 그때 값으로 새로 잡는다 (199번 A1 후속).
                    if !shown { route.reviewLedger.reset() }
                }
            ), onDismiss: {
                // 창이 **다 내려간 뒤** — 점검 완료의 `다음에 볼 것` 이 맡겨 둔 시트를 이제 연다 (282번).
                route.reviewDidClose()
            }) {
                WeeklyReviewView()
                    .statusBand()
                    // 점검 창은 탭 위 알림 줄을 덮는다 — 저장 실패를 여기서도 보인다 (199번 C3).
                    .saveFailureBand()
                    // 탭 안에 달려 있을 때 물려받던 둘 — 탭 바깥으로 나오며 직접 준다.
                    .tint(Color.brand)
                    .scrollDismissesKeyboard(.interactively)
            }
            // 순자산 궤적 크게 보기 (204번) — 점검 창과 같은 까닭으로 탭 바깥에.
            .fullScreenCover(item: Binding(
                get: { route.expandedTrajectory },
                set: { route.expandedTrajectory = $0 }
            )) { content in
                TrajectoryDetailView(content: content)
                    .tint(Color.brand)
            }
            // 한 해 결산 (283번) — 점검 창과 같은 까닭으로 탭 바깥에. 한 줄을 적고 계획을 고치는 화면이라
            // 저장 실패 띠와 키보드 쓸어내리기를 함께 준다.
            .fullScreenCover(item: Binding(
                get: { route.yearEnd },
                set: { route.yearEnd = $0 }
            )) { target in
                YearEndView(route: target)
                    .saveFailureBand()
                    .tint(Color.brand)
                    .scrollDismissesKeyboard(.interactively)
            }
            // 제목은 사람이 누른 알림 동작의 이름 (196번). 예전에는 "이번 주 점검 완료" 라서
            // 보기 전용 폰의 "기록하지 않았습니다" 안내에도 완료라는 제목이 붙었다.
            .alert("총액만 기록",
                   isPresented: Binding(
                       get: { route.totalOnlyMessage != nil },
                       set: { if !$0 { route.totalOnlyMessage = nil } }
                   ),
                   presenting: route.totalOnlyMessage) { _ in
                Button("확인", role: .cancel) {}
            } message: { message in
                Text(message)
            }
            // 크기만 잰다. `GeometryReader` 로 본문을 감싸면 안전 영역 계산이
            // 헝클어지므로 배경에 숨겨 둔다.
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onChange(of: proxy.size, initial: true) { _, size in
                            isLandscape = size.width > size.height
                        }
                }
            }
            // 가로면 사이드바, 세로면 탭 (161번) — 화면을 다시 만들지 않고 사이드바만 (206번).
            // 탭 컨트롤러가 놓인 다음 턴에 바꾼다.
            .onChange(of: usesSidebar, initial: true) { _, shows in
                guard Self.isPad else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(50))
                    TabSidebar.setVisible(shows)
                }
            }
            .familyRole(role, participantID: sharing.state.participantID)
            .safeAreaInset(edge: .top, spacing: 0) { notices }
            // **새로워진 것** (281번 · K19). 탭이 바뀐 판을 처음 연 날 옮겨진 자리를 한 번 보여 준다.
            // 닫으면(단추든 쓸어내리든) 본 것으로 적는다 — 다시 보는 길은 `설정 → 도움말` 에 있다.
            .sheet(isPresented: $showsWhatsNew, onDismiss: { WhatsNew.markSeen() }) {
                WhatsNewSheet()
            }
            .task {
                guard WhatsNew.shouldPresent else { return }
                // 한 박자 쉰다 — 알림을 눌러 들어온 길이면 그사이 점검 창이 먼저 선다.
                try? await Task.sleep(for: .milliseconds(700))
                // 다른 창이 떠 있거나 뜰 참이면 이번에는 넘긴다. 본 것으로 적지 않았으니 다음 실행에 뜬다.
                guard !route.showReview, route.expandedTrajectory == nil, route.yearEnd == nil,
                      !showsUpdateAlert, newerBuild == nil else { return }
                showsWhatsNew = true
            }
            // CI 스크린샷이 결산을 바로 찍게 (283번) — `-startYearEnd`. 지금 닫는 해(1월이면 지난해)를, 아니면 마지막
            // 기록의 해를 다섯 장으로 연다. `-yearEndPast` 는 그 앞 해를 네 장으로(지난 결산을 다시 여는 길).
            .task {
                let arguments = ProcessInfo.processInfo.arguments
                guard arguments.contains("-startYearEnd"), route.yearEnd == nil else { return }
                let latest = context.all(Snapshot.self).map(\.weekAnchor).max() ?? .now
                let year = YearEndClosing.closingYear(sessions: sessions)
                    ?? Calendar.app.component(.year, from: latest)
                route.yearEnd = arguments.contains("-yearEndPast")
                    ? YearEndRoute(year: year - 1, isClosing: false)
                    : YearEndRoute(year: year, isClosing: true)
            }
            // 역할은 앱이 뜰 때와 앞으로 돌아올 때 다시 읽는다. 관리자가 권한을
            // 넓혀 주면 참가자 쪽은 다음에 앞으로 왔을 때 편집이 열린다.
            .task {
                sharing.refreshState()
                recordBuild()
                syncHeadRetirement()
            }
            .task {
                try? await Task.sleep(for: .seconds(20))
                roleWaitExpired = true
            }
            // 공유 저장소까지 받았으면 역할을 다시 읽는다 (199번 A5). 참가자 폰의 `CKShare` 는 여기 든다.
            .onChange(of: monitor.hasFinishedSharedImport) { _, finished in
                if finished { sharing.refreshState() }
            }
            // 가져오기가 끝나면 한 번 더 읽는다 — 첫 실행의 참가자 폰은 이때
            // 비로소 공유가 손에 들어온다 (76번).
            .onChange(of: monitor.hasFinishedImport) { _, finished in
                if finished {
                    sharing.refreshState()
                    recordBuild()
                    // **역할을 다시 읽은 뒤에** 계획을 만진다 (194번 2단계). `refreshState` 는
                    // 뒤에서 돈다 — 바로 이어 부르면 첫 실행의 참가자 폰이 아직 "소유자" 로
                    // 보여, 공유된 관리자 계획을 빈 계획으로 보고 지울 수 있었다.
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        pruneUntouchedPlans()
                        syncHeadRetirement()
                        rebaseFamilyTargets()
                    }
                }
            }
            // **가져오기가 끝날 때마다** 같은 주 정리와 이번 주 맞추기 (193번 B · C).
            // 예전에는 앱을 켠 뒤 첫 가져오기에서 한 번만 정리했다 — 둘 다 앱을 켜 둔 채
            // 점검을 끝내면 그 자리에서는 안 돌았다.
            .onChange(of: monitor.lastImport?.endedAt) { _, _ in
                // 받는 것이 잦아든 뒤에 되돌리기 지점을 다시 본다 (288번) — 성공이든 아니든 시계를 다시 건다.
                scheduleCatchUp()
                guard monitor.lastImport?.succeeded == true else { return }
                scheduleReconcile()
            }
            // **되돌리기 지점 따라잡기** (284번 · K18). 가장 최근에 끝낸 점검의 지점이 이 기기에 없으면 한 벌 남긴다 —
            // 점검을 다른 가족 폰에서 끝낸 주, 그리고 이 판으로 올린 첫날이다. 앱이 앞에 온 뒤 한참 쉬었다가 본다
            // (첫 화면과 동기화가 먼저다). 체험 자료로는 남기지 않고, iCloud 에서 받는 중에도 남기지 않는다 (288번).
            .task(id: scenePhase == .active) {
                guard scenePhase == .active else { return }
                scheduleCatchUp()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    sharing.refreshState()
                    recordBuild()
                    let written = DiaryNotifications.todayWritten(diary)
                    Task { await DiaryNotifications.refresh(todayWritten: written) }
                }
            }
            // 새 빌드 번호가 처음 보이면 한 번 묻는다 (143번). 띠는 그 뒤로도 남는다.
            .onChange(of: newerBuild, initial: true) { _, newer in
                if let newer, AppUpdate.shouldAlert(for: newer) { showsUpdateAlert = true }
            }
            .alert("새 버전이 나왔습니다", isPresented: $showsUpdateAlert) {
                Button("지금 업데이트") {
                    if let newer = newerBuild { AppUpdate.markAlerted(newer) }
                    if let url = AppUpdate.updateURL { openURL(url) }
                }
                Button("나중에", role: .cancel) {
                    if let newer = newerBuild { AppUpdate.markAlerted(newer) }
                }
            } message: {
                // App Store 판 사용자는 버전(1.0.x)만 안다 — 버전을 앞에, 빌드는 괄호로 (194번 U9).
                Text("가족 기기 중 하나가 더 새 판(빌드 \(newerBuild ?? 0))을 쓰고 있습니다. 이 기기는 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")(빌드 \(AppUpdate.currentBuild))입니다. 판이 다르면 새 항목이 안 보이거나 기록이 어긋날 수 있으니, 업데이트한 뒤 사용해 주세요.")
            }
    }

    /// 이 기기의 빌드를 가구에 적는다 (143번). 역할을 아직 모르거나 보기 전용이면
    /// 안 적는다 — 서버가 거부할 쓰기를 만들지 않는다.
    ///
    /// **가져오기가 한 번 끝난 뒤에만 적는다** (146번). TestFlight 가 뒤에서 앱을
    /// 올려 두면 다음 실행의 로컬 번호는 옛것(또는 0)이다. 그때 바로 적으면
    /// 서버에 이미 있는 더 높은 번호 위에 낮은 번호를 덮어쓴다 — 밀어 넣기의
    /// 충돌 해결이 "내가 바꾼 칸은 내 것" 이라서, 아이패드(77)가 아빠 폰(78)을
    /// 지웠다. 서버 값을 먼저 받아 견준 뒤에 적으면 그 일이 없다.
    private func recordBuild() {
        guard !trial.isActive, !isRolePending, role != .viewer,
              monitor.hasFinishedImport else { return }
        AppUpdate.record(in: context)
    }

    /// 화면 위의 한 줄 알림. 없으면 자리도 없다.
    @ViewBuilder
    private var notices: some View {
        if trial.isActive {
            trialBar
        } else if autosave.lastFailure != nil {
            // **저장 실패가 맨 앞이다** (192번 A). 이대로 두면 앱을 껐다 켤 때
            // 고친 것이 사라진다 — 받아오는 중 · 새 판보다 먼저 알아야 한다.
            // 다음 저장이 성공하면 스스로 사라진다.
            noticeBar(icon: "exclamationmark.triangle",
                      text: "저장하지 못했습니다 · 설정 → 동기화에서 사유를 확인하세요",
                      spinning: false)
        } else if isImporting {
            noticeBar(icon: "icloud.and.arrow.down",
                      text: "iCloud 에서 기록을 받아오는 중 — 화면이 곧 채워집니다",
                      spinning: true)
        } else if isRolePending {
            noticeBar(icon: "icloud", text: "iCloud 에서 역할을 확인하는 중 — 잠시 뒤 편집이 열립니다",
                      spinning: true)
        } else if let newer = newerBuild {
            updateBar(newer)
        } else if isShareLost {
            noticeBar(icon: "person.2.slash",
                      text: "가족 공유가 끊긴 것 같습니다 · 설정 → 가족에서 확인하세요",
                      spinning: false)
        }
    }

    /// **새 판** 띠 (143번). 업데이트할 때까지 모든 탭 위에 남는다.
    private func updateBar(_ newer: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle")
                .font(.scaled(11, weight: .medium))
            Text("새 버전(빌드 \(newer))이 나왔습니다 · 업데이트 뒤 사용해 주세요")
                .font(.scaled(11, weight: .medium))
                .lineLimit(2)
            Spacer(minLength: 0)
            Button("업데이트") {
                if let url = AppUpdate.updateURL { openURL(url) }
            }
            .font(.scaled(11, weight: .semibold))
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color.alertSoft)
    }

    /// **체험 자료** 띠 (docs/10 §2-1). 가상 자료라는 것을 늘 보이고, 한 번에 지운다.
    private var trialBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.scaled(11, weight: .medium))
            Text("체험 자료입니다 · 실제 금액이 아닙니다")
                .font(.scaled(11, weight: .medium))
                .lineLimit(2)
            Spacer(minLength: 0)
            Button("내 자료로 시작") { isEndingTrial = true }
                .font(.scaled(11, weight: .semibold))
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color.alertSoft)
        .confirmationDialog("체험을 끝내고 내 자료로 갈까요? 체험 자료는 저장되지 않습니다.",
                            isPresented: $isEndingTrial, titleVisibility: .visible) {
            Button("내 자료로 시작") {
                trial.end()
                // 체험으로 들어온 사람은 알림을 한 번도 안 물었다 (194번 U3). 이미 답한
                // 사람에게는 시스템이 다시 묻지 않는다.
                Task { _ = await ReviewNotifications.requestAuthorization() }
            }
            Button("계속 둘러보기") {}
        }
    }

    /// 앱 수준 알림 — 아래 진행 띠와 같은 부품이다 (169번). 자리만 위.
    private func noticeBar(icon: String, text: String, spinning: Bool) -> some View {
        StatusBand(text: text, spinning: spinning, icon: icon)
    }

    /// 가로면 사이드바, 세로면 지금까지의 탭 (161번).
    ///
    /// **`.sidebarAdaptable` 은 iOS 18 부터다.** 배포 타깃(17)은 그대로 두고
    /// 되는 기기에서만 켠다 — 17 기기는 지금과 똑같이 동작한다.
    ///
    /// **돌려도 `TabView` 를 다시 만들지 않는다** (206번). 예전에는 가로 · 세로로 갈래를 나눠, 돌리는 순간
    /// 탭 안의 화면이 통째로 새로 만들어졌다 — 편집 시트가 닫히고 안쪽 화면이 첫 화면으로 돌아갔다.
    /// 이제 아이패드(iOS 18 이상)는 늘 `.sidebarAdaptable` 한 벌이고, 사이드바만 `TabSidebar` 로 여닫는다.
    /// 갈래를 정하는 값(기기 종류)은 실행 내내 안 바뀐다. 아이폰 · iOS 17 아이패드는 예전 그대로 아래 탭.
    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 18.0, *) {
            if Self.isPad {
                tabContent.tabViewStyle(.sidebarAdaptable)
            } else {
                tabContent
            }
        } else {
            tabContent
        }
    }

    private static let isPad = UIDevice.current.userInterfaceIdiom == .pad

    private var tabContent: some View {
        TabView(selection: $route.selectedTab) {
            // **진행 상황 띠는 여기 한 장** (169번). 화면은 `.reportsProgress` 만 붙인다.
            DashboardView()
                .statusBand()
                .onAppear { LaunchTiming.mark("현황판 첫 그림") }
                .tabItem { Label("현황판", systemImage: "chart.bar") }
                .tag(Tab.dashboard)

            AssetsView()
                .statusBand()
                .onAppear { LaunchTiming.mark("자산 첫 그림") }
                .tabItem { Label("자산", systemImage: "list.bullet") }
                .tag(Tab.assets)

            // **탭 줄은 지금 · 가진 것 · 앞으로 · 지나온 것 · 앱 꾸리기** (281번 · 2.0 ①).
            // 시뮬레이션은 계획 안의 `만약에` 로 들어갔고, 더보기는 돌아보기와 설정으로 갈렸다.
            PlanTabView()
                .statusBand()
                .onAppear { LaunchTiming.mark("계획 첫 그림") }
                .tabItem { Label("계획", systemImage: "calendar") }
                .tag(Tab.plan)

            LookBackView()
                .statusBand()
                .onAppear { LaunchTiming.mark("돌아보기 첫 그림") }
                .tabItem { Label("돌아보기", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.lookBack)

            SettingsView()
                .statusBand()
                .tabItem { Label("설정", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .tint(Color.brand)
        // 숫자 키패드에는 return 키가 없다. `완료` 버튼(MoneyField)에 더해
        // **쓸어내려도 닫히게** 한다. 이 값은 환경으로 내려가므로 여기 한 번이면
        // 아래의 모든 Form·List·ScrollView 에 걸린다 (docs/08-feedback.md 2번).
        .scrollDismissesKeyboard(.interactively)
        // **탭 화면의 바탕은 하나다** (docs/08-feedback.md 35번).
        // 목록 화면들이 이미 시스템 목록 바탕을 쓰고 있으므로 거기에 맞춘다.
        .background(Color.ground)
        .task {
            // 시간대 변경·기기 이전에 대비해 앱이 뜰 때마다 다시 등록한다.
            let input = ReviewScheduling.Input(holdings: holdings, sessions: sessions)
            await ReviewScheduling.refresh(input)

            // 기한 · 만기 알림은 아래 `.task(id: maturityStamp)` 가 건다 (282번) — 앱이 뜰 때와 만기일이 바뀔 때.

            // 일기 알림도 같은 이유로 여기서 다시 건다. "오늘 이미 적었나" 가
            // 트리거 모양을 정하므로 앞으로 올 때마다도 본다.
            await DiaryNotifications.refresh(todayWritten: DiaryNotifications.todayWritten(diary))

            // 매달 1일 회고 알림 (86번).
            await RetrospectiveNotifications.refresh()
        }
        // **기한 · 만기 알림 — 앱이 뜰 때, 그리고 계좌의 만기일이 바뀔 때마다 통째로 다시 건다** (282번).
        // 예전에는 앱이 새로 뜰 때와 챙길 것을 고칠 때만 걸었다 — 계좌 편집에서 만기일만 고치면 앱을 완전히 껐다
        // 켤 때까지 알림이 옛 날짜에 남았다(다른 기기에서 고친 만기일도 같았다). 날짜 바퀴를 돌리는 동안에는
        // `.task(id:)` 가 앞의 것을 취소하므로, 멈춘 자리에서 한 번만 건다.
        .task(id: maturityStamp) {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            let todoInput = TodoNotifications.Input(items: todos, accounts: accounts)
            await TodoNotifications.refresh(todoInput)
        }
        // **적립 금액이 달라지면 고친 날을 적는다** (288번). 계획선이 그날부터 새 금액을 쓴다. 손잡이를 누르는 동안에는
        // `.task(id:)` 가 앞의 것을 취소하므로 멈춘 자리에서 한 번만 적는다.
        .task(id: contributionStamp) {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            recordContribution()
        }
    }

    /// 가족 월 적립과, 적을 수 있는 때인지 — 달라지면 `recordContribution()` 이 다시 본다.
    private var contributionStamp: String {
        guard let plan = Plan.primary(plans), !plan.isGone else { return "" }
        return [
            plan.id.uuidString,
            "\(plan.effectiveMonthlyContribution(members: members.filter { !$0.isGone }).minorUnits)",
            plan.isUntouched ? "untouched" : "touched",
            plan.contributionStepsRaw.isEmpty ? "empty" : "kept",
            role == .owner ? "owner" : "other",
            isImporting ? "importing" : "idle"
        ].joined(separator: ":")
    }

    /// **가족 월 적립을 이력에 맞춘다** (288번). 관리자 기기에서만 — 계획은 관리자가 정한다. 체험 자료에는 안 적고,
    /// iCloud 에서 받는 중에도 안 적는다(구성원 몫이 반만 온 합계를 "고친 금액" 으로 적지 않게).
    private func recordContribution() {
        guard !trial.isActive, role == .owner, !isImporting else { return }
        let context = Persistence.viewContext
        guard let plan = Plan.primary(context.all(Plan.self)),
              plan.recordContribution(members: context.all(Member.self).filter { !$0.isGone }) else { return }
        Autosave.shared.save(context)
    }

    /// 만기 알림을 정하는 값들 — 어느 계좌의 만기일이 언제인지, 알림에 적히는 이름이 무엇인지, 보관했는지.
    /// 달라지면 알림을 다시 건다.
    ///
    /// **종류도 넣는다** (283번). 알림 제목은 `주인 · 종류` 인데(`TodoNotifications`), 이름을 적어 둔 계좌는
    /// `ownedTitle` 이 그 이름이라 종류만 바꾸면 값이 그대로였다 — 알림이 앱을 새로 켤 때까지 옛 종류로 남았다.
    private var maturityStamp: String {
        accounts
            .filter { !$0.isGone && !$0.isArchived && $0.maturesOn != nil }
            .map { "\($0.id.uuidString):\(Int($0.maturesOn?.timeIntervalSince1970 ?? 0)):\($0.ownedTitle):\($0.kind.rawValue)" }
            .sorted()
            .joined(separator: ",")
    }

    /// 탭 번호를 여기저기 리터럴로 적으면 하나 끼워 넣을 때 조용히 어긋난다.
    enum Tab {
        static let dashboard = 0
        static let assets = 1
        /// 계획 · 만약에 (`AppRoute.planMode` 가 어느 쪽인지 든다).
        static let plan = 2
        static let lookBack = 3
        static let settings = 4
    }

    /// CI 스크린샷이 화면마다 한 장씩 찍을 수 있도록 시작 탭을 실행 인자로 받는다.
    /// `xcrun simctl launch <udid> <bundle> -startTab assets`
    static var initialTab: Int {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-startTab"),
              arguments.indices.contains(index + 1) else { return Tab.dashboard }
        switch arguments[index + 1] {
        case "assets": return Tab.assets
        // `whatif` 는 계획 탭의 `만약에` 쪽에서 연다 (`PlanMode.initial`). `simulation` 은 그 옛 이름이다.
        case "plan", "whatif", "simulation": return Tab.plan
        case "lookback": return Tab.lookBack
        // `more` 는 설정의 옛 이름이다 (281번).
        case "settings", "more": return Tab.settings
        default: return Tab.dashboard
        }
    }
}
