import Core
import CoreData
import SwiftUI

struct DashboardView: View {
    // 금액 가리기는 UserDefaults 를 직접 읽는다. 여기서 @AppStorage 로 한 번
    // 더 붙잡아야 토글한 순간 이 화면이 다시 그려진다.
    @AppStorage(AmountPrivacy.key) private var hideAmounts = false
    // 알림의 요일 · 시각 (195번 후속) — 설정에서 바꾸면 그 자리에서 다시 그린다. 지켜보지 않으면
    // 현황판은 탭을 오가도 살아 있어서 "토요일 10.10" 이 그대로 남았다.
    @AppStorage(ReviewSettings.weekdayKey) private var reviewWeekday = ReviewSettings.defaultWeekday
    @AppStorage(ReviewSettings.hourKey) private var reviewHour = ReviewSettings.defaultHour
    @AppStorage(ReviewSettings.minuteKey) private var reviewMinute = ReviewSettings.defaultMinute
    // 주간 점검은 **숫자를 적어 넣는** 화면이라 보기 전용이면 열 이유가 없다.
    @Environment(\.canEdit) private var canEdit
    @Environment(\.canManageHousehold) private var canManageHousehold
    @Environment(\.self) private var environment
    /// 당겨서 새로고침의 결과 한 줄 (73번).
    @State private var refreshNote: String?

    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @Fetched private var holdings: [Holding]
    @Fetched private var sessions: [ReviewSession]
    @Fetched(sort: \Snapshot.weekAnchor) private var snapshots: [Snapshot]
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched(sort: \CashEvent.date) private var cashEvents: [CashEvent]
    @Fetched private var accounts: [Account]
    @Fetched(sort: \IncomeStream.sortIndex) private var incomes: [IncomeStream]
    @Fetched(sort: \UserMilestone.year) private var userMilestones: [UserMilestone]
    @Fetched(sort: \DiaryEntry.day, order: .reverse) private var diary: [DiaryEntry]
    @Fetched(sort: \ChangeLog.at, order: .reverse) private var logs: [ChangeLog]
    @Fetched(sort: \Principle.order) private var principles: [Principle]
    @Fetched(sort: \TodoItem.sortIndex) private var todos: [TodoItem]

    @State private var completedToShow: ReviewSession?
    /// 로드맵 정거장을 누르면 그 시점의 분해 시트 (85번).
    @State private var selectedStop: RoadmapStrip.Stop?
    /// 인생 이벤트 카드에서 누른 줄 — `계획 → 인생 이벤트` 와 같은 폼을 연다 (218번).
    @State private var editingMilestone: UserMilestone?
    /// **마지막으로 끝난 궤적 계산** (157번). 예전에는 `projection` 이 계산
    /// 프로퍼티라, 본문에서 참조하는 자리마다 30년치를 처음부터 다시 굴렸다 —
    /// 그런 자리가 아홉 군데였고, 계획선까지 더하면 한 번 그릴 때 열한 번이었다.
    /// 스크롤 한 번, 값 하나 고칠 때마다 그만큼 돌았다.
    @State private var projected: ProjectionResult?
    /// 계획선도 같다. 여기 한 번만 굴린다.
    @State private var planProjected: ProjectionResult?
    /// 진단 요약도 본문 밖에서 (166번). 계획 한 칸이 바뀔 때마다 — 이 탭이
    /// 화면에 없어도 — 본문 안에서 여섯 규칙을 다시 돌리고 있었다.
    @State private var diagnosis: DiagnosticsResult?
    /// 기간은 궤적 차트가 들고 있다 — 구성원 궤적과 같은 값을 나눠 쓴다
    /// (docs/08-feedback.md 31번). 여기서는 범례를 그릴지 판단하려고 읽는다.
    @AppStorage(TrajectoryChart.spanKey) private var chartSpan: TrajectoryChart.Span = .retirement
    /// 카드 순서와 숨김 (83번, C6). 여기서 읽어야 설정을 바꾼 순간 다시 그려진다.
    @AppStorage(DashboardCard.orderKey) private var cardOrderRaw = ""
    @AppStorage(DashboardCard.hiddenKey) private var hiddenCardsRaw = ""
    /// **이번 달 적립을 이 달에 열어 봤나** (282번) — 열어 본 순간 `지금 할 일` 의 그 줄이 사라지게 여기서 쥔다.
    @AppStorage(ContributionSeen.key) private var contributionSeenMonth = ""
    /// `조금 더 지켜봅니다` 로 미뤄 둔 날 (292번).
    @AppStorage(ContributionFollow.snoozeKey) private var contributionSnoozedUntil = 0.0
    /// 이 기기에서 끝까지 넘겨 본 결산의 해 (283번) — `지금 할 일` 의 결산 줄이 이것으로 꺼진다.
    @AppStorage(YearEndSeen.key) private var yearEndSeenYear = 0
    /// 세제혜택 고려 (279번) — 자산 탭의 한 줄과 같은 방식으로 나눈 몫을 읽는다.
    @AppStorage(ContributionMode.key) private var contributionTaxFirst = true
    /// 연말에 아직 채움 표시가 없는 연금 계좌 (282번) — 진단과 같은 자리(`runProjections`)에서 한 번 잰다.
    @State private var yearEndLimit: Diagnostics.YearEndLimit?

    private var visibleCards: [DashboardCard] {
        let hidden = DashboardCard.hidden(from: hiddenCardsRaw)
        return DashboardCard.order(from: cardOrderRaw).filter { !hidden.contains($0) }
    }

    private var rollup: Rollup {
        ValuationCache.shared.familyRollUp(holdings)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header

                    if members.isEmpty {
                        // "아직 없는 것" 과 "아직 안 온 것" 은 다른 화면이다 (53번).
                        if SyncLoadingHint.shouldShow {
                            // 오늘 한 줄은 자산이 없어도 쓴다 (마지막 묶음 1).
                            DiaryCard()
                            SyncLoadingHint()
                        } else {
                            // 빈 화면의 단추 하나 대신 세 걸음을 세운다 (285번 · K20) — 처음 여는 화면의 맨 위다.
                            startCard
                            DiaryCard()
                        }
                    } else {
                        // **처음 쓰는 집** — 기록이 하나도 없는 동안만 맨 위에 (285번). 걸음을 정하는 것은 관리자다.
                        if startState.isVisible, canManageHousehold { startCard }
                        // **순서는 사용자가 정한다** (83번). 기본은 목·실·감이 맨 위 —
                        // 매일 여는 첫 화면에서 처음 만나는 것이 오늘 한 줄이어야
                        // 매일 쓴다 (마지막 묶음 1).
                        ForEach(visibleCards) { card in
                            cardView(card)
                        }
                    }
                    Color.clear.frame(height: 28)
                }
            }
            .fullScreenCover(item: $completedToShow) { session in
                ReviewCompleteView(session: session)
            }
            .sheet(item: $selectedStop) { stop in
                if let plan, let projection {
                    RoadmapStopSheet(stop: stop, plan: plan, projection: projection,
                                     members: members, rollup: rollup)
                }
            }
            // 새 화면을 만들지 않는다 — 입력하는 곳과 같은 폼 하나 (218번, 168번 정책).
            .sheet(item: $editingMilestone) { milestone in
                MilestoneEditView(milestone: milestone).saveFailureBand()
            }
            // 넓은 화면에서 카드가 끝에서 끝까지 늘어나지 않게 (161번).
            .readableWidth()
            // 앱의 한 가지 바탕 (35번). 예전에는 여기만 `canvas` 라
            // 다른 탭과 검정이 달랐다.
            .background(Color.ground)
            .syncRefreshable(note: $refreshNote)
            .navigationBarHidden(true)
            .task(id: projectionKey) {
                await runProjections(projectionKey)
            }
            .task {
                // 완료 화면은 11번 눌러야 도달하므로 CI 스크린샷이 찍을 수 없다.
                // 실행 인자로 마지막 점검 결과를 바로 띄운다.
                if ProcessInfo.processInfo.arguments.contains("-showReviewComplete") {
                    completedToShow = sessions
                        .filter(\.isComplete)
                        .max { $0.weekAnchor < $1.weekAnchor }
                }
            }
        }
    }

    @ViewBuilder
    private func cardView(_ card: DashboardCard) -> some View {
        // **소제목은 하나의 꼴이다** (89번). 카드마다 제목 글꼴이 달랐다 —
        // 목·실·감은 카드 안에, 총자산은 자간 넓힌 작은 글자로. 전부
        // `sectionHeader` 로 세운다.
        switch card {
        case .principle:
            principleCard
        case .diary:
            sectionHeader("오늘의 목 · 실 · 감", trailing: DiaryCard.dayText(Calendar.app.startOfDay(for: .now)))
            DiaryCard(embedsTitle: false)
        case .hero:
            hero
        case .weekly:
            nowCard
        case .attribution:
            attribution
        case .monthly:
            monthlyCard
        case .roadmap:
            roadmap
        case .lifeEvents:
            lifeEvents
        case .trajectory:
            trajectory
        case .diagnostics:
            diagnosticsStrip
            alerts
        case .members:
            memberBreakdown
        case .totals:
            totals
        }
    }

    private var completedAnchors: [Date] {
        sessions.filter(\.isComplete).map(\.weekAnchor)
    }

    private var streak: Int {
        ReviewWeek.streak(completedAnchors: completedAnchors, asOf: .now)
    }

    private var familyDidReviewThisWeek: Bool {
        let anchor = ReviewWeek.anchor(for: .now)
        return completedAnchors.contains { ReviewWeek.isSameWeek($0, anchor) }
    }

    /// **내가 적을 수 있는데 이번 주 아직 안 적힌 종목** (docs/09 4단계 정책).
    /// 넷이 각자 제 몫을 적으므로, 가족 기록이 있어도 내 몫이 남았으면 카드는
    /// 아직 "완료" 가 아니다. 남이 적어 준 것은 남은 것으로 세지 않는다.
    private var myPendingCount: Int {
        let anchor = ReviewWeek.anchor(for: .now)
        return holdings.filter {
            $0.isDue()
                && environment.mayEdit($0.account?.owner)
                && ($0.lastEnteredAt ?? .distantPast) < anchor
        }.count
    }

    private var didReviewThisWeek: Bool {
        familyDidReviewThisWeek && (!canEdit || myPendingCount == 0)
    }

    /// **계획 제목이다, 앱 이름이 아니다** (164번). 예전에는 글자가 박혀 있어
    /// 1페이지 문서 설정에서 제목을 바꿔도 여기는 영영 그대로였다 — 설계 문서는
    /// "사용자가 바꿀 수 있는 값" 이라고 적어 뒀는데 구현이 갈려 있었다.
    private var planTitle: String {
        let title = plan?.title ?? ""
        return title.isEmpty ? "우리 가족 노후자금 준비" : title
    }

    private var header: some View {
        // 자간 벌린 9pt `느 린 부 자` 와 그 아래 굵은 검은 줄은 종이의 머리였다(217번 D2 · D4).
        // 앱 이름은 브랜드 색 한 줄, 계획 제목은 큰 제목으로.
        VStack(alignment: .leading, spacing: 4) {
            Text("느린 부자")
                .font(.scaled(12, weight: .semibold))
                .foregroundStyle(Color.brand)
            Text(planTitle)
                .font(.scaled(24, weight: .bold))
                .foregroundStyle(Color.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 혼자 쓰면 "가족" 이 어색하다 (docs/10 §3-2).
            sectionHeader(members.count > 1 ? "가족 총자산" : "총자산")
            VStack(alignment: .leading, spacing: 0) {
            Text(Won.abbreviated(rollup.netWorth, suffix: "원"))
                .font(.figure(38, weight: .semibold))
                .foregroundStyle(Color.ink)
                // 숫자가 바뀌면 자리 숫자만 넘어간다 — 조용한 움직임 (원칙 8, 217번 2차).
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.35), value: rollup.netWorth.minorUnits)
            if !rollup.liabilities.isZero {
                Text("자산 \(Won.abbreviated(rollup.assets)) · 부채 \(Won.abbreviated(rollup.liabilities))")
                    .font(.scaled(12))
                    .foregroundStyle(Color.muted)
                    .padding(.top, 9)
            }
            // **계획선 위인가 아래인가** (docs/08-feedback.md 37번).
            // 총액만 보면 하락장에 앱을 열 이유가 없다. `계획보다 위` 라는
            // 사실은 총액이 줄어도 남는다 — 그 한 줄이 토요일마다 앱을 여는
            // 이유가 된다. 로드맵 M2 의 완료 기준이 이 줄이다.
            if let gap = planGap {
                // 금액 옆에 **계획선 위의 자리**를 함께 적는다 (284번 · K10) — `· 약 4개월 앞`.
                Text(gap.textWithLead)
                    .font(.figure(13, weight: .medium))
                    .foregroundStyle(gap.isAhead ? Color.gain : Color.loss)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            }
            .padding(.horizontal, Card.inset)
            .padding(.vertical, 18)
            .cardSurface()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 지금 할 일 (282번 · K2)

    /// **지금 할 일 — 한 장** (282번, 12-16 사용자: "권장안대로"). 따로 있던 `이번 주 점검` 과 `챙길 것`(172번) 카드를
    /// 합치고, 달마다(이번 달 적립) · 해마다(올해 한도 · 계획 다시 보기) 돌아오는 일을 같은 자리에 올린다.
    ///
    /// **새로 적는 것은 없다** — 이미 있는 계산을 한곳에 모았다(168번 정책). 해당하는 줄만 뜬다.
    /// `이번 주 점검` 줄은 늘 있다 — 루틴으로 되돌리는 자리다(설계 2.2.0). 상태와 단추는 예전 카드 그대로.
    @ViewBuilder
    private var nowCard: some View {
        let due = NowItems.due(todos: todos, accounts: accounts)
        // 이번 달에 한 번 열어 봤으면 그 달에는 다시 부르지 않는다 — 셈도 하지 않는다.
        let shares = ContributionSeen.isSeen(contributionSeenMonth) ? []
            : NowItems.shares(members: members, plan: plan, taxFirst: contributionTaxFirst)
        let planYears = PlanTrack.yearsSincePlanReview(plan)
        let closing = closingYearEnd
        // 머리글의 `n건` — 아직 할 것만 센다. 끝낸 점검 · 적을 수 없는 사람의 점검 줄은 세지 않는다.
        // (참 · 거짓을 모아 세는 꼴로 둔다 — `? 1 : 0` 을 다섯 번 더하면 형 검사가 느려진다.)
        // 계획보다 덜 넣는 중 (292번) — 줄과 같은 판정을 한 번만 읽는다.
        let under = contributionDeviation.flatMap { $0.isUnder ? $0 : nil }
        let pending: [Bool] = [canEdit && !didReviewThisWeek, !shares.isEmpty, yearEndLimit != nil, planYears != nil,
                               closing != nil, under != nil]
        let count = due.count + pending.filter { $0 }.count

        sectionHeader("지금 할 일", trailing: count > 0 ? "\(count)건" : "")
        VStack(spacing: 0) {
            weeklyRow

            // **한 해 결산 · 새해 계획** (283번 · K4) — 그해의 마지막 점검을 끝낸 뒤부터 1월 31일까지.
            // 끝까지 넘겨 보면 이 기기에서는 사라진다. 그 철의 일이라 점검 바로 아래에 둔다.
            if let closing {
                nowRule
                nowRow(icon: "flag.checkered", title: "\(closing.year)년 결산 · 새해 계획",
                       detail: "한 해를 넘겨 보고 새해 계획을 맞춥니다") {
                    AppRoute.shared.yearEnd = closing
                }
            }

            // **이번 달 적립** (278 · 279번) — 달이 바뀌면 뜨고, 한 번 열어 보면 그 달에는 사라진다.
            if !shares.isEmpty {
                nowRule
                nowRow(icon: "wonsign.circle", title: "이번 달 적립", detail: NowItems.shareText(shares)) {
                    // 열어 본 것으로 적는 일은 시트가 뜰 때 한다(`ContributionPlanView`) — 못 열었으면 줄이 남아야 한다.
                    AppRoute.shared.wantsContribution = true
                    AppRoute.shared.selectedTab = RootView.Tab.assets
                }
            }

            // **챙길 것 · 계좌 만기** — 30일 안이거나 지난 것, 가까운 것부터 셋. 만기는 여기 처음 올라온다(282번) —
            // 예전에는 `챙길 것` 목록 · 1페이지 · 알림에만 있었다.
            ForEach(due.prefix(3)) { item in
                nowRule
                nowRow(icon: item.icon, title: item.title, trailing: item.text, isLate: item.isLate) {
                    // **만기 줄은 자산 탭으로** (288번) — 만기 알림을 눌렀을 때와 같은 곳이다. 만기일은 계좌에서 고친다.
                    // 챙길 것 목록의 `다가오는 만기` 는 읽기만 하는 줄이라, 거기로 보내면 할 수 있는 것이 없었다.
                    if item.isMaturity {
                        AppRoute.shared.selectedTab = RootView.Tab.assets
                    } else {
                        openTodos()
                    }
                }
            }
            if due.count > 3 {
                nowRule
                Button { openTodos() } label: {
                    HStack(spacing: 12) {
                        Color.clear.frame(width: Font.scaledLength(24), height: 1)
                        Text("챙길 것 외 \(due.count - 3)건")
                            .font(.scaled(12))
                            .foregroundStyle(Color.muted)
                        Spacer(minLength: 8)
                        nowChevron
                    }
                    .padding(.horizontal, Card.inset)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            // **올해 한도** — 10 ~ 12월에 채움 표시가 없는 IRP · 연금저축이 있을 때. 자산 진단의 `세제혜택 계좌` 가
            // `주의` 인 때와 같은 판정이다(`Diagnostics.yearEndLimit`).
            if let limit = yearEndLimit {
                nowRule
                nowRow(icon: "hourglass",
                       title: "올해 한도 — " + limit.kinds.map(\.label).joined(separator: " · "),
                       detail: "올해가 \(limit.monthsLeft)달 남았습니다") {
                    AppRoute.shared.wantsDiagnostics = true
                    AppRoute.shared.selectedTab = RootView.Tab.lookBack
                }
            }

            // **계획보다 덜 넣는 중** (292번) — `계획` 탭의 `실제 넣는 금액` 에 계획보다 적게 적어 둔 동안. 계획은 그대로
            // 두고 따라가게 하는 줄이다. 여섯 달이 넘으면 글이 "정할 때입니다" 로 바뀌고, 그 화면이 한 번 묻는다.
            if let deviation = under {
                nowRule
                nowRow(icon: "arrow.down.right.circle", title: ContributionFollow.title(deviation),
                       detail: ContributionFollow.detail(
                           deviation, asksReview: ContributionFollow.asksReview(deviation, snoozedUntil: contributionSnoozedUntil))) {
                    AppRoute.shared.wantsActualContribution = true
                    AppRoute.shared.selectedTab = RootView.Tab.plan
                }
            }

            // **계획 다시 보기** (43번) — 계획을 마지막으로 고친 지 1년이 넘었을 때. 주간 점검은 숫자를 적는 일이고
            // 기대수익률 · 물가 · 목표 금액은 그대로 20년을 간다 — 한 해에 한 번은 가정을 다시 본다.
            if let years = planYears {
                nowRule
                nowRow(icon: "calendar.badge.clock", title: "계획 다시 보기",
                       detail: "\(years)년째 안 고쳤습니다 · 기대수익률 · 물가 · 목표 금액") {
                    // `만약에` 를 보던 채였어도, 챙길 것을 열어 둔 채였어도 계획 맨 앞으로 연다 (281 · 288번) —
                    // 가정을 다시 보라는 줄이다.
                    AppRoute.shared.openPlan()
                }
            }
        }
        // 바탕(`ground`) 위 둥근 카드 한 장 (35 · 217번).
        .cardSurface()
    }

    /// **지금 닫을 해의 결산** (283번) — 창이 열려 있고(그해 마지막 점검 뒤 ~ 1월 31일), 넘겨 볼 숫자가 있고,
    /// 이 기기에서 아직 끝까지 안 넘겼을 때. 닫는 때가 아니면(2 ~ 11월 · 그해 마지막 점검 전) 스냅샷은 훑지 않는다.
    private var closingYearEnd: YearEndRoute? {
        guard let year = YearEndClosing.closingYear(sessions: sessions),
              !YearEndSeen.isSeen(yearEndSeenYear, year: year),
              YearEndClosing.hasFigures(year: year, snapshots: snapshots) else { return nil }
        return YearEndRoute(year: year, isClosing: true)
    }

    /// 챙길 것 줄과 `챙길 것 외 n건` 은 `계획` 탭의 챙길 것 목록으로 간다 (172 · 281번). 만기 줄은 자산 탭이다 (288번).
    private func openTodos() {
        AppRoute.shared.wantsTodos = true
        AppRoute.shared.selectedTab = RootView.Tab.plan
    }

    /// 이번 주 점검 줄. **줄 어디를 눌러도 연다** (199번 C6) — 매주 누르는 자리다.
    private var weeklyRow: some View {
        HStack(spacing: 12) {
            Image(systemName: didReviewThisWeek ? "checkmark.circle.fill" : "calendar")
                .font(.scaled(17, weight: .regular))
                .foregroundStyle(didReviewThisWeek ? Color.gain : Color.brand)
                .frame(width: Font.scaledLength(24))

            VStack(alignment: .leading, spacing: 2) {
                Text("이번 주 점검")
                    .font(.scaled(14, weight: .semibold))
                    .foregroundStyle(Color.ink)
                // 상태 · 연속 기록을 한 줄로 — 좁으면 두 줄로 꺾인다.
                Text("\(weeklyTitle) · \(weeklySubtitle)")
                    .font(.scaled(11.5))
                    .foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)

            // 끝낸 주에도 **다시 열 수 있다** (90번). 정책은 "뒤에 끝낸 사람이
            // 갱신" 이라 저장 쪽은 처음부터 재입력을 받았는데, 입구만 없었다.
            if canEdit {
                Button {
                    // 창은 RootView 가 탭 바깥에서 띄운다 (199번 C4 — 아이패드를 돌려도 안 닫히게).
                    AppRoute.shared.showReview = true
                } label: {
                    // 주 단추는 채운 캡슐, 끝낸 주는 옅은 캡슐(217번, 원칙 6).
                    Text(didReviewThisWeek ? "다시 열기" : "지금 입력")
                        .font(.scaled(13, weight: .semibold))
                        .foregroundStyle(didReviewThisWeek ? Color.brand : Color.onBrand)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(didReviewThisWeek ? Color.brandSoft : Color.brand, in: Capsule())
                        // 단추 모양은 그대로, 누르는 자리만 넓힌다 (199번 C6).
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
            }
        }
        .padding(.horizontal, Card.inset)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { if canEdit { AppRoute.shared.showReview = true } }
    }

    /// 누르는 줄 하나 — 아이콘 · 제목(아래 한 줄) · 오른쪽 글 · 꺾쇠.
    private func nowRow(icon: String, title: String, detail: String? = nil, trailing: String = "",
                        isLate: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.scaled(16, weight: .regular))
                    .foregroundStyle(Color.brand)
                    .frame(width: Font.scaledLength(24))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.scaled(14, weight: .semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                    if let detail {
                        Text(detail)
                            .font(.figure(11.5))
                            .foregroundStyle(Color.muted)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                if !trailing.isEmpty {
                    Text(trailing)
                        .font(.figure(12))
                        .foregroundStyle(isLate ? Color.loss : Color.muted)
                        .fixedSize()
                }
                nowChevron
            }
            .padding(.horizontal, Card.inset)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var nowChevron: some View {
        Image(systemName: "chevron.right")
            .font(.scaled(11, weight: .semibold))
            .foregroundStyle(Color.faint)
    }

    /// 줄 사이에만 긋는다 — 글이 시작하는 자리부터 (217번).
    private var nowRule: some View {
        Rectangle().fill(Color.rule).frame(height: 1)
            .padding(.leading, Card.inset + Font.scaledLength(24) + 12)
    }

    /// 줄 제목이 "이번 주 점검" 을 이미 말하므로 여기는 상태만 (89번).
    private var weeklyTitle: String {
        if didReviewThisWeek { return "점검 완료" }
        if familyDidReviewThisWeek { return "내 몫 \(myPendingCount)건 남음" }
        // 적을 수 없는 사람에게 D-3 을 들이밀지 않는다. 재촉으로만 읽힌다.
        if !canEdit { return "기록 대기 중" }
        // 알림에 정한 요일을 따른다 (194번 U4).
        let days = ReviewSettings.daysUntilReviewDay(weekday: reviewWeekday)
        return days == 0 ? "오늘이 점검일입니다" : "\(ReviewSettings.dayName(reviewWeekday))까지 D-\(days)"
    }

    private var weeklySubtitle: String {
        if streak == 0 {
            let day = ReviewSettings.dayName(reviewWeekday)
            return canEdit ? "매주 \(day) \(ReviewSettings.clockText(hour: reviewHour, minute: reviewMinute))에 알려드립니다"
                : "관리자가 매주 \(day)에 적습니다"
        }
        return "\(streak)주 연속 기록 중"
    }

    /// 경고는 목록 안에 묻으면 스크롤해야 보인다. 현황판 위쪽에 올린다 (설계 2.2.4).
    @ViewBuilder
    private var alerts: some View {
        let violations = holdings.filter(\.violatesPFIC)
        if !violations.isEmpty {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.scaled(13, weight: .medium))
                    .foregroundStyle(Color.loss)
                VStack(alignment: .leading, spacing: 2) {
                    Text("세적 제약 — 한국 상장 ETF \(violations.count)건")
                        .font(.scaled(12, weight: .medium))
                        .foregroundStyle(Color.ink)
                    Text(violations.map(\.name).joined(separator: " · ") + " · PFIC 대상")
                        .font(.scaled(11))
                        .foregroundStyle(Color.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Card.inset)
            .padding(.vertical, 12)
            .cardSurface(.alertSoft)
            .padding(.top, 10)
        }
    }

    // MARK: - 얼마 넣어서 얼마 자랐나 (docs/08-feedback.md 82번, C1)

    private struct AttributionRow: Identifiable {
        let id: String
        let label: String
        let split: ChangeAttribution?
        /// 이 줄의 넣은 돈에 든 목돈 (213번).
        var lumps: [LumpNote] = []
    }

    /// 넣은 돈에 든 목돈 하나 — 이름과 날짜만. 금액은 위 칸에 이미 들어 있고, 적지 않으면 가리기와 부딪히지 않는다.
    private struct LumpNote: Hashable {
        let id: UUID
        let label: String
        let date: Date
    }

    /// **기록끼리 견준다.** 끝은 마지막 점검의 스냅샷, 시작은 그 창 앞의 마지막
    /// 스냅샷이다. 지금 값(종목 현재값)을 끝으로 쓰면 아직 안 적은 주에 "적립은
    /// 깔렸는데 증감은 0" 이 되어 수익이 가짜로 음수가 된다.
    private var attributionRows: [AttributionRow] {
        guard let plan, let latest = snapshots.last else { return [] }
        let calendar = Calendar.app
        // 그때그때의 금액으로 센다 (292번) — 금액을 올려도 지난 줄은 그대로고, 실제 넣는 금액을 적어 두었으면 그 금액으로.
        let schedule = plan.contributionSchedule(members: members, calendar: calendar)
        let end = Money(minorUnits: latest.netWorthMinor, currency: .krw)

        func row(_ label: String, before boundary: Date) -> AttributionRow {
            guard latest.weekAnchor >= boundary else { return AttributionRow(id: label, label: label, split: nil) }
            // 기간 앞 기록이 없으면(첫해 · 첫 달) **기간 안 첫 기록부터** 센다 (199번 C8). 예전에는
            // 12주를 적은 사람에게도 "올해 · 기록 없음" 이라 했다 — 1월 1일 전 기록이 없다는 까닭으로.
            let before = snapshots.filter { $0.weekAnchor < boundary }.max { $0.weekAnchor < $1.weekAnchor }
            let firstInside = snapshots
                .filter { $0.weekAnchor >= boundary && $0.weekAnchor < latest.weekAnchor }
                .min { $0.weekAnchor < $1.weekAnchor }
            guard let base = before ?? firstInside
            else { return AttributionRow(id: label, label: label, split: nil) }
            // 기간 앞 기록이 경계보다 **2주 넘게 앞이면** 그 날짜도 적는다 (201번). 9월 말 기록에서
            // 센 수치가 "올해" 라고만 나와 1월부터의 수치로 읽혔다. 해가 다르면 연도까지 적는다.
            let farBefore = before.map { boundary.timeIntervalSince($0.weekAnchor) > 14 * 86_400 } ?? false
            let sameYear = calendar.isDate(base.weekAnchor, equalTo: latest.weekAnchor, toGranularity: .year)
            let baseText = sameYear ? DateText.short(base.weekAnchor) : DateText.full(base.weekAnchor)
            let shown = before == nil || farBefore ? "\(label) · \(baseText)부터" : label
            let lumpEvents = cashEvents
                // **날짜로 견준다** (199번 B4) — 월간 회고(194번 3단계)와 같은 규칙. 목돈은 만든 시각을
                // 들고 있어서, 점검한 토요일 오전에 넣은 목돈이 그 주에서 빠지고 다음 주로 넘어갔다.
                .filter {
                    let day = calendar.startOfDay(for: $0.date)
                    return day > base.weekAnchor && day <= latest.weekAnchor
                }
            let lumps = lumpEvents.reduce(Money.zero(.krw)) { $0 + $1.amount }
            let split = ChangeAttribution.estimate(
                from: Money(minorUnits: base.netWorthMinor, currency: .krw), to: end,
                schedule: schedule, since: base.weekAnchor, until: latest.weekAnchor,
                lumpSums: lumps, calendar: calendar)
            return AttributionRow(id: label, label: shown, split: split,
                                  lumps: lumpEvents.map { LumpNote(id: $0.id, label: $0.label, date: $0.date) })
        }

        // **이번 달 · 올해는 지금 달력으로** (194번 D5). 마지막 점검의 달로 잡으면 달이 바뀐 첫 주
        // (11-01 ~ 11-06)에 "이번 달" 칸에 10월 수치가, 1월 1일에 "올해" 칸에 작년 전체가 나왔다.
        // 지금 달에 아직 점검이 없으면 그 줄은 "기록 없음" 이다.
        let now = Date.now
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let yearStart = calendar.date(from: calendar.dateComponents([.year], from: now)) ?? now
        return [
            row("지난 점검", before: latest.weekAnchor),
            row("이번 달", before: monthStart),
            row("올해", before: yearStart),
        ]
    }

    @ViewBuilder
    private var attribution: some View {
        let rows = attributionRows
        if rows.contains(where: { $0.split != nil }), let latest = snapshots.last {
            VStack(alignment: .leading, spacing: 0) {
                sectionHeader("얼마 넣어서 얼마 자랐나",
                              trailing: "마지막 점검 \(DateText.short(latest.weekAnchor)) 기준")
                // 세 숫자 칸은 폭을 고정하고 라벨이 나머지를 다 가진다 — `Grid` 는
                // 내용에 맞춰 줄어들어 화면 폭의 절반에서 끝났다.
                VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        ForEach(["증감", "넣은 돈", "자란 돈"], id: \.self) { title in
                            Text(title)
                                .font(.scaled(11))
                                .foregroundStyle(Color.faint)
                                .frame(width: Self.attributionColumn, alignment: .trailing)
                        }
                    }
                    .padding(.bottom, 6)
                    Rectangle().fill(Color.rule).frame(height: 1)
                    ForEach(rows) { row in
                        HStack(spacing: 8) {
                            Text(row.label)
                                .font(.scaled(12))
                                .foregroundStyle(Color.ink)
                            Spacer(minLength: 0)
                            if let split = row.split {
                                figure(split.change, tone: true)
                                figure(split.contributed, tone: false)
                                figure(split.gained, tone: true)
                            } else {
                                Text("기록 없음")
                                    .font(.scaled(11))
                                    .foregroundStyle(Color.faint)
                            }
                        }
                        .padding(.vertical, 9)
                        Rectangle().fill(Color.rule).frame(height: 1)
                    }
                }
                Text("넣은 돈은 그때그때의 월 적립을 날수로 나눠 어림한 값이고, 목돈 이벤트는 날짜대로 더했습니다. 자란 돈은 증감에서 그것을 뺀 나머지입니다.")
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
                    .lineSpacing(3)
                    .padding(.top, 10)
                if let line = lumpLine(rows) {
                    Text(line)
                        .font(.scaled(11))
                        .foregroundStyle(Color.muted)
                        .lineSpacing(3)
                        .padding(.top, 4)
                }
                }
                .padding(.horizontal, Card.inset)
                .padding(.vertical, 14)
                .cardSurface()
            }
        }
    }

    /// **넣은 돈에 든 목돈을 이름으로** (213번, 11-01). `올해` 의 자란 돈이 크게 마이너스로 나와 목돈 화면까지 열어 봐야
    /// 까닭(퇴직금이 넣은 돈에 들어 있었다)을 알았다. 카드만 봐서는 목돈이 들어갔는지 몰랐다 — 일반 설명 한 줄뿐이었다.
    /// 목돈마다 어느 줄에 들었는지 함께 적는다: `넣은 돈에 든 목돈 — 퇴직금 09.18 (올해)`. 잘못 적은 목돈(210번)도 여기서 눈에 띈다.
    private func lumpLine(_ rows: [AttributionRow]) -> String? {
        var found: [LumpNote] = []
        var inRows: [LumpNote: [String]] = [:]
        for row in rows where row.split != nil {
            for lump in row.lumps {
                if inRows[lump] == nil { found.append(lump) }
                inRows[lump, default: []].append(row.id)
            }
        }
        guard !found.isEmpty else { return nil }
        let calendar = Calendar.app
        let parts = found.sorted { $0.date < $1.date }.map { lump -> String in
            let name = lump.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let sameYear = calendar.isDate(lump.date, equalTo: .now, toGranularity: .year)
            let day = sameYear ? DateText.short(lump.date) : DateText.full(lump.date)
            let rowNames = (inRows[lump] ?? []).joined(separator: " · ")
            return "\(name.isEmpty ? "목돈" : name) \(day) (\(rowNames))"
        }
        return "넣은 돈에 든 목돈 — " + parts.joined(separator: ", ")
    }

    /// 글자 배율을 따른다 (135번) — 고정 78pt 면 큰 글자에서 숫자가 잘린다.
    private static var attributionColumn: CGFloat { Font.scaledLength(78) }

    private func figure(_ money: Money, tone: Bool) -> some View {
        Text(Won.compact(money, sign: .always))
            .font(.figure(12, weight: .medium))
            .foregroundStyle(tone ? (money.isNegative ? Color.loss : Color.gain) : Color.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: Self.attributionColumn, alignment: .trailing)
    }

    // MARK: - 지난달 회고 (docs/08-feedback.md 86번, C4)

    /// 지난달 요약 한 줄. 누르면 돌아보기 탭의 회고로. 지난달 기록이 없으면 안 그린다.
    @ViewBuilder
    private var monthlyCard: some View {
        let period = Retrospective.Period.containing(.now, scope: .month, offset: -1)
        let summary = Retrospective.summarize(period: period, snapshots: snapshots, sessions: sessions,
                                              members: members, plan: plan, cashEvents: cashEvents,
                                              incomes: incomes, diary: diary, logs: logs,
                                              // 계획선은 `.task` 가 굴려 둔 것 (263번 B1) — 본문에서 다시 굴리지 않는다.
                                              planProjection: .some(planProjected))
        if summary.hasRecords {
            sectionHeader("지난달 회고", trailing: period.title)
            Button {
                AppRoute.shared.retrospectiveFromLastMonth = true
                AppRoute.shared.wantsRetrospective = true
                AppRoute.shared.selectedTab = RootView.Tab.lookBack
            } label: {
                HStack(spacing: 10) {
                    Text(monthlyLine(summary))
                        .font(.figure(12.5))
                        .foregroundStyle(Color.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.scaled(11, weight: .semibold))
                        .foregroundStyle(Color.faint)
                }
                .padding(.horizontal, Card.inset)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
                .cardSurface()
            }
            .buttonStyle(.plain)
        }
    }

    private func monthlyLine(_ summary: Retrospective.Summary) -> String {
        var parts: [String] = []
        if let split = summary.attribution {
            parts.append("증감 \(Won.compact(split.change, sign: .always))")
            parts.append("넣은 \(Won.compact(split.contributed))")
            parts.append("자란 \(Won.compact(split.gained, sign: .always))")
        }
        parts.append("점검 \(summary.reviewedWeeks)/\(summary.weeksInPeriod)주")
        if summary.diaryDays > 0 { parts.append("일기 \(summary.diaryDays)일") }
        return parts.joined(separator: " · ")
    }

    // MARK: - 로드맵

    /// **뼈대 여섯 칸으로 고정한다.** 지금 · 자산 2배 · 수익 > 적립금 ·
    /// 수익 > 연봉 · 목표 달성 · 은퇴.
    ///
    /// 예전에는 사용자 마일스톤까지 같은 줄에 섞었다. 그것만 개수 제한이 없어서
    /// 인생 이벤트가 늘수록 로드맵이 길어지고 읽기 어려워졌다
    /// (docs/08-feedback.md 5번). 인생 이벤트는 아래 순자산 궤적의 x축에 찍는다.
    ///
    /// **오지 않는 칸도 지우지 않는다.** 목표를 못 넘기면 `목표 달성` 이 없고
    /// `자산 2배` 는 이미 지났을 수 있는데, 그때마다 칸이 사라지면 뼈대가
    /// 흔들려서 매번 다른 그림이 된다. 자리를 지키고 상태만 적는다.
    ///
    /// **순서는 연도다** (66번). 처음엔 의미의 순서(자산 2배 → 수익 > 적립금 →
    /// …)로 고정했는데, 타임라인에서 2034 다음에 2028 이 오면 틀린 그림으로
    /// 읽힌다. `지금` 이 맨 앞, 오는 것은 연도순, 은퇴 뒤에 오는 것은 은퇴 뒤에,
    /// 오지 않는 것은 맨 뒤에 `—` 로.
    private var roadmapStops: [RoadmapStrip.Stop] {
        guard let plan, let projection else { return [] }
        let thisYear = Calendar.app.component(.year, from: .now)

        var stops: [RoadmapStrip.Stop] = [
            .init(year: thisYear, amount: rollup.netWorth, label: "지금", isNow: true, isGoal: false)
        ]

        var coming: [RoadmapStrip.Stop] = []
        var never: [RoadmapStrip.Stop] = []
        for kind in [MilestoneKind.doubled, .returnsExceedContribution,
                     .returnsExceedSalary, .targetReached] {
            if let hit = projection.milestone(kind) {
                coming.append(.init(year: hit.year, amount: hit.balance,
                                    label: kind.label, isNow: false, isGoal: false,
                                    state: hit.year <= thisYear ? .passed : .ahead))
            } else {
                never.append(.init(year: nil, amount: nil, label: kind.label,
                                   isNow: false, isGoal: false, state: .never))
            }
        }

        // 은퇴 정거장은 **은퇴 시점**이다. 인출 구간까지 그리기 시작하면서
        // years.last 가 은퇴 후 30년 뒤가 됐다 — 거기에 "은퇴" 라벨을 붙이면 틀린다.
        if let atRetirement = projection.years.last(where: { $0.year <= plan.retirementYear }) {
            coming.append(.init(year: atRetirement.year, amount: atRetirement.endBalance,
                                label: "은퇴", isNow: false, isGoal: true))
        }

        // 같은 해면 은퇴가 뒤 — 그 해 안에서 이룬 것을 은퇴 앞에 둔다.
        let ordered = coming.enumerated().sorted { lhs, rhs in
            let l = lhs.element, r = rhs.element
            if l.year != r.year { return (l.year ?? .max) < (r.year ?? .max) }
            if l.isGoal != r.isGoal { return !l.isGoal }
            return lhs.offset < rhs.offset
        }.map(\.element)

        stops += ordered
        stops += never
        return stops
    }

    /// 인생 이벤트(아이 대학 입학, 전세 만기 …)를 궤적의 x축 눈금으로 옮겼다.
    /// 로드맵에 섞으면 개수가 늘수록 뼈대가 길어진다 (docs/08-feedback.md 5번).
    private var milestoneMarks: [TrajectoryChart.EventMark] {
        let calendar = Calendar.app
        let thisYear = calendar.component(.year, from: .now)
        return userMilestones.compactMap { milestone in
            guard milestone.year >= thisYear,
                  let date = calendar.date(from: DateComponents(year: milestone.year, month: 1, day: 1))
            else { return nil }
            return TrajectoryChart.EventMark(
                date: date,
                label: milestone.label.isEmpty ? "인생 이벤트" : milestone.label
            )
        }
    }

    /// 바닥나는 해. 정거장으로 넣지 않고 **머리글 아래 빨간 부제**로 뺀다 —
    /// 여섯 칸의 뼈대를 흔들지 않으면서, 일어난다면 가장 무거운 한 점이다.
    private var depletionYear: Int? {
        projection?.depletion.map { Calendar.app.component(.year, from: $0) }
    }

    @ViewBuilder
    private var roadmap: some View {
        if roadmapStops.count > 1 {
            VStack(alignment: .leading, spacing: 0) {
                sectionHeader("전체 자산 로드맵",
                              trailing: plan.map { "\($0.yearsToRetirement)년 남음" } ?? "")
                VStack(alignment: .leading, spacing: 0) {
                if let depletionYear {
                    // **제목 바로 아래 빨간 부제** (158번). 예전에는 이 줄에만
                    // 좌우 여백이 없어 화면 맨 왼쪽 끝에 닿아 있었다 — 위(제목)도
                    // 아래(정거장 · 각주)도 20 인데 여기만 0 이었다.
                    Text("\(String(depletionYear))년에 바닥납니다")
                        .font(.scaled(12, weight: .medium))
                        .foregroundStyle(Color.loss)
                        .padding(.horizontal, Card.inset)
                        .padding(.bottom, 6)
                }
                // 정거장 줄은 제 안에 20 을 두르고 그린다 — 카드 안에서는 그대로 둔다(줄이 카드 끝까지 닿지 않게).
                RoadmapStrip(stops: roadmapStops) { selectedStop = $0 }
                    .padding(.bottom, 4)
                Text("정거장을 누르면 그때까지의 적립 · 수익과 구성원별 예상이 보입니다")
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
                    .padding(.horizontal, Card.inset)
                }
                .padding(.vertical, 14)
                .cardSurface()
            }
        }
    }

    // MARK: - 궤적

    private var plan: Plan? { Plan.primary(plans) }

    /// **굴리는 것은 화면 그리기 밖에서** (157번, 153번과 같은 규칙).
    /// 화면은 마지막으로 끝난 결과를 그리기만 한다.
    private var projection: ProjectionResult? { projected }

    /// 궤적에 들어가는 값들을 `Sendable` 값 하나로. 이것이 달라질 때만 다시 굴린다.
    private var projectionInput: ProjectionInput? {
        plan?.projectionInput(from: rollup.netWorth, cashEvents: cashEvents,
                              incomes: incomes, members: members)
    }

    /// 계획선의 입력. 출발점이 계획을 세운 뒤 **처음 적은 주**라 열쇠가 다르다.
    private var planProjectionInput: ProjectionInput? {
        guard let plan, let anchor = PlanTrack.anchor(plan: plan, snapshots: snapshots)
        else { return nil }
        return plan.projectionInput(from: anchor.balance, cashEvents: cashEvents,
                                    incomes: incomes, members: members, asOf: anchor.date)
    }

    /// 둘을 한 열쇠로 묶는다. 하나만 바뀌어도 둘 다 다시 굴리지만, 둘은 거의
    /// 늘 함께 바뀐다 — 열쇠를 나누면 `.task` 가 둘이 되고 순서가 엉킨다.
    private struct ProjectionKey: Hashable {
        var now: ProjectionInput?
        var plan: ProjectionInput?
        /// 진단 기준(허용 오차 · 미국 목표 · 끈 진단)은 궤적 입력에 안 들어가므로
        /// 따로 넣는다. 안 그러면 기준을 바꿔도 진단 요약이 예전 것으로 남는다
        /// (빌드 98 8번, 자산 진단 화면과 같은 결).
        var criteria: String?
    }

    private var projectionKey: ProjectionKey {
        ProjectionKey(now: projectionInput, plan: planProjectionInput,
                      // 세제혜택 한도 · 올해 넣은 돈도 진단 입력이다 (265 · 267번) — 진단 기준에서 켜면 현황판 요약도 바로 따라오게.
                      criteria: (plan?.editFingerprint ?? "") + "|" + accounts
                        .filter { $0.kind.hasContributionLimit && !$0.isArchived }
                        .map { "\($0.annualLimitMinor):\($0.annualContributionMinor):\($0.annualContributionYear)" }
                        .sorted().joined(separator: ","))
    }

    /// 한 번 굴린다. `.task(id:)` 가 값이 또 달라지면 이 작업을 **취소**하므로,
    /// 연달아 고쳐도 계산은 마지막 것 한 번이다.
    private func runProjections(_ key: ProjectionKey) async {
        let now = key.now
        let planned = key.plan
        let results = await Task.detached(priority: .userInitiated) {
            (now: now.map { Projection.run($0) },
             plan: planned.map { Projection.run($0) })
        }.value
        guard !Task.isCancelled else { return }
        projected = results.now
        planProjected = results.plan
        // 로드맵 `지금` 시트가 찍히게 (190번). 정거장은 궤적이 있어야 서므로 여기서.
        if ProcessInfo.processInfo.arguments.contains("-startRoadmapNow"), selectedStop == nil {
            selectedStop = roadmapStops.first { $0.isNow }
        }
        // 궤적 크게 보기가 찍히게 (204번) — 점이 있어야 그려지므로 여기서.
        if ProcessInfo.processInfo.arguments.contains("-startTrajectoryDetail"),
           AppRoute.shared.expandedTrajectory == nil {
            AppRoute.shared.expandedTrajectory = TrajectoryChart.Expanded(
                title: "순자산 궤적", points: trajectoryPoints,
                today: Calendar.app.startOfDay(for: .now),
                targetMinor: plan?.targetAmountMinor ?? 0,
                retirementDate: plan.map {
                    Plan.endDate(retirementYear: $0.retirementYear,
                                 notBefore: Calendar.app.startOfDay(for: .now))
                },
                events: milestoneMarks,
                targetAtRetirementMinor: targetAtRetirementMinor,
                depletionDate: projection?.depletion,
                facts: trajectoryFacts)
        }
        // 진단은 관리 객체를 읽으므로 주 스레드에서 — 다만 **입력이 바뀔 때
        // 한 번**이지, 그릴 때마다가 아니다.
        let input = plan.map {
            $0.diagnosticsInput(rollup: rollup, accounts: accounts,
                                projection: results.now, members: members)
        }
        diagnosis = input.map { Diagnostics.run($0) }
        // `지금 할 일` 의 `올해 한도` 줄 (282번) — 같은 입력, 같은 판정.
        yearEndLimit = input.flatMap { Diagnostics.yearEndLimit($0) }
    }

    // MARK: - 계획선 (docs/08-feedback.md 37·46번)

    /// 계산은 `PlanTrack` 이 한다. **현황판 · 점검 완료 화면 · 1페이지가 같은
    /// 함수를 쓴다** — 37번에서 여기에만 붙였다가 나머지 둘을 빠뜨렸다.
    private var planProjection: ProjectionResult? { planProjected }

    private var planGap: PlanTrack.Gap? {
        PlanTrack.gap(planProjection, actual: rollup.netWorth)
    }

    /// 지금 계획과 다르게 넣고 있나 (292번) — `계획` 탭 → `실제 넣는 금액` 에 적어 둔 것으로 본다.
    private var contributionDeviation: ContributionSchedule.Deviation? {
        guard let plan, !plan.isGone else { return nil }
        return plan.contributionSchedule(members: members).deviation(asOf: .now)
    }

    /// 계획선이 출발한 뒤로 계획보다 덜(더) 넣은 몫 — 어림. 다르게 넣은 적이 없으면 nil.
    private var contributionShortfall: Money? {
        guard let plan, !plan.isGone, let anchor = PlanTrack.anchor(plan: plan, snapshots: snapshots) else { return nil }
        let amount = plan.contributionSchedule(members: members).shortfall(from: anchor.date, to: .now)
        return amount.minorUnits == 0 ? nil : amount
    }

    /// 계획선이 그려질 수 있나. 범례가 이걸 보고 줄을 넣는다.
    private var hasPlanLine: Bool {
        PlanTrack.anchor(plan: plan, snapshots: snapshots) != nil
    }

    /// 과거는 매주 적어 넣은 스냅샷, 미래는 예측. 같은 축에 잇는다.
    private var trajectoryPoints: [TrajectoryChart.Point] {
        var result = snapshots.map {
            TrajectoryChart.Point(date: $0.weekAnchor, minor: $0.netWorthMinor, series: .actual)
        }
        // 예측선은 오늘에서 출발한다. 과거 마지막 점과 이어 붙어 끊겨 보이지 않는다.
        //
        // **지평선까지 다 만든다** (docs/08-feedback.md 36번). 자르는 것은
        // 차트의 기간 선택이 한다 — 여기서 미리 잘라 버리면 `전체` 를 골라도
        // 은퇴 이후에 자산이 줄어드는 구간을 볼 수 없다.
        if let projection {
            // 석 달마다 한 점 + 끝 점 + **은퇴 해의 마지막 점** (208번) — 크게 보기의 `은퇴 · 값` 이 아래 표의
            // `은퇴 때` 와 같은 점(`point(inYear:)`)을 읽게. 석 달 점만이면 몇 달 앞의 값이라 표와 달랐다.
            let retirementIndex = plan.flatMap { plan in
                projection.points.lastIndex { Calendar.app.component(.year, from: $0.date) == plan.retirementYear }
            }
            let monthly = projection.points.enumerated()
                .filter { $0.offset % 3 == 0 || $0.offset == projection.points.count - 1
                    || $0.offset == retirementIndex }
                .map { TrajectoryChart.Point(date: $0.element.date,
                                             minor: $0.element.nominal.minorUnits,
                                             realMinor: $0.element.real.minorUnits,
                                             series: .projected) }
            result.append(contentsOf: monthly)
        }

        // 계획선. 과거 구간까지 이어지므로 여기서만 "위인지 아래인지" 가 보인다.
        if let planProjection {
            let line = planProjection.points.enumerated()
                .filter { $0.offset % 3 == 0 || $0.offset == planProjection.points.count - 1 }
                .map { TrajectoryChart.Point(date: $0.element.date,
                                             minor: $0.element.nominal.minorUnits,
                                             realMinor: $0.element.real.minorUnits,
                                             series: .plan) }
            result.append(contentsOf: line)
        }
        return result
    }

    // MARK: - 인생 이벤트

    /// 직접 찍은 마일스톤을 **글로 보여 준다** (docs/08-feedback.md 32번).
    ///
    /// 지금까지는 궤적 차트의 세로 눈금 하나가 전부였다. 7.5pt 회색 글씨라
    /// 사실상 안 보였고, 기간을 좁히면 아예 사라졌다 — 사용자가 "입력한 값이
    /// 어디에 쓰이는지 모르겠다" 고 한 것이 정확한 지적이다.
    ///
    /// **그때의 예상 자산과 그 사람의 나이를 함께 적는다.** 연도만으로는
    /// 그 해가 얼마나 먼지, 무엇을 뜻하는지 몸으로 느껴지지 않는다.
    @ViewBuilder
    private var lifeEvents: some View {
        // 한 번만 계산해서 나눠 쓴다. 이 값은 궤적 예측을 한 번 돌린다.
        let events = upcomingEvents
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                sectionHeader("인생 이벤트",
                              trailing: userMilestones.count > events.count
                                  ? "가까운 \(events.count)개" : "")
                VStack(spacing: 0) {
                    ForEach(events, id: \.id) { event in
                        // **누르면 자세히 보고 고친다** (218번, 11-18 사용자). 편집 권한이 없으면
                        // `인생 이벤트` 목록과 같은 규칙으로 버튼을 두지 않는다 — 대신 메모를 더 보여 준다.
                        if canEdit, let milestone = userMilestones.first(where: { $0.id == event.id }) {
                            Button { editingMilestone = milestone } label: {
                                lifeEventRow(event, tappable: true)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("눌러서 자세히 보고 고칩니다")
                        } else {
                            lifeEventRow(event, tappable: false)
                        }
                    }
                }
                .padding(.horizontal, Card.inset)
                .padding(.vertical, 6)
                .cardSurface()
            }
        }
    }

    private func lifeEventRow(_ event: LifeEvent, tappable: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "\(event.year)")
                    .font(.figure(14, weight: .semibold))
                    .foregroundStyle(Color.ink)
                Text(event.yearsAway == 0 ? "올해" : "\(event.yearsAway)년 뒤")
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
            }
            .frame(width: Font.scaledLength(54), alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(event.label)
                        .font(.scaled(13, weight: .medium))
                        .foregroundStyle(Color.ink)
                    if let owner = event.ownerName {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(Color.member(event.colorIndex))
                                .frame(width: 6, height: 6)
                            Text(event.age.map { "\(owner) \($0)세" } ?? owner)
                                .font(.scaled(11))
                                .foregroundStyle(Color.muted)
                        }
                    }
                }
                if !event.note.isEmpty {
                    Text(event.note)
                        .font(.scaled(11))
                        .foregroundStyle(Color.faint)
                        // 누를 수 있으면 전문은 폼에서 — 보기 전용이면 세 줄까지 여기서.
                        .lineLimit(tappable ? 1 : 3)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 6)

            if let amount = event.projected {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Won.compact(amount))
                        .font(.figure(13, weight: .semibold))
                        .foregroundStyle(Color.ink)
                    Text("그때 예상")
                        .font(.scaled(11))
                        .foregroundStyle(Color.faint)
                }
            }
            if tappable {
                Image(systemName: "chevron.right")
                    .font(.scaled(11, weight: .semibold))
                    .foregroundStyle(Color.faint)
            }
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.rule).frame(height: 0.5)
        }
    }

    struct LifeEvent: Identifiable {
        let id: UUID
        let year: Int
        let yearsAway: Int
        let label: String
        let note: String
        let ownerName: String?
        let age: Int?
        let colorIndex: Int
        let projected: Money?
    }

    /// 앞으로 올 것 셋. 지난 것은 적지 않는다 — 현황판은 앞을 보는 화면이다.
    private var upcomingEvents: [LifeEvent] {
        let thisYear = Calendar.app.component(.year, from: .now)
        // 예측은 한 번만 돌린다. 줄마다 부르면 세 번 돈다.
        let result = projection
        return userMilestones
            .filter { $0.year >= thisYear }
            .sorted { $0.year < $1.year }
            .prefix(3)
            .map { milestone in
                let owner = milestone.memberID.flatMap { id in members.first { $0.id == id } }
                return LifeEvent(
                    id: milestone.id,
                    year: milestone.year,
                    yearsAway: milestone.year - thisYear,
                    label: milestone.label.isEmpty ? "이름 없음" : milestone.label,
                    note: milestone.note,
                    ownerName: owner.map { $0.name.isEmpty ? "이름 없음" : $0.name },
                    age: owner.map { max(0, milestone.year - $0.birthYear) },
                    colorIndex: owner?.colorIndex ?? 0,
                    projected: result?.point(inYear: milestone.year)?.nominal
                )
            }
    }

    @ViewBuilder
    private var trajectory: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("순자산 궤적")
                    .font(.scaled(14, weight: .bold))
                    .foregroundStyle(Color.ink)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 10)

            VStack(alignment: .leading, spacing: 0) {
            // 기간 선택은 차트가 들고 있다. 창을 좁히면 목표선도 차트가 스스로 뺀다.
            TrajectoryChart(
                points: trajectoryPoints,
                today: Calendar.app.startOfDay(for: .now),
                targetMinor: plan?.targetAmountMinor ?? 0,
                retirementDate: plan.map {
                    Plan.endDate(retirementYear: $0.retirementYear,
                                 notBefore: Calendar.app.startOfDay(for: .now))
                },
                events: milestoneMarks,
                targetAtRetirementMinor: targetAtRetirementMinor,
                depletionDate: projection?.depletion,
                facts: trajectoryFacts
            )
            .padding(.horizontal, 12)

            HStack(spacing: 14) {
                legend(color: .ink, dashed: false, label: "실제 기록")
                legend(color: .dad, dashed: true, label: "예측")
                if hasPlanLine {
                    legend(color: .muted, dashed: true, label: "계획선")
                }
                if chartSpan == .retirement || chartSpan == .all,
                   let target = plan?.targetAmount, !target.isZero {
                    legend(color: .ink.opacity(0.55), dashed: true,
                           label: "목표 \(Won.compact(target)) · 오늘 돈")
                }
                Spacer()
            }
            .padding(.horizontal, Card.inset)
            .padding(.top, 8)

            if let summary = trajectorySummary {
                Text(summary)
                    .font(.scaled(13))
                    .foregroundStyle(Color.bodyText)
                    .lineSpacing(4)
                    .padding(.horizontal, Card.inset)
                    .padding(.top, 12)
                Text(assumptionLine)
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
                    .padding(.horizontal, Card.inset)
                    .padding(.top, 5)
            }
            }
            .padding(.vertical, 14)
            .cardSurface()
        }
    }

    private func legend(color: Color, dashed: Bool, label: String) -> some View {
        HStack(spacing: 5) {
            Rectangle()
                .fill(dashed ? Color.clear : color)
                .overlay {
                    if dashed {
                        Rectangle().fill(color).frame(width: 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(width: 14, height: 2)
            Text(label)
                .font(.scaled(11))
                .foregroundStyle(Color.muted)
        }
    }

    private var trajectorySummary: String? {
        // 적립액은 계획이 실제로 굴리는 값으로 본다 — 구성원별로 나눠 넣는
        // 집은 계획의 한 덩어리 칸이 0 이라 이 줄이 통째로 사라졌다 (51번).
        guard let plan, plan.effectiveMonthlyContribution(members: members).minorUnits > 0,
              let end = projection?.point(inYear: plan.retirementYear) ?? projection?.last
        else { return nil }
        // 한 줄에 들어가야 읽힌다. 상세 자릿수는 계획 탭에서 본다.
        let nominal = Won.compact(end.nominal)
        let real = Won.compact(end.real)
        var line = "이대로 가면 \(String(plan.retirementYear))년에 \(nominal) · 오늘 돈으로 \(real)"
        if plan.targetAmountMinor > 0 {
            // 목표는 오늘 돈이라 **오늘 돈으로** 견준다 (194번 E3) — 진단(52번)과 같은 기준.
            let ratio = Decimal(end.real.minorUnits) / Decimal(plan.targetAmountMinor)
            line += " · 목표의 \(PercentFormatter.integer(ratio))%"
        }
        if let depletion = projection?.depletion {
            line += " · \(String(Calendar.app.component(.year, from: depletion)))년 고갈"
        }
        return line
    }

    /// 목표(오늘 돈)를 **은퇴 해의 돈으로** (208번). 예상선이 그해에 쓰는 물가 비율(명목 ÷ 실질)을 그대로 곱한다 —
    /// 차트의 명목 축에 같은 돈으로 찍으려고.
    private var targetAtRetirementMinor: Int? {
        guard let plan, plan.targetAmountMinor > 0,
              let end = projection?.point(inYear: plan.retirementYear), end.real.minorUnits > 0
        else { return nil }
        // 반올림은 `Money.scaled` 한 곳에서 (CLAUDE.md 규칙).
        let factor = Decimal(end.nominal.minorUnits) / Decimal(end.real.minorUnits)
        return plan.targetAmount.scaled(by: factor).minorUnits
    }

    /// **궤적 크게 보기 아래의 숫자 표** (208번). 사용자가 적은 계획에서 나오는 값만 — 지금 · 은퇴 때 · 목표 ·
    /// 목표에 닿는 해 · 고갈 · 계획선 대비 · 가정. 현황판이 궤적 아래 한 줄로 적던 것과 같은 계산이다.
    private var trajectoryFacts: [TrajectoryChart.Fact] {
        guard let plan else { return [] }
        var facts = [TrajectoryChart.Fact(label: "지금 순자산", value: Won.compact(rollup.netWorth))]
        if let end = projection?.point(inYear: plan.retirementYear) {
            facts.append(.init(label: "\(String(plan.retirementYear))년 은퇴 때",
                               value: "\(Won.compact(end.nominal)) · 오늘 돈 \(Won.compact(end.real))"))
            if plan.targetAmountMinor > 0 {
                let ratio = Decimal(end.real.minorUnits) / Decimal(plan.targetAmountMinor)
                facts.append(.init(label: "목표 (오늘 돈)",
                                   value: "\(Won.compact(plan.targetAmount)) · 은퇴 때 \(PercentFormatter.integer(ratio))%"))
            }
        }
        if plan.targetAmountMinor > 0, let points = projection?.points {
            let reach = points.first { $0.date > .now && $0.real.minorUnits >= plan.targetAmountMinor }
            facts.append(.init(label: "목표에 닿는 해",
                               value: reach.map { "\(String(Calendar.app.component(.year, from: $0.date)))년" }
                                   ?? "예상 기간 안에는 못 닿음"))
        }
        if let depletion = projection?.depletion {
            facts.append(.init(label: "자산 고갈", value: "\(String(Calendar.app.component(.year, from: depletion)))년"))
        } else if let last = projection?.points.last {
            facts.append(.init(label: "자산 고갈",
                               value: "\(String(Calendar.app.component(.year, from: last.date)))년까지 안 바닥남"))
        }
        if let gap = planGap {
            facts.append(.init(label: "계획선 대비", value: gap.compact))
            // **왜 벌어졌나** (292번) — 계획과 다르게 넣은 몫과 그 밖(시장 등)으로 나눈다. 다르게 넣은 적이 없으면 안 적는다.
            if let short = contributionShortfall {
                let rest = Money(minorUnits: gap.delta.minorUnits - short.minorUnits, currency: .krw)
                facts.append(.init(label: short.minorUnits < 0 ? "· 덜 넣은 몫" : "· 더 넣은 몫",
                                   value: Won.compact(short, sign: .always)))
                facts.append(.init(label: "· 그 밖 (시장 등)", value: Won.compact(rest, sign: .always)))
            }
        }
        facts.append(.init(label: "가정", value: "연 \(PercentFormatter.oneDecimal(plan.annualReturn.fraction))% · 은퇴 후 \(PercentFormatter.oneDecimal(plan.postRetirementReturn.fraction))% · 물가 \(PercentFormatter.oneDecimal(plan.inflation.fraction))%"))
        return facts
    }

    private var assumptionLine: String {
        guard let plan else { return "" }
        return "연 \(PercentFormatter.oneDecimal(plan.annualReturn.fraction))% · 은퇴 후 \(PercentFormatter.oneDecimal(plan.postRetirementReturn.fraction))% · 물가 \(PercentFormatter.oneDecimal(plan.inflation.fraction))% 가정 · 입력한 가정에 따른 계산이며 미래 수익을 보장하지 않습니다"
    }

    private var memberBreakdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("구성원", trailing: "\(members.count)명")
            VStack(spacing: 0) {
            ForEach(members) { member in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(member.name.isEmpty ? "이름 없음" : member.name)
                                .font(.scaled(13.5, weight: .bold))
                                .foregroundStyle(Color.ink)
                            Text("\(member.roleNote.isEmpty ? "" : member.roleNote + " · ")\(member.age)세")
                                .font(.scaled(11))
                                .foregroundStyle(Color.faint)
                        }
                        // **사람마다 연속 주** (C8). 안정화 기준 2 "넷이 각자
                        // 4주 연속" 을 앱이 직접 센다.
                        Text(memberStreakText(member))
                            .font(.scaled(11))
                            .foregroundStyle(Color.faint)
                    }
                    Spacer(minLength: 0)
                    Text(Won.abbreviated(rollup.byMember[member.id] ?? .zero(.krw)))
                        .font(.figure(15, weight: .semibold))
                        .foregroundStyle(Color.member(member.colorIndex))
                }
                .padding(.horizontal, Card.inset)
                .padding(.vertical, 13)
                // 줄 사이에만 — 카드의 맨 아래에는 줄을 긋지 않는다.
                if member.id != members.last?.id {
                    Rectangle().fill(Color.rule).frame(height: 1)
                        .padding(.leading, Card.inset)
                }
            }
            }
            .cardSurface()
        }
    }

    /// "3주 연속 · 이번 주 적음" 같은 한 줄. 아직 한 번도 안 적은 사람은
    /// 재촉하지 않는다 — 빈 줄 대신 "기록 없음".
    private func memberStreakText(_ member: Member) -> String {
        let streak = ReviewSession.memberStreak(member.id, sessions: sessions)
        let thisWeek = ReviewSession.enteredThisWeek(member.id, sessions: sessions)
        if streak == 0 { return thisWeek ? "이번 주 적음" : "기록 없음" }
        return "\(streak)주 연속" + (thisWeek ? " · 이번 주 적음" : "")
    }

    /// 진단 요약. 숫자 셋만 보여 주고 자세한 것은 진단 화면으로 넘긴다.
    ///
    /// 현황판에 여섯 규칙을 다 펼치면 매주 보는 화면이 무거워진다.
    /// 여기서는 "할 일이 있는가"만 답한다.
    @ViewBuilder
    private var diagnosticsStrip: some View {
        // **굴려 둔 결과를 그리기만 한다** (157 · 166번). 궤적도 진단도
        // 본문 밖에서 한 번씩만 돈다.
        if let result = diagnosis {

            sectionHeader("자산 진단")
            Button {
                AppRoute.shared.wantsDiagnostics = true
                AppRoute.shared.selectedTab = RootView.Tab.lookBack
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 14) {
                        diagnosisTally("조치", result.count(.act), .loss)
                        diagnosisTally("주의", result.count(.watch), Color.caution)
                        diagnosisTally("지킴", result.count(.pass), .gain)
                        if result.count(.unknown) > 0 {
                            diagnosisTally("입력 필요", result.count(.unknown), .faint)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.scaled(11, weight: .semibold))
                            .foregroundStyle(Color.faint)
                    }

                    if let first = result.sorted.first, first.status != .pass {
                        Text(first.title + " — " + first.headline)
                            .font(.scaled(12))
                            .foregroundStyle(Color.muted)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, Card.inset)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
                .cardSurface()
            }
            .buttonStyle(.plain)
        }
    }

    /// **오늘의 운용 원칙 한 줄** (148번).
    ///
    /// 원칙은 1페이지 PDF 에만 실려 있었다 — 종이를 뽑지 않으면 영영 안 읽는다.
    /// 지킬 때 값이 나는 문장이니 매일 여는 자리에 하나씩 올린다.
    ///
    /// 고르는 것은 **날짜**다. 난수면 하루에 두 번 열 때 문구가 바뀌고 어제와
    /// 오늘이 같을 수도 있다. 날짜로 정하면 하루 종일 같고, 가족의 기기가 같은
    /// 날 같은 문구를 본다 (`PrincipleRotation.index`).
    ///
    /// 원칙이 하나도 없으면 카드가 아예 안 뜬다 — 빈 카드는 자리만 먹는다.
    @ViewBuilder
    private var principleCard: some View {
        if let index = PrincipleRotation.index(count: principles.count, on: .now),
           principles.indices.contains(index) {
            let principle = principles[index]
            sectionHeader("오늘의 운용 원칙",
                          trailing: "\(index + 1) / \(principles.count)")
            Button {
                AppRoute.shared.wantsPrinciples = true
                AppRoute.shared.selectedTab = RootView.Tab.plan
            } label: {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(principle.title)
                                .font(.scaled(15, weight: .semibold))
                                .foregroundStyle(Color.ink)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            if !principle.detail.isEmpty {
                                Text(principle.detail)
                                    .font(.scaled(12.5))
                                    .foregroundStyle(Color.muted)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.scaled(11, weight: .semibold))
                            .foregroundStyle(Color.faint)
                    }
                    .padding(.horizontal, Card.inset)
                    .padding(.vertical, 16)
                    .contentShape(Rectangle())
                    .cardSurface()
            }
            .buttonStyle(.plain)
        }
    }

    private func diagnosisTally(_ label: String, _ count: Int, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: "\(count)")
                .font(.figure(15, weight: .bold))
                .foregroundStyle(count > 0 ? color : Color.faint)
            Text(label)
                .font(.scaled(11.5))
                .foregroundStyle(Color.muted)
        }
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("자산 · 부채 나눠 보기")
            VStack(alignment: .leading, spacing: 0) {
            totalRow("투자자산", rollup.investable)
            // **"총자산" 은 맨 위 카드에서 순자산을 뜻한다** (253번) — 여기 부채 빼기 전 값까지 같은 이름이면 부채가 있는 집에서
            // 같은 이름에 다른 숫자가 보였다. 이 줄은 `자산 합계` 로 부른다.
            totalRow("자산 합계", rollup.assets, emphasized: true, ruled: !rollup.liabilities.isZero)
            if !rollup.liabilities.isZero {
                totalRow("부채", rollup.liabilities, ruled: false)
            }
            countrySplit
            }
            .padding(.vertical, 6)
            .cardSurface()
        }
    }

    @ViewBuilder
    private var countrySplit: some View {
        let korea = rollup.countryShare("KR")
        let usa = rollup.countryShare("US")
        if let korea, let usa, !rollup.investable.isZero {
            VStack(spacing: 7) {
                // 둘을 함께 반올림해 합이 100 이 되게 한다. 따로 반올림하면
                // `한국 30 / 미국 71` 같은 줄이 나온다.
                // **그 밖 국가는 따로** (252번). 예전에는 한국 폭만 재고 나머지를 전부 미국 색으로 칠해, 그 밖 국가가 있으면
                // 막대가 미국을 부풀렸다(숫자 줄은 맞았다). 셋을 함께 반올림한다.
                let other = max(Decimal(0), 1 - korea - usa)
                let hasOther = other > Decimal(string: "0.0001")!
                let split = Allocation.integerPercents(hasOther ? [korea, usa, other] : [korea, usa])
                HStack {
                    Text("한국 \(split[0])")
                    Spacer()
                    if hasOther {
                        Text("그 밖 \(split[2])")
                        Spacer()
                    }
                    Text("미국 \(split[1])")
                }
                .font(.scaled(11))
                .foregroundStyle(Color.muted)

                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        Rectangle().fill(Color.mom)
                            .frame(width: proxy.size.width * fraction(korea))
                        if hasOther {
                            Rectangle().fill(Color.rule)
                                .frame(width: proxy.size.width * fraction(other))
                        }
                        Rectangle().fill(Color.dad)
                    }
                }
                .frame(height: 5)
                .clipShape(Capsule())
            }
            .padding(.horizontal, Card.inset)
            .padding(.top, 12)
            .padding(.bottom, 10)
        }
    }

    private func fraction(_ value: Decimal) -> CGFloat {
        CGFloat(NSDecimalNumber(decimal: value).doubleValue)
    }


    private func totalRow(_ label: String, _ money: Money, emphasized: Bool = false, ruled: Bool = true) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(label)
                    .font(.scaled(12, weight: emphasized ? .medium : .regular))
                    .foregroundStyle(emphasized ? Color.ink : Color.muted)
                Spacer()
                Text(Won.full(money))
                    .font(.figure(12.5, weight: emphasized ? .bold : .medium))
                    .foregroundStyle(Color.ink)
            }
            .padding(.horizontal, Card.inset)
            .padding(.vertical, 10)
            if ruled {
                Rectangle().fill(Color.rule).frame(height: 1)
                    .padding(.leading, Card.inset)
            }
        }
    }

    private func sectionHeader(_ title: String, trailing: String = "") -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.scaled(15, weight: .bold))
                .foregroundStyle(Color.ink)
            Spacer()
            Text(trailing)
                .font(.scaled(11.5))
                .foregroundStyle(Color.muted)
        }
        // 카드 밖, 바탕 위의 머리글 — 카드(가장자리 16)보다 4 안쪽에서 시작한다 (217번).
        .padding(.horizontal, 20)
        .padding(.top, 26)
        .padding(.bottom, 10)
    }

    // MARK: - 시작하기 (285번 · K20)

    /// 세 걸음이 어디까지 왔나 — 새로 적는 값 없이 있는 것으로 센다(`StartSteps`).
    private var startState: StartSteps.State {
        let contribution = plan?.effectiveMonthlyContribution(members: members).minorUnits ?? 0
        return StartSteps.state(.init(
            memberCount: members.count,
            holdingCount: holdings.count,
            hasContribution: contribution > 0,
            hasSpending: (plan?.monthlySpendingMinor ?? 0) > 0,
            hasRecords: !snapshots.isEmpty || sessions.contains(where: \.isComplete)))
    }

    private var startCard: some View {
        let names = members.map { $0.name.isEmpty ? "이름 없음" : $0.name }
        let memberText = names.count > 1 ? "\(names[0]) 외 \(names.count - 1)명" : (names.first ?? "")
        let contribution = plan?.effectiveMonthlyContribution(members: members) ?? .zero(.krw)
        let planText = "매월 적립 \(Won.abbreviated(contribution)) · 월 생활비 \(Won.abbreviated(plan?.monthlySpending ?? .zero(.krw)))"
        return StartCard(state: startState,
                         memberText: memberText,
                         holdingText: "계좌 \(accounts.count)개 · 종목 \(holdings.count)개",
                         planText: planText,
                         canReview: canEdit)
    }
}
