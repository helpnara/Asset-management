import Core
import CoreData
import StoreKit
import SwiftUI

/// 점검 완료 — 입력의 보상.
///
/// 손으로 적는 수고에 값을 붙이는 자리다. 끝낸 직후 이번 주 변화와
/// 연속 기록을 즉시 보여준다 (ADR-0005).
struct ReviewCompleteView: View {
    @Fetched(sort: \Member.sortIndex) private var driftMembers: [Member]
    @Fetched(sort: \Plan.createdAt) private var driftPlans: [Plan]

    /// 목표에서 벗어난 종목 수. 가족 전체를 센다.
    private var driftCount: Int {
        let tolerance = Plan.primary(driftPlans)?.driftTolerance ?? Allocation.Tolerance()
        return driftMembers.reduce(0) { $0 + $1.driftingHoldingCount(tolerance: tolerance) }
    }

    // 금액 가리기는 UserDefaults 를 직접 읽는다. 여기서 @AppStorage 로 한 번
    // 더 붙잡아야 토글한 순간 이 화면이 다시 그려진다.
    @AppStorage(AmountPrivacy.key) private var hideAmounts = false

    // **다음에 볼 것** (282번 · K1) 의 재료 — 현황판 `지금 할 일` 과 같은 셈(`NowItems`)을 쓴다.
    @Fetched(sort: \TodoItem.sortIndex) private var todos: [TodoItem]
    @Fetched private var accounts: [Account]
    @AppStorage(ContributionSeen.key) private var contributionSeenMonth = ""
    @AppStorage(ContributionMode.key) private var contributionTaxFirst = true

    let session: ReviewSession
    /// 점검 화면 안에 밀어 넣어 열렸을 때 (144-B) — 닫기는 점검 창을 통째로
    /// 닫는다. 현황판에서 지난 점검을 열 때는 nil 이라 제 창으로 뜬다.
    var onClose: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }
    /// 별점 창은 **축하가 있는 주에만** 띄운다 (docs/10 §3-4). 아무 때나 띄우면
    /// 별 셋, 기쁜 순간에 띄우면 별 다섯이다. 애플이 1년에 세 번으로 막으므로
    /// 우리 쪽에서도 90일에 한 번만 청한다.
    @Environment(\.requestReview) private var requestReview
    @Fetched private var sessions: [ReviewSession]
    @Fetched private var snapshots: [Snapshot]
    @Fetched(sort: \CashEvent.date) private var cashEvents: [CashEvent]
    /// 이 주의 축하 (88번).
    @Fetched(sort: \ChangeLog.at, order: .reverse) private var logs: [ChangeLog]
    @Fetched(sort: \IncomeStream.sortIndex) private var incomes: [IncomeStream]

    /// 화면의 모든 숫자를 이 스냅샷 하나에서 읽는다.
    /// 현재 값과 섞으면 과거 점검을 열었을 때 총액과 구성원별 합이 어긋난다.
    private var snapshot: Snapshot? {
        snapshots.first { ReviewWeek.isSameWeek($0.weekAnchor, session.weekAnchor) }
    }

    private var streak: Int {
        ReviewWeek.streak(
            completedAnchors: sessions.filter(\.isComplete).map(\.weekAnchor),
            asOf: .now
        )
    }

    private var change: Money { Money(minorUnits: session.changeMinor, currency: .krw) }
    private var total: Money { Money(minorUnits: session.totalValueMinor, currency: .krw) }
    private var isFirstEver: Bool { session.previousTotalValueMinor == 0 }

    private static let reviewAskedKey = "review.lastAskedAt"

    /// 축하 화면이 뜬 지 1.5초 뒤, 90일에 한 번.
    @MainActor
    private func askForReviewIfDue() async {
        let last = UserDefaults.standard.object(forKey: Self.reviewAskedKey) as? Date ?? .distantPast
        guard Date.now.timeIntervalSince(last) > 90 * 86_400 else { return }
        guard SampleData.isActive == false else { return }
        try? await Task.sleep(for: .seconds(1.5))
        UserDefaults.standard.set(Date.now, forKey: Self.reviewAskedKey)
        requestReview()
    }

    var body: some View {
        // **보고 있던 기록이 지워졌다** (크래시 전수 조사, 2026-09-29). 두 사람이 같은 주
        // 점검을 거의 같이 끝내면 `WeekDedup` 이 늦게 끝낸 쪽을 남기고 다른 쪽을 지운다.
        // 지워진 쪽 화면이 열려 있으면 `session.weekAnchor`(nil 을 못 받는 `Date`)를
        // 다시 읽다 189번처럼 죽는다. 전체 화면이라 빈 화면만 그리면 닫을 길이 없다 —
        // 안내와 닫기를 둔다. 이 분기는 `session` 의 칸을 하나도 읽지 않는다.
        if session.isGone {
            mergedNotice
        } else if onClose != nil {
            // 점검 창의 스택에 밀려 들어왔다. 뒤로 가면 안 된다 — 점검은 끝났다.
            content.navigationBarBackButtonHidden(true)
        } else {
            NavigationStack { content }
        }
    }

    private var mergedNotice: some View {
        VStack(spacing: 12) {
            Text("이 주 점검이 다른 기기의 기록과 하나로 합쳐졌습니다")
                .font(.scaled(14, weight: .semibold))
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.center)
            Text("현황판의 지금 할 일 → 이번 주 점검에서 합쳐진 기록을 다시 열 수 있습니다.")
                .font(.scaled(12))
                .foregroundStyle(Color.muted)
                .multilineTextAlignment(.center)
            Button("닫기") { close() }
                .fontWeight(.semibold)
                .padding(.top, 6)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.ground)
    }

    /// 계획선 대비. **본문 밖에서 한 번** 굴린다 (169번 B1) — 예전에는 계산
    /// 속성이라 화면이 다시 그려질 때마다 궤적을 굴렸다. 재료가 바뀌면 다시.
    @State private var planGap: PlanTrack.Gap?
    /// 점검을 막 끝내고 들어왔을 때만 한 번 켠다 — 성공 햅틱의 방아쇠 (217번 2차, 11-13 사용자: "넣기").
    /// 현황판에서 지난 점검을 다시 열 때(`onClose == nil`)는 울리지 않는다.
    @State private var didArrive = false
    /// 이번 주 많이 움직인 종목과 견준 점검의 날짜 (219번 E). 본문 밖에서 한 번 읽는다.
    @State private var movers: (result: WeeklyMovers.Result, since: Date)?

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // CI 가 금액을 뺀 공유 그림을 찍는 자리 (284번) — 공유 창은 시뮬레이터 그림으로 남길 수 없다.
                if PlainShareButton.showsPreview {
                    ReviewShareCard(content: shareContent, plain: true)
                        .environment(\.colorScheme, .light)
                        .padding(16)
                }
                headline
                celebrations
                nextSection
                moverSection
                streakSection
                memberSection
                footer
            }
        }
        // 종이(`canvas`)였다 — 탭 화면과 같은 바탕 위 둥근 카드로 (217번 2차).
        .background(Color.ground)
        .task(id: gapStamp) { planGap = computePlanGap() }
        .task(id: moverStamp) { movers = isFirstEver ? nil : computeMovers() }
        // **점검을 막 끝냈으면 되돌리기 지점을 한 벌 남긴다** (284번 · K18). 화면이 자리 잡은 뒤에 —
        // 지난 점검을 다시 열어 본 것(`onClose == nil`)은 끝낸 것이 아니라 남기지 않는다.
        .task {
            guard onClose != nil, !session.isGone else { return }
            let week = session.weekAnchor
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, !session.isGone else { return }
            RestorePointStore.saveWeekly(week: week, from: context)
        }
        .readableWidth(background: .ground)
        .onAppear { if onClose != nil { didArrive = true } }
        .sensoryFeedback(.success, trigger: didArrive)
        .navigationTitle("점검 완료")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("닫기") { close() }.fontWeight(.semibold)
            }
        }
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("이번 주 변화")
                .font(.scaled(13, weight: .semibold))
                .foregroundStyle(Color.muted)
                .padding(.bottom, 6)

            if isFirstEver {
                Text(Won.abbreviated(total, suffix: "원"))
                    .font(.figure(34, weight: .semibold))
                    .foregroundStyle(Color.ink)
                Text("첫 기록입니다. 다음 주부터 증감이 보입니다.")
                    .font(.scaled(12.5))
                    .foregroundStyle(Color.muted)
                    .padding(.top, 9)
            } else {
                Text(Won.abbreviated(change, suffix: "원", sign: .always))
                    .font(.figure(34, weight: .semibold))
                    .foregroundStyle(session.changeMinor < 0 ? Color.loss : Color.gain)
                Text("\(driftMembers.count > 1 ? "가족 총자산" : "총자산") \(Won.abbreviated(total)) · \(session.enteredCount)건 입력")
                    .font(.scaled(12.5))
                    .foregroundStyle(Color.muted)
                    .padding(.top, 9)

                // **계획선 위인가 아래인가** (docs/08-feedback.md 46번).
                // 숫자를 막 적고 난 이 순간이 그 사실을 볼 가장 좋은 자리다 —
                // 로드맵 M2 도 "점검 완료 화면 포함" 이라고 적어 두었는데
                // 37번에서는 현황판에만 붙이고 여기를 빠뜨렸다.
                if let gap = planGap {
                    Text(gap.textWithLead)
                        .font(.figure(13, weight: .medium))
                        .foregroundStyle(gap.isAhead ? Color.gain : Color.loss)
                        .padding(.top, 6)
                    // **계획선이 얼마인가** (219번 F). 1% 안쪽이면 위 줄이 금액 없이 "계획대로"(예전 "계획선 위에")
                    // 라서 얼마나 붙어 있는지 몰랐다. 1페이지의 `계획 대비 +…` 와 같은 값을 함께 적는다.
                    Text(planLine(gap))
                        .font(.figure(11))
                        .foregroundStyle(Color.muted)
                        .padding(.top, 2)
                }

                // `비중이 어긋난 종목 n개` 는 아래 `다음에 볼 것` 의 누르는 줄이 됐다 (282번) — 예전에는 여기 빨간 글씨로만
                // 있어, 읽고 나서 자산 탭을 찾아가 보기를 바꿔야 했다.
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 8)
    }

    // MARK: - 다음에 볼 것 (282번 · K1)

    /// 줄 하나가 데려가는 곳.
    private enum NextStop {
        case drift, contribution, todos
        /// 회고 — 그 주의 달이 이번 달이면 이번 달, 달이 넘어갔으면 지난달.
        case retrospective(lastMonth: Bool)
        /// 그해의 결산 (283번) — 그해의 마지막 점검일 때 `12월 회고` 자리에.
        case yearEnd(Int)
    }

    /// **이 점검이 그해의 마지막 기록인가** (283번). 그러면 `12월 회고` 대신 그해의 결산을 올린다 — 한 해의 숫자가 다 모였다.
    /// 넘겨 볼 숫자가 없으면(그해에 이 한 번만 적었으면) 올리지 않는다.
    private var closingYear: Int? {
        let candidate: Int?
        // CI 스크린샷이 이 줄을 찍을 수 있게 — 그해의 마지막 주가 아니어도 세운다.
        if ProcessInfo.processInfo.arguments.contains("-showYearEndRow") {
            candidate = Calendar.app.component(.year, from: session.weekAnchor)
        } else {
            candidate = YearEnd.closedYear(byWeek: session.weekAnchor)
        }
        // (`guard let candidate` 로 받지 않는다 — 같은 자리에서 선언한 이름은 다시 묶을 수 없다.)
        guard let year = candidate, YearEndClosing.hasFigures(year: year, snapshots: snapshots) else { return nil }
        return year
    }

    /// **이 점검이 그 달의 마지막 기록인가.** 기록은 주(토요일 기준일)마다 하나라, 다음 주 기준일이 다른 달이면 이 주가 마지막이다.
    /// 그 달의 숫자가 다 모였으니 회고를 볼 때다. 값은 그 달(1 ~ 12).
    private var closingMonth: Int? {
        let calendar = Calendar.app
        let anchor = session.weekAnchor
        guard let next = calendar.date(byAdding: .day, value: 7, to: anchor) else { return nil }
        let month = calendar.component(.month, from: anchor)
        // CI 스크린샷이 이 줄을 찍을 수 있게 — 달의 마지막 주가 아니어도 세운다.
        if ProcessInfo.processInfo.arguments.contains("-showMonthEndRow") { return month }
        return calendar.component(.month, from: next) != month ? month : nil
    }

    /// **다음에 볼 것** (282번, 12-16 사용자: "권장안대로"). 점검을 끝낸 자리에서 이어서 볼 곳을 **누르는 줄**로 둔다 —
    /// 예전에는 `비중이 어긋난 종목 n개` 가 글자로만 나와 길이 끊겼다. 해당하는 줄만 뜨고, 하나도 없으면 카드도 없다.
    /// 누르면 점검 창이 닫히고 그 화면이 열린다.
    @ViewBuilder
    private var nextSection: some View {
        let due = NowItems.due(todos: todos, accounts: accounts)
        let shares = ContributionSeen.isSeen(contributionSeenMonth) ? []
            : NowItems.shares(members: driftMembers, plan: Plan.primary(driftPlans), taxFirst: contributionTaxFirst)
        let drift = driftCount
        let month = closingMonth
        let year = closingYear
        if drift > 0 || !shares.isEmpty || !due.isEmpty || month != nil || year != nil {
            VStack(alignment: .leading, spacing: 0) {
                Text("다음에 볼 것")
                    .font(.scaled(14, weight: .bold))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 20)
                    .padding(.top, 26)
                    .padding(.bottom, 10)

                VStack(spacing: 0) {
                    // 이번 주 입력으로 비중이 어긋난 것 (14번) — 자산 탭을 `비중 어긋남` 보기로 좁혀 연다.
                    if drift > 0 {
                        nextRow(icon: "scalemass", title: "비중이 어긋난 종목 \(drift)개", trailing: "자산",
                                tint: .loss, isFirst: true) { go(.drift) }
                    }
                    // 이번 달 적립 (278번) — 이 달에 아직 안 열어 봤을 때.
                    if !shares.isEmpty {
                        nextRow(icon: "wonsign.circle",
                                title: "이번 달 적립 \(Won.abbreviated(NowItems.total(shares), suffix: "원"))",
                                trailing: "자산", isFirst: drift == 0) { go(.contribution) }
                    }
                    // 챙길 것 · 계좌 만기 — 30일 안이거나 지난 것. 가장 가까운 것의 남은 날을 옆에 적는다.
                    if let first = due.first {
                        nextRow(icon: "checklist", title: "챙길 것 \(due.count)건", trailing: first.text,
                                tint: first.isLate ? .loss : .brand, lateTrailing: first.isLate,
                                isFirst: drift == 0 && shares.isEmpty) { go(.todos) }
                    }
                    // 그해의 마지막 점검 — 한 해의 숫자가 다 모였다 (283번). 12월 회고는 `돌아보기` 에 그대로 있다.
                    if let year {
                        nextRow(icon: "flag.checkered", title: "\(year)년 결산", trailing: "넘겨 보기",
                                isFirst: drift == 0 && shares.isEmpty && due.isEmpty) {
                            go(.yearEnd(year))
                        }
                    } else if let month {
                        // 그 달의 마지막 점검 — 달의 숫자가 다 모였다.
                        let isLastMonth = month != Calendar.app.component(.month, from: .now)
                        nextRow(icon: "clock.arrow.circlepath", title: "\(month)월 회고", trailing: "돌아보기",
                                isFirst: drift == 0 && shares.isEmpty && due.isEmpty) {
                            go(.retrospective(lastMonth: isLastMonth))
                        }
                    }
                }
                .cardSurface()
            }
        }
    }

    /// 누르는 줄 하나. 첫 줄이 아니면 위에 가는 줄을 긋는다 — 줄 사이에만 (217번).
    private func nextRow(icon: String, title: String, trailing: String, tint: Color = .brand,
                         lateTrailing: Bool = false, isFirst: Bool,
                         action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            if !isFirst {
                Rectangle().fill(Color.rule).frame(height: 1)
                    .padding(.leading, Card.inset + Font.scaledLength(24) + 12)
            }
            Button(action: action) {
                HStack(spacing: 12) {
                    Image(systemName: icon)
                        .font(.scaled(15, weight: .regular))
                        .foregroundStyle(tint)
                        .frame(width: Font.scaledLength(24))
                    Text(title)
                        .font(.figure(13.5, weight: .semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(trailing)
                        .font(.figure(12))
                        .foregroundStyle(lateTrailing ? Color.loss : Color.muted)
                        .fixedSize()
                    Image(systemName: "chevron.right")
                        .font(.scaled(11, weight: .semibold))
                        .foregroundStyle(Color.faint)
                }
                .padding(.horizontal, Card.inset)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// 줄을 눌렀다 — 갈 곳을 적어 두고 창을 닫는다. **탭은 지금 바꾼다** — 창이 내려가면 그 탭이 드러난다.
    private func go(_ stop: NextStop) {
        let route = AppRoute.shared
        switch stop {
        case .drift:
            route.wantsDriftFilter = true
            route.selectedTab = RootView.Tab.assets
        case .contribution:
            route.selectedTab = RootView.Tab.assets
            if onClose != nil {
                // 시트는 내려가는 창 위로 못 선다 — 점검 창이 다 내려간 뒤 `RootView` 가 연다.
                route.afterReview = AppRoute.AfterReview(stop: .contribution, at: .now)
            } else {
                // 제 창으로 떠 있었다(CI 스크린샷의 길) — 내려갈 시간을 주고 연다.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(700))
                    route.wantsContribution = true
                }
            }
        case .todos:
            route.wantsTodos = true
            route.selectedTab = RootView.Tab.plan
        case .retrospective(let lastMonth):
            if lastMonth {
                route.retrospectiveFromLastMonth = true
            } else {
                route.retrospectiveFromThisMonth = true
            }
            route.wantsRetrospective = true
            route.selectedTab = RootView.Tab.lookBack
        case .yearEnd(let year):
            // 결산은 탭 바깥의 전체 화면이다 — 내려가는 창 위로는 못 선다(`이번 달 적립` 과 같은 길).
            let target = YearEndClosing.route(for: year, sessions: sessions)
            if onClose != nil {
                route.afterReview = AppRoute.AfterReview(stop: .yearEnd(target), at: .now)
            } else {
                // 제 창으로 떠 있었다(현황판에서 지난 점검을 연 길 · CI 스크린샷) — 내려갈 시간을 주고 연다.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(700))
                    route.yearEnd = target
                }
            }
        }
        close()
    }

    /// `계획선 12억 3,400만` — 차이는 위 줄(`계획보다 … 뒤에 있습니다`)이 이미 말하므로 되풀이하지 않는다
    /// (빌드 143 체크리스트 5, 11-19 사용자). 위 줄에 금액이 없는 1% 안쪽(`계획대로 가고 있습니다`)만
    /// `· 계획 대비 −167만 · 1% 안쪽` 을 덧붙인다.
    private func planLine(_ gap: PlanTrack.Gap) -> String {
        let onPlan = "계획선 \(Won.abbreviated(gap.onPlan))"
        guard gap.isWithinBand else { return onPlan }
        return onPlan + " · 계획 대비 \(Won.compact(gap.delta, sign: .always)) · 1% 안쪽"
    }

    /// 이 점검 시점의 총액을 계획선과 견준다. 지난 점검을 열어 봐도
    /// **그때 기준**으로 맞게 나온다 — 화면의 다른 숫자와 같은 규칙이다.
    private func computePlanGap() -> PlanTrack.Gap? {
        let projection = PlanTrack.projection(plan: Plan.primary(driftPlans), snapshots: snapshots,
                                              cashEvents: cashEvents, incomes: incomes,
                                              members: driftMembers)
        return PlanTrack.gap(projection, actual: total, at: session.weekAnchor)
    }

    /// 계획 · 스냅샷 · 목돈 · 수입 · 구성원이 바뀌면 다시 굴린다.
    private var gapStamp: String {
        [Plan.primary(driftPlans)?.lineFingerprint ?? "",
         "\(snapshots.count)", "\(cashEvents.count)", "\(incomes.count)", "\(driftMembers.count)",
         "\(session.totalValueMinor)", "\(session.weekAnchor.timeIntervalSince1970)"].joined(separator: "|")
    }

    /// 그 주 기록과 그 앞 마지막 점검의 기록을 견준다 (219번 E). 부채 종목은 부호를 뒤집는다.
    private func computeMovers() -> (result: WeeklyMovers.Result, since: Date)? {
        let liabilityIDs = Set(driftMembers
            .flatMap(\.sortedAccounts)
            .filter { $0.kind.isLiability }
            .flatMap(\.sortedHoldings)
            .map(\.id))
        return HoldingRecord.movers(weekAnchor: session.weekAnchor, liabilityIDs: liabilityIDs, in: context)
    }

    /// 이 주의 총액 · 기록 수가 바뀌면 다시 읽는다 — 다른 식구가 이어서 끝낸 경우.
    private var moverStamp: String {
        "\(session.weekAnchor.timeIntervalSince1970)|\(session.totalValueMinor)|\(session.enteredCount)|\(snapshots.count)"
    }

    /// **이번 주 많이 움직인 종목** — 오른 것 위 셋 · 내린 것 아래 셋 (219번 E).
    @ViewBuilder
    private var moverSection: some View {
        if let movers, !movers.result.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("많이 움직인 종목")
                        .font(.scaled(14, weight: .bold))
                        .foregroundStyle(Color.ink)
                    Spacer()
                    Text("\(DateText.short(movers.since)) 점검 대비")
                        .font(.scaled(11.5))
                        .foregroundStyle(Color.muted)
                }
                .padding(.horizontal, 20)
                .padding(.top, 26)
                .padding(.bottom, 10)

                let items = movers.result.gains + movers.result.losses
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.scaled(13.5, weight: .semibold))
                                    .foregroundStyle(Color.ink)
                                    .lineLimit(1)
                                if !item.detail.isEmpty {
                                    Text(item.detail)
                                        .font(.scaled(11))
                                        .foregroundStyle(Color.faint)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                            Text(Won.compact(item.delta, sign: .always))
                                .font(.figure(13.5, weight: .semibold))
                                .foregroundStyle(item.delta.isNegative ? Color.loss : Color.gain)
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .padding(.horizontal, Card.inset)
                        .padding(.vertical, 12)
                        // 줄 사이에만 (217번) — 카드 맨 아래에는 긋지 않는다.
                        if item.id != items.last?.id {
                            Rectangle().fill(Color.rule).frame(height: 1)
                                .padding(.leading, Card.inset)
                        }
                    }
                }
                .cardSurface()
            }
        }
    }

    /// 이 점검 주에 넘긴 선들. 지난 점검을 열어 봐도 그 주의 것이 나온다.
    @ViewBuilder
    private var celebrations: some View {
        let weekEnd = Calendar.app.date(byAdding: .day, value: 7, to: session.weekAnchor) ?? session.weekAnchor
        let items = logs.filter { $0.kind == .milestone && $0.at >= session.weekAnchor && $0.at < weekEnd }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear.frame(height: 0)
                    .task { await askForReviewIfDue() }
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("🎉")
                        VStack(alignment: .leading, spacing: 2) {
                            // 금액 가리기를 거친다 (194번 P2) — 변경 이력(192번 D)과 같은 규칙.
                            Text(ChangeLogView.shown(item.subject, of: item.kind, isSubject: true,
                                                     hidden: hideAmounts))
                                .font(.scaled(14, weight: .bold))
                                .foregroundStyle(Color.ink)
                            Text(ChangeLogView.shown(item.summary, of: item.kind, isSubject: false,
                                                     hidden: hideAmounts))
                                .font(.scaled(11))
                                .foregroundStyle(Color.muted)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.horizontal, Card.inset)
            .padding(.vertical, 14)
            // 축하는 금 — 드문 순간에만 쓰는 색 (원칙 3).
            .cardSurface(.goldSoft)
            .padding(.top, 16)
        }
    }

    private var streakSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("연속 기록")
                    .font(.scaled(14, weight: .bold))
                    .foregroundStyle(Color.ink)
                Spacer()
                Text("\(streak)주")
                    .font(.figure(13, weight: .bold))
                    .foregroundStyle(Color.ink)
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 10)

            VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                ForEach(0..<min(max(streak, 1), 16), id: \.self) { offset in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color.brand.opacity(0.25 + 0.75 * Double(offset + 1) / Double(max(streak, 1))))
                        .frame(width: 11, height: 11)
                }
                Spacer()
            }

            Text(streak <= 1
                 ? "다음 \(ReviewSettings.weekdayName)에 또 적으면 연속 기록이 시작됩니다."
                 : "\(streak)주째 거르지 않았습니다.")
                .font(.scaled(12))
                .foregroundStyle(Color.muted)
                .padding(.top, 10)
            }
            .padding(.horizontal, Card.inset)
            .padding(.vertical, 16)
            .cardSurface()
        }
    }

    @ViewBuilder
    private var memberSection: some View {
        let lines = snapshot?.sortedLines ?? []
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("구성원별")
                        .font(.scaled(14, weight: .bold))
                        .foregroundStyle(Color.ink)
                    Spacer()
                    Text("이 점검 시점 기준")
                        .font(.scaled(11.5))
                        .foregroundStyle(Color.muted)
                }
                .padding(.horizontal, 20)
                .padding(.top, 26)
                .padding(.bottom, 10)

                VStack(spacing: 0) {
                ForEach(lines) { line in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.memberName.isEmpty ? "이름 없음" : line.memberName)
                                .font(.scaled(13.5, weight: .semibold))
                                .foregroundStyle(Color.ink)
                            // 이 주에 그 사람 몫이 적혔나, 몇 주째인가 (C8).
                            Text(memberLine(line.memberID))
                                .font(.scaled(11))
                                .foregroundStyle(Color.faint)
                        }
                        Spacer()
                        Text(Won.abbreviated(Money(minorUnits: line.valueMinor, currency: .krw)))
                            .font(.figure(13.5, weight: .semibold))
                            .foregroundStyle(Color.member(line.sortIndex))
                    }
                    .padding(.horizontal, Card.inset)
                    .padding(.vertical, 12)
                    // 줄 사이에만 (217번) — 카드 맨 아래에는 긋지 않는다.
                    if line.id != lines.last?.id {
                        Rectangle().fill(Color.rule).frame(height: 1)
                            .padding(.leading, Card.inset)
                    }
                }
                }
                .cardSurface()
            }
        }
    }

    /// 이 점검 시점 기준이다 — 지난 점검을 열어 봐도 그때의 연속 주가 나온다.
    private func memberLine(_ memberID: UUID) -> String {
        let entered = session.enteredMemberIDSet.contains(memberID)
        let streak = ReviewSession.memberStreak(memberID, sessions: sessions, asOf: session.weekAnchor)
        if !entered { return streak > 0 ? "이번 주 안 적음 · 지난 \(streak)주 연속" : "이번 주 안 적음" }
        return streak > 1 ? "\(streak)주 연속" : "이번 주 적음"
    }

    private var footer: some View {
        VStack(spacing: 10) {
            // **그림으로 가족 단톡에** (219번 G). 주 단추는 `현황판에서 보기` 하나라 이것은 옅은 캡슐(원칙 6).
            if !session.isGone {
                Button {
                    ReviewShareCard.share(shareContent)
                } label: {
                    Label("그림으로 공유", systemImage: "square.and.arrow.up")
                        .font(.scaled(14, weight: .medium))
                        .foregroundStyle(Color.brand)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.brandSoft, in: Capsule())
                }
                // 가족 밖에 보여 줄 때 — 금액 대신 비율 · 주수 · 계획 대비만 (284번 · K13).
                PlainShareButton { ReviewShareCard.share(shareContent, plain: true) }
                Text(PlainShareButton.footnote)
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }
            Button {
                close()
            } label: {
                // 각진 검은 단추였다 — 주 단추는 채운 캡슐 하나(217번, 원칙 6).
                Text("현황판에서 보기")
                    .font(.scaled(14, weight: .semibold))
                    .foregroundStyle(Color.onBrand)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Color.brand, in: Capsule())
            }
            Text("다음 점검 \(nextReviewText) \(ReviewSettings.weekdayName)")
                .font(.scaled(11))
                .foregroundStyle(Color.faint)
        }
        .padding(20)
    }

    /// 공유 그림에 넘길 값 — 화면과 같은 스냅샷 · 같은 계산에서 (219번 G).
    private var shareContent: ReviewShareCard.Content {
        let lines = snapshot?.sortedLines ?? []
        return .init(
            weekAnchor: session.weekAnchor,
            isFirst: isFirstEver,
            change: change,
            total: total,
            totalLabel: driftMembers.count > 1 ? "가족 총자산" : "총자산",
            enteredCount: session.enteredCount,
            gap: planGap,
            streak: streak,
            members: lines.map { line in
                ReviewShareCard.MemberLine(id: line.memberID,
                      name: line.memberName.isEmpty ? "이름 없음" : line.memberName,
                      value: Money(minorUnits: line.valueMinor, currency: .krw),
                      colorIndex: line.sortIndex)
            },
            movers: movers?.result)
    }

    private var nextReviewText: String {
        DateText.short(ReviewSettings.nextReviewDay())
    }

}
