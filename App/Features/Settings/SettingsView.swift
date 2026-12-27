import CloudKit
import Core
import CoreData
import SwiftUI
import UserNotifications

/// **설정 탭** (docs/08-feedback.md 281번 · 2.0 ①) — 예전의 `더보기`.
///
/// `더보기` 는 "나머지 전부" 였다. 2.0 에서 볼 것(회고 · 진단 · 이력 · 지난 기록)은 `돌아보기` 탭으로,
/// 정한 것(운용 원칙 · 인생 이벤트 · 챙길 것)은 `계획` 탭으로 나가고, 여기에는 **앱을 꾸리는 일**만 남았다 —
/// 내보내기 · 알림 · 앱 설정 · 가족 · 동기화 · 실험 · 도움말. 순서는 더보기 때 그대로다.
struct SettingsView: View {
    /// 알림 권한이 꺼져 있나 (99번, F3). 꺼져 있으면 토요일 알림이 조용히 안 온다.
    @State private var notificationsDenied = false
    /// 아직 한 번도 안 물었다 — 체험으로 들어온 사람이 그렇다 (194번 U3).
    @State private var notificationsUndetermined = false

    /// CI 스크린샷이 하위 화면까지 찍을 수 있도록 실행 인자로 밀어 넣는다.
    @State private var refreshNote: String?
    /// 진단 정보 복사 (G5). 눌렀다는 표시를 잠깐 보인다.
    @State private var copiedReport = false
    @Environment(\.managedObjectContext) private var context
    /// 보기 전용 참가자에게는 지우기 줄을 내놓지 않는다.
    @Environment(\.canEdit) private var canEdit
    @State private var path: [Destination] = SettingsView.initialPath

    /// 머리의 윗줄 — `느린 부자 2.1` (294번).
    private static var headerEyebrow: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        return version.map { "느린 부자 " + $0 } ?? "느린 부자"
    }

    enum Destination: Hashable {
        case notifications
        case editGrants
        case planCleanup
        case security
        case export
        case onePagerSettings
        case onePagerPreview
        case dashboardCards
        case eraseAll
        case help
        case whatsNew
        case captureTest
    }

    /// CI 가 스크롤 아래 구역을 찍을 수 있게 하는 갈고리.
    ///
    /// **이게 없어서 한 번 놓쳤다.** 2b 에서 더보기(지금의 설정)에 "가족" 구역을 붙였는데
    /// `08-more.png` 는 화면 맨 위만 찍는다. 새로 만든 것이 스크롤 아래에
    /// 있으면 심판이 못 본다 — 이번 차수에서 배운 사각지대가 또 하나였다.
    private static let scrollTarget: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-scrollTo"),
              index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }()

    /// 공유 존으로 옮기는 중인지 — 아래 띠에 올린다 (169번).
    @State private var sharing = FamilySharing.shared

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
            List {
                // **구역은 동사로 나눈다** (149번). 2.0 에서 `한눈에` · `돌아보기` 는 돌아보기 탭으로,
                // `내가 정한 것` 은 계획 탭으로 나갔다(281번). 남은 구역의 순서는 그대로다.
                // 자료를 앱 밖으로 내는 유일한 줄이라 혼자 둔다.
                Section {
                    NavigationLink(value: Destination.export) {
                        Label("내보내기", systemImage: "square.and.arrow.up")
                    }
                } header: {
                    FormHeader("내보내기")
                }

                Section {
                    if notificationsDenied {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("알림이 꺼져 있습니다", systemImage: "bell.slash")
                                .font(.scaled(13, weight: .medium))
                                .foregroundStyle(Color.loss)
                            // 화면에서는 `목 · 실 · 감` 으로 적는다 (152번 1-5).
                            // `목실감` 은 진단 정보처럼 한 줄에 욱여넣는 곳에서만 쓴다.
                            Text("주간 점검, 목 · 실 · 감, 회고 알림이 오지 않습니다.")
                                .font(.scaled(11.5))
                                .foregroundStyle(Color.muted)
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                Link("설정 앱에서 켜기", destination: url).font(.scaled(12.5))
                            }
                        }
                    }
                    if notificationsUndetermined {
                        Button {
                            Task {
                                _ = await ReviewNotifications.requestAuthorization()
                                let status = await ReviewNotifications.authorizationStatus()
                                notificationsDenied = status == .denied
                                notificationsUndetermined = status == .notDetermined
                            }
                        } label: {
                            Label("알림 허용하기 — 점검 · 회고 알림을 받습니다", systemImage: "bell.badge")
                        }
                    }
                    // **알림은 한 화면에 모은다** (152번 2-2). 예전에는 `주간 점검
                    // 알림` 화면 **안에** 월간 회고 토글이 숨어 있고 목 · 실 · 감은
                    // 딴 화면이었다 — 회고 알림을 끄려면 주간 점검에 들어가야
                    // 한다는 것을 알 길이 없었다.
                    NavigationLink(value: Destination.notifications) {
                        Label("알림", systemImage: "bell")
                    }
                } header: {
                    FormHeader("알림")
                }

                Section {
                    NavigationLink(value: Destination.security) {
                        Label("잠금 · 가리기", systemImage: "lock")
                    }
                    NavigationLink(value: Destination.dashboardCards) {
                        Label("현황판 카드 순서", systemImage: "rectangle.stack")
                    }
                    // **지우기는 내보내기 화면에서 여기로 옮겼다** (152번 2-8).
                    // 백업을 받으러 들어간 화면 맨 아래에 "전부 지우기" 가 있는 것은
                    // 반대 방향의 일이 한 화면에 있는 것이다. 확인 절차는 그대로다.
                    if canEdit {
                        NavigationLink(value: Destination.eraseAll) {
                            Label("데이터 전부 지우기", systemImage: "trash")
                                .foregroundStyle(Color.loss)
                        }
                    }
                } header: {
                    FormHeader("앱 설정")
                }

                FamilyShareSection()
                    .id("family")

                SyncStatusSection()
                    .id("sync")

                // **실험** (docs/25 J3) — 증권사 캡처 읽기 시험. 아무것도 저장하지 않는다.
                Section {
                    NavigationLink(value: Destination.captureTest) {
                        Label("캡처 읽기 시험", systemImage: "text.viewfinder")
                    }
                } header: {
                    FormHeader("실험")
                } footer: {
                    Text("증권사 화면 캡처를 이 기기 안에서 읽어 보기만 합니다. 저장하지 않습니다.")
                }

                Section {
                    NavigationLink(value: Destination.help) {
                        Label("도움말 · 용어집", systemImage: "questionmark.circle")
                    }
                    // 업데이트한 날 한 번 뜨는 안내를 다시 보는 문 (281번 · K19).
                    NavigationLink(value: Destination.whatsNew) {
                        Label("새로워진 것", systemImage: "sparkles")
                    }
                    // 문의 메일 (G2). 주소를 정하기 전에는 줄이 없다.
                    if let url = SupportContact.mailURL(version: Self.versionText) {
                        Link(destination: url) {
                            Label("문의 · 피드백 메일", systemImage: "envelope")
                        }
                    }
                    // 진단 정보 (G5). 문의할 때 붙여 넣는 한 장 — 금액은 없다.
                    Button {
                        Task {
                            UIPasteboard.general.string = await DiagnosticReport.build(in: context)
                            copiedReport = true
                            try? await Task.sleep(for: .seconds(2))
                            copiedReport = false
                        }
                    } label: {
                        Label(copiedReport ? "진단 정보 복사됨" : "진단 정보 복사",
                              systemImage: copiedReport ? "checkmark" : "doc.on.doc")
                    }
                    Text("시세를 외부에서 가져오지 않습니다. 매주 직접 적어 넣는 숫자가 이 앱의 기준입니다.")
                        .font(.scaled(11))
                        .foregroundStyle(Color.faint)
                    // 피드백 때 "몇 번 빌드인지" (100번, A8).
                    LabeledContent("버전", value: Self.versionText)
                        .font(.figure(12))
                        .foregroundStyle(Color.faint)
                } header: {
                    FormHeader("도움말")
                }
            }
            .onAppear {
                guard let target = SettingsView.scrollTarget else { return }
                proxy.scrollTo(target, anchor: .top)
            }
            .task {
                let status = await ReviewNotifications.authorizationStatus()
                notificationsDenied = status == .denied
                notificationsUndetermined = status == .notDetermined
            }
            }
            .tabListMargins()
            .readableWidth()
            .syncRefreshable(note: $refreshNote)
            // 다른 탭과 같은 머리 (294번) — 윗줄은 앱 이름과 판 번호.
            .tabHeader(eyebrow: Self.headerEyebrow, title: "설정")
            .navigationTitle("설정")
            .reportsProgress("공유 존으로 옮기는 중", when: sharing.isMoving)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .notifications: NotificationSettingsView()
                case .editGrants: EditGrantsView()
                case .planCleanup: PlanCleanupView()
                case .security: SecuritySettingsView()
                case .export: ExportView()
                case .onePagerSettings: OnePagerSettingsView()
                case .onePagerPreview: OnePagerPreviewView()
                case .dashboardCards: DashboardCardsView()
                case .eraseAll: EraseAllView()
                case .help: HelpView()
                case .whatsNew: WhatsNewView()
                case .captureTest: CaptureTestView()
                }
            }
        }
    }

    /// CI 스크린샷이 안쪽 화면까지 찍을 수 있도록 실행 인자로 밀어 넣는다. 돌아보기 · 계획으로 나간 화면
    /// (지난 기록 · 진단 · 변경 이력 · 챙길 것 · 운용 원칙)의 인자는 그 탭이 받는다(281번).
    static var initialPath: [Destination] {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-startCaptureTest") { return [.captureTest] }
        // 1페이지는 내보내기 화면 안에 있다. 뒤로 가기가 자연스럽도록 둘 다 쌓는다.
        if arguments.contains("-startOnePager") { return [.export, .onePagerPreview] }
        if arguments.contains("-startExport") { return [.export] }
        if arguments.contains("-startHelp") { return [.help] }
        if arguments.contains("-startNotifications") { return [.notifications] }
        return []
    }

    static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

/// **알림 한 화면** (152번 2-2).
///
/// 예전에는 `주간 점검 알림` 화면 **안에** 월간 회고 토글이 들어 있고
/// 목 · 실 · 감은 더보기의 딴 줄이었다. 회고 알림을 끄려면 주간 점검 화면에
/// 들어가야 한다는 것을 알 길이 없었다 — 이 앱이 거는 알림은 셋뿐이니
/// 한 화면에 나란히 둔다. 권한은 맨 위에서 한 번만 묻는다.
struct NotificationSettingsView: View {
    @AppStorage(ReviewSettings.weekdayKey) private var weekday = ReviewSettings.defaultWeekday
    @AppStorage(ReviewSettings.hourKey) private var hour = ReviewSettings.defaultHour
    @AppStorage(ReviewSettings.minuteKey) private var minute = ReviewSettings.defaultMinute
    @AppStorage(ReviewSettings.followUpKey) private var followUpEnabled = true
    @AppStorage(RetrospectiveNotifications.enabledKey) private var monthlyReminder = true

    // 목 · 실 · 감 (마지막 묶음 1, 선택). 기본은 꺼짐이고 참가자도 자기 기기에서 켠다.
    @AppStorage(DiarySettings.enabledKey) private var diaryEnabled = false
    @AppStorage(DiarySettings.hourKey) private var diaryHour = DiarySettings.defaultHour
    @AppStorage(DiarySettings.minuteKey) private var diaryMinute = DiarySettings.defaultMinute

    @Fetched private var holdings: [Holding]
    @Fetched private var sessions: [ReviewSession]
    @Fetched(sort: \DiaryEntry.day, order: .reverse) private var entries: [DiaryEntry]

    @State private var status: UNAuthorizationStatus = .notDetermined

    private let weekdayNames = ["일", "월", "화", "수", "목", "금", "토"]

    var body: some View {
        Form {
            Section {
                switch status {
                case .authorized, .provisional, .ephemeral:
                    LabeledContent("알림 권한", value: "허용됨")
                case .denied:
                    VStack(alignment: .leading, spacing: 6) {
                        Text("알림이 꺼져 있습니다")
                            .font(.scaled(13, weight: .medium))
                            .foregroundStyle(Color.loss)
                        Text("아래를 켜 두어도 알림이 오지 않습니다. 설정 앱에서 알림을 켜주세요.")
                            .font(.scaled(11.5))
                            .foregroundStyle(Color.muted)
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            Link("설정 열기", destination: url).font(.scaled(12.5))
                        }
                    }
                default:
                    Button("알림 허용하기") {
                        Task {
                            await ReviewNotifications.requestAuthorization()
                            await refresh()
                        }
                    }
                }
            } footer: {
                Text("이 앱은 외부에서 자료를 가져오지 않습니다. 알림이 점검을 시작하는 유일한 계기입니다.")
            }

            Section {
                Picker("요일", selection: $weekday) {
                    ForEach(1...7, id: \.self) { day in
                        Text("\(weekdayNames[day - 1])요일").tag(day)
                    }
                }
                Picker("시각", selection: $hour) {
                    ForEach(5...22, id: \.self) { Text("\($0)시").tag($0) }
                }
                Picker("분", selection: $minute) {
                    ForEach([0, 15, 30, 45], id: \.self) { Text("\($0)분").tag($0) }
                }
                Toggle("다음날 한 번 더 알림", isOn: $followUpEnabled)
            } header: {
                Text("주간 점검")
            } footer: {
                Text("점검일에 적지 않으면 다음날 같은 시각에 한 번만 더 부릅니다. 그것도 놓치면 조용히 넘어갑니다.")
            }

            Section {
                Toggle("매일 알림", isOn: $diaryEnabled)
                if diaryEnabled {
                    Picker("시각", selection: $diaryHour) {
                        ForEach(5...23, id: \.self) { Text("\($0)시").tag($0) }
                    }
                    Picker("분", selection: $diaryMinute) {
                        ForEach([0, 15, 30, 45], id: \.self) { Text("\($0)분").tag($0) }
                    }
                }
            } header: {
                Text("목 · 실 · 감")
            } footer: {
                Text("그 시각 전에 오늘 것을 이미 적었으면 그날은 부르지 않습니다. 알림을 누르면 현황판의 오늘 칸이 열립니다.")
            }

            Section {
                Toggle("매달 1일 회고 알림", isOn: $monthlyReminder)
            } header: {
                Text("월간 회고")
            } footer: {
                Text("매달 1일 오전 9시에 지난달 회고를 열어 보라고 부릅니다 — 얼마를 넣어서 얼마가 자랐는지, 몇 주를 적었는지.")
            }

            // **챙길 것 · 만기 알림도 여기서 말한다** (199번 C10). 따로 오는데 어디서 오는지 이 화면에
            // 없었다. 켜고 끄는 단추는 없다 — 기한을 지우거나 계좌의 만기일을 비우면 오지 않는다.
            Section {
                Text("챙길 것에 기한을 적으면 그 30일 전과 당일 오전 9시에, 계좌에 만기일을 적으면 그 30일 전(이미 30일 안이면 만기 당일) 오전 9시에 알립니다.")
                    .font(.scaled(12))
                    .foregroundStyle(Color.muted)
            } header: {
                Text("챙길 것 · 만기")
            } footer: {
                Text("받고 싶지 않으면 챙길 것의 기한이나 계좌의 만기일을 비우세요.")
            }

            Section {
                Text("알림에 금액을 보여줄지는 [잠금 · 가리기]에서 정합니다. 알림은 잠긴 화면에도 뜹니다.")
                    .font(.scaled(12))
                    .foregroundStyle(Color.muted)
            }
        }
        .readableWidth()
        .navigationTitle("알림")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .onChange(of: weekday) { _, _ in Task { await reschedule() } }
        .onChange(of: hour) { _, _ in Task { await reschedule() } }
        .onChange(of: minute) { _, _ in Task { await reschedule() } }
        .onChange(of: followUpEnabled) { _, _ in Task { await reschedule() } }
        .onChange(of: monthlyReminder) { _, _ in Task { await RetrospectiveNotifications.refresh() } }
        .onChange(of: diaryEnabled) { _, on in
            Task {
                if on, status == .notDetermined {
                    await ReviewNotifications.requestAuthorization()
                }
                await refresh()
            }
        }
        .onChange(of: diaryHour) { _, _ in Task { await refreshDiary() } }
        .onChange(of: diaryMinute) { _, _ in Task { await refreshDiary() } }
    }

    private func refresh() async {
        status = await ReviewNotifications.authorizationStatus()
        await refreshDiary()
    }

    private func refreshDiary() async {
        await DiaryNotifications.refresh(todayWritten: DiaryNotifications.todayWritten(entries))
    }

    private func reschedule() async {
        let input = ReviewScheduling.Input(holdings: holdings, sessions: sessions)
        await ReviewScheduling.refresh(input)
    }
}


/// iCloud 동기화 상태.
///
/// "켜져 있다고 생각했는데 아니었다"가 이 앱에서 제일 위험한 상태다. 몇 달치
/// 기록이 백업되고 있는 줄 알았는데 아니면 되돌릴 방법이 없다. 그래서 저장소가
/// 실제로 열린 모드와 iCloud 계정 상태를 둘 다 보여 준다.
struct SyncStatusSection: View {
    @State private var accountStatus: CKAccountStatus?
    @State private var monitor = CloudKitSyncMonitor.shared
    @State private var autosave = Autosave.shared

    var body: some View {
        Section {
            LabeledContent("저장 방식") {
                Text(modeLabel)
                    .font(.scaled(13, weight: .medium))
                    .foregroundStyle(modeColor)
            }
            // **기기에 쓰는 것부터가 먼저다.** iCloud 로 올라가느냐 이전에,
            // 이 기기에 저장이 되고 있느냐가 먼저다. 1b-2 에서 자동 저장이
            // 조용히 사라진 적이 있어(Autosave 참고) 여기에 내놓는다.
            if let failure = autosave.lastFailure {
                VStack(alignment: .leading, spacing: 4) {
                    Text("저장 실패")
                        .font(.scaled(11, weight: .semibold))
                        .foregroundStyle(Color.muted)
                    Text(failure)
                        .font(.scaled(11))
                        .foregroundStyle(Color.loss)
                        .textSelection(.enabled)
                }
            }
            // 계정 상태는 **어느 모드에서나** 본다. 못 붙었을 때야말로
            // 계정이 문제인지 아닌지가 갈림길이다.
            //
            // 인메모리(미리보기)에서만 뺀다. 거기서는 물어보지 않으므로
            // **"확인 중" 에서 영영 멈춘다** — 이 앱에서 제일 싫어하는
            // 종류의 문구다. 안 물어볼 것이면 내놓지도 않는다.
            if Persistence.mode != .inMemory {
                LabeledContent("iCloud 계정", value: accountLabel)
            }
            if case .cloudKit = Persistence.mode {
                // **여기가 진짜 답이다.** 위의 둘이 초록이어도 밀어 넣기가
                // 전부 실패하고 있을 수 있다. 마지막 내보내기가 성공했는지를
                // 봐야 "정말 백업되고 있나" 에 답할 수 있다.
                attemptRow("마지막 내보내기", monitor.lastExport)
                attemptRow("마지막 가져오기", monitor.lastImport)
                if let at = autosave.lastSaveAt {
                    LabeledContent("마지막 저장", value: at.formatted(date: .omitted, time: .shortened))
                }
                // **최근 실패는 전부 보인다** (165번). 예전에는 마지막 한 번만
                // 보여서, 실패 뒤에 다른 기록이 성공하면 실패가 사라졌다.
                // 길게 눌러 복사된다 — 맥 없는 이 저장소에서 유일한 단서다.
                let failures = monitor.recentFailures
                if !failures.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("최근 실패 \(failures.count)건 (이번 실행)")
                            .font(.scaled(11, weight: .semibold))
                            .foregroundStyle(Color.muted)
                        ForEach(Array(failures.prefix(3).enumerated()), id: \.offset) { _, failure in
                            // 뒤에 같은 종류가 성공했으면 함께 적고 색을 낮춘다 (193번 A).
                            let after = monitor.successAfter(failure)
                            Text("\(failure.kind.label) \(failure.endedAt.formatted(date: .omitted, time: .shortened)) — \(failure.failure ?? "이유 없음")"
                                 + (after.map { " → 그 뒤 \(failure.kind.label) 성공 \($0.formatted(date: .omitted, time: .shortened))" } ?? ""))
                                .font(.scaled(11))
                                .foregroundStyle(after == nil ? Color.loss : Color.muted)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            // **못 붙었으면 왜 못 붙었는지 그대로 보여 준다.**
            //
            // 이 값은 처음부터 `Mode.localOnly(reason:)` 이 들고 있었는데
            // 화면에 내놓지 않고 있었다. 그래서 4차 1c 에서 "안 붙었다" 는
            // 것만 알고 이유는 못 알아, 맥 없는 이 저장소에서 유일하게
            // 남은 길인 **사용자가 읽어서 알려 주는 것**조차 막혀 있었다.
            //
            // 길게 누르면 복사된다 (`.textSelection`).
            if case .localOnly(let reason) = Persistence.mode {
                VStack(alignment: .leading, spacing: 4) {
                    Text("붙지 못한 이유")
                        .font(.scaled(11, weight: .semibold))
                        .foregroundStyle(Color.muted)
                    Text(reason)
                        .font(.scaled(11))
                        .foregroundStyle(Color.loss)
                        .textSelection(.enabled)
                }
            }
        } header: {
            FormHeader("동기화")
        } footer: {
            Text(footer)
        }
        .task {
            // 인메모리(미리보기)에서만 건너뛴다. 못 붙은 경우에도 물어봐야
            // 계정 탓인지 아닌지를 가른다.
            guard Persistence.mode != .inMemory else { return }
            accountStatus = try? await CKContainer(identifier: Persistence.cloudKitContainerID)
                .accountStatus()
        }
    }

    /// 한 번의 시도를 한 줄로. 아직 없으면 "아직 없음" 이라고 적는다 —
    /// 빈칸으로 두면 성공한 것처럼 읽힌다.
    @ViewBuilder
    private func attemptRow(_ title: String, _ attempt: CloudKitSyncMonitor.Attempt?) -> some View {
        LabeledContent(title) {
            if let attempt {
                Text(attempt.succeeded ? "성공" : "실패")
                    .font(.scaled(13, weight: .medium))
                    .foregroundStyle(attempt.succeeded ? Color.gain : Color.loss)
            } else {
                Text("아직 없음")
                    .font(.scaled(13))
                    .foregroundStyle(Color.muted)
            }
        }
    }

    private var modeLabel: String {
        switch Persistence.mode {
        case .cloudKit: return "iCloud 동기화"
        case .localOnly: return "이 기기에만 저장"
        case .inMemory: return "임시 (미리보기)"
        }
    }

    private var modeColor: Color {
        switch Persistence.mode {
        // iCloud 모드여도 로그인이 안 됐으면 동기화가 없다 — 초록으로 안심시키지 않는다 (194번 U1).
        case .cloudKit: return accountStatus == .noAccount || accountStatus == .restricted ? .loss : .gain
        case .localOnly: return .loss
        case .inMemory: return .muted
        }
    }

    private var accountLabel: String {
        switch accountStatus {
        case .available: return "연결됨"
        case .noAccount: return "로그인 안 됨"
        case .restricted: return "제한됨"
        case .couldNotDetermine: return "확인 불가"
        case .temporarilyUnavailable: return "일시적으로 사용 불가"
        case nil: return "확인 중"
        @unknown default: return "알 수 없음"
        }
    }

    private var footer: String {
        switch Persistence.mode {
        case .cloudKit where accountStatus == .available:
            // 계정이 붙었다고 동기화가 되는 것은 아니다. 위의 **마지막
            // 내보내기**가 성공이어야 정말 올라간 것이다.
            return "기록이 iCloud 개인 데이터베이스에 저장됩니다. 애플도 내용을 볼 수 없습니다. 실제로 올라갔는지는 위의 마지막 내보내기로 확인하세요 — 계정이 붙어 있어도 밀어 넣기가 실패할 수 있습니다."
        case .cloudKit:
            return "설정 앱에서 iCloud에 로그인해야 동기화됩니다. 그전까지는 이 기기에만 저장됩니다."
        case .localOnly:
            return "iCloud를 붙이지 못했습니다. 기록은 이 기기에만 있고, 앱을 지우면 사라집니다. 앱을 다시 켜면 한 번 더 시도합니다."
        case .inMemory:
            return "가상 데이터입니다. 앱을 끄면 사라집니다."
        }
    }
}
