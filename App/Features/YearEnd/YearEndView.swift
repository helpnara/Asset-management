import Core
import CoreData
import SwiftUI

/// **한 해 결산 · 새해 계획** (docs/08-feedback.md 283번 · docs/17 K4 — 2.0 ③ 해의 리듬).
///
/// 매주(점검) · 매달(적립)에 이어 **해마다** 돌아오는 일이다. 한 해를 옆으로 넘겨 보는 다섯 장 —
/// 한 해의 숫자 · 열두 달 · 우리가 한 일 · 새해에 다시 볼 것 · 올해의 한 줄.
///
/// **새로 적는 값은 없다** (168번 정책). 숫자는 연간 회고가 쓰는 셈 그대로(`Retrospective.summarize` ·
/// `PeriodBars`), 한 줄은 회고의 `원칙대로 했나요?` 칸 그대로(`RetroNoteCard`), 공유도 같은 그림이다.
/// 새 것은 넷째 장 하나 — 계획의 지금 값을 보여 주고 고치는 곳으로 보낸다. 단추는 둘:
/// `…으로 올리기`(계획의 `매월 적립`)와 `이 계획으로 갑니다`(계획의 `마지막 수정` 을 오늘로).
///
/// 탭 바깥의 전체 화면이다 — `AppRoute.yearEnd` 에 실으면 `RootView` 가 띄운다(점검 창과 같은 까닭, 199번 C4).
struct YearEndView: View {
    let route: YearEndRoute

    enum Page: Int, CaseIterable, Identifiable {
        case numbers, months, deeds, newYear, note
        var id: Int { rawValue }
    }

    /// 넷째 장의 줄이 데려가는 곳.
    private enum Stop { case plan, drift, diagnostics }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    /// 계획을 고칠 수 있는 사람(가구 관리자)에게만 단추 둘을 보인다.
    @Environment(\.canManageHousehold) private var canManageHousehold

    @Fetched(sort: \Snapshot.weekAnchor) private var snapshots: [Snapshot]
    @Fetched private var sessions: [ReviewSession]
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched(sort: \CashEvent.date) private var cashEvents: [CashEvent]
    @Fetched(sort: \IncomeStream.sortIndex) private var incomes: [IncomeStream]
    @Fetched(sort: \DiaryEntry.day, order: .reverse) private var diary: [DiaryEntry]
    @Fetched(sort: \ChangeLog.at, order: .reverse) private var logs: [ChangeLog]

    // 금액 가리기는 UserDefaults 를 직접 읽는다. 여기서 @AppStorage 로 한 번
    // 더 붙잡아야 토글한 순간 이 화면이 다시 그려진다.
    @AppStorage(AmountPrivacy.key) private var hideAmounts = false

    @State private var page: Page = YearEndView.argumentPage
    /// 한 해의 요약 · 달 막대 · 어긋난 종목 수. **본문 밖에서 한 번** 만든다(169번 B1) — 요약은 계획선을 굴린다.
    /// 나가는 것은 값뿐이다(관리 객체는 `.task` 안에서 끝난다).
    @State private var summary: Retrospective.Summary?
    @State private var bars: [MonthBar] = []
    @State private var driftCount = 0

    /// 이 화면의 카드 모서리 — 안에 그대로 쓰는 회고 그림(`RetrospectiveChart`) · 한 줄(`RetroNoteCard`)과 같게.
    private static let radius: CGFloat = 12

    private var period: Retrospective.Period { YearEndClosing.period(of: route.year) }
    private var plan: Plan? { Plan.primary(plans) }

    /// 그해를 닫는 때에만 `새해에 다시 볼 것` 이 있다 — 지난 해 결산을 다시 열면 네 장.
    private var pages: [Page] {
        route.isClosing ? Page.allCases : Page.allCases.filter { $0 != .newYear }
    }

    private var pageIndex: Int { pages.firstIndex(of: page) ?? 0 }
    private var isLastPage: Bool { page == pages.last }

    var body: some View {
        // 연도는 글자로 만들어 건넨다 — 숫자를 그대로 끼우면 `2,026년` 으로 찍힌다.
        let title = "\(route.year)년 결산"
        NavigationStack {
            // 넘기는 틀과 아래 띠를 세로로 쌓는다 — 띠가 장의 끝을 가리지 않고, 한 줄을 적을 때는 자판 위로 함께 올라온다.
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    ForEach(pages) { item in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                content(item)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .readableWidth()
                        .tag(item)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                bottomBar
            }
            // 바탕은 위 제목 줄 뒤 · 아래 홈 막대 뒤까지 깐다(색으로 주는 바탕은 안전 영역을 넘어간다).
            .background(Color.ground)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("닫기") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Text(verbatim: "\(pageIndex + 1) / \(pages.count)")
                        .font(.figure(12))
                        .foregroundStyle(Color.muted)
                        .accessibilityLabel(Text(verbatim: "\(pages.count)장 가운데 \(pageIndex + 1)장"))
                }
            }
        }
        .task(id: stamp) { compute() }
        // **끝까지 넘겨 봤으면** 이 기기의 현황판 줄을 끈다(`이번 달 적립` 과 같은 기억 방식). 닫는 때에 연 결산만.
        .onChange(of: page, initial: true) { _, now in
            if route.isClosing, now == pages.last { YearEndSeen.markSeen(route.year) }
        }
    }

    // MARK: - 셈

    /// 재료가 달라지면 다시 센다 — 기록 · 계획 값 · 일기 · 이력.
    private var stamp: String {
        ["\(route.year)", "\(snapshots.count)", "\(snapshots.last?.netWorthMinor ?? 0)",
         "\(sessions.count)", plan?.lineFingerprint ?? "", "\(members.count)",
         "\(cashEvents.count)", "\(incomes.count)", "\(diary.count)", "\(logs.count)"]
            .joined(separator: "|")
    }

    private func compute() {
        let plan = self.plan
        let period = self.period
        summary = Retrospective.summarize(period: period, snapshots: snapshots, sessions: sessions,
                                          members: members, plan: plan, cashEvents: cashEvents,
                                          incomes: incomes, diary: diary, logs: logs)
        bars = PeriodBars.months(from: period.start, to: period.end, points: weeklyValues,
                                 monthlyContribution: monthlyContribution,
                                 schedule: plan?.contributionSchedule(members: members),
                                 lumps: lumps)
        let tolerance = plan?.driftTolerance ?? Allocation.Tolerance()
        driftCount = members.reduce(0) { $0 + $1.driftingHoldingCount(tolerance: tolerance) }
    }

    /// 주별 순자산 — 관리 객체는 여기서 값으로 바꾼다.
    private var weeklyValues: [WeeklyValue] {
        snapshots.map { WeeklyValue(date: $0.weekAnchor, value: Money(minorUnits: $0.netWorthMinor, currency: .krw)) }
    }

    private var lumps: [DatedAmount] {
        cashEvents.map { DatedAmount(date: $0.date, amount: $0.amount) }
    }

    /// 계획이 실제로 굴리는 월 적립 — 구성원별로 나눠 넣으면 그 합(51번).
    private var monthlyContribution: Money {
        plan?.effectiveMonthlyContribution(members: members) ?? .zero(.krw)
    }

    // MARK: - 장

    @ViewBuilder
    private func content(_ item: Page) -> some View {
        if let summary {
            if summary.hasRecords {
                switch item {
                case .numbers: numbersPage(summary)
                case .months: monthsPage(summary)
                case .deeds: deedsPage(summary)
                case .newYear: newYearPage
                case .note: notePage(summary)
                }
            } else {
                heading("\(route.year)년", nil)
                Text("이 해에는 넘겨 볼 기록이 아직 없습니다.")
                    .font(.scaled(13))
                    .foregroundStyle(Color.muted)
            }
        }
    }

    // MARK: 1 — 한 해의 숫자

    @ViewBuilder
    private func numbersPage(_ summary: Retrospective.Summary) -> some View {
        // 닫는 때가 아닌데 올해를 열었으면 아직 가는 중이다 — 회고의 기간 줄과 같은 말.
        heading("한 해의 숫자", period.isCurrent() && !route.isClosing ? "진행 중 · 오늘까지" : nil)

        card {
            VStack(alignment: .leading, spacing: 5) {
                if let change = yearChange(summary) {
                    Text(Won.abbreviated(change, suffix: "원", sign: .always))
                        .font(.figure(36, weight: .semibold))
                        .foregroundStyle(change.isNegative ? Color.loss : Color.gain)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                } else if let end = summary.endTotal {
                    Text(Won.abbreviated(end, suffix: "원"))
                        .font(.figure(36, weight: .semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                if let base = summary.baseTotal, let end = summary.endTotal {
                    Text("\(Won.abbreviated(base)) → \(Won.abbreviated(end))")
                        .font(.figure(13))
                        .foregroundStyle(Color.muted)
                    // 쓰기 시작한 해는 첫 기록에서 잰다 — 1월 1일부터의 숫자로 읽히지 않게.
                    if summary.measuredFromFirstRecord, let first = summary.firstRecord {
                        Text("첫 기록 \(DateText.short(first))부터")
                            .font(.figure(11.5))
                            .foregroundStyle(Color.muted)
                    }
                } else {
                    Text("첫 기록입니다 · 다음 점검부터 증감이 보입니다")
                        .font(.scaled(11.5))
                        .foregroundStyle(Color.muted)
                }
                if let text = summary.planGapText {
                    Text(text)
                        .font(.figure(13, weight: .medium))
                        .foregroundStyle(summary.planGapIsAhead ? Color.gain : Color.loss)
                        .padding(.top, 3)
                }
            }
            if let split = summary.attribution {
                rule.padding(.vertical, 14)
                HStack(spacing: 0) {
                    stat("증감", Won.compact(split.change, sign: .always),
                         split.change.isNegative ? Color.loss : Color.gain)
                    stat("넣은 돈", Won.compact(split.contributed, sign: .always), Color.ink)
                    stat("자란 돈", Won.compact(split.gained, sign: .always),
                         split.gained.isNegative ? Color.loss : Color.gain)
                }
            }
        }

        if summary.attribution != nil {
            footnote("넣은 돈은 그때그때의 월 적립을 날수로 나눠 어림한 값입니다.")
        }
    }

    /// 한 해의 증감 — 회고와 같은 값. 계획이 없어 나눠 보지 못해도 증감은 낸다.
    private func yearChange(_ summary: Retrospective.Summary) -> Money? {
        if let change = summary.attribution?.change { return change }
        guard let base = summary.baseTotal, let end = summary.endTotal else { return nil }
        return end - base
    }

    private func stat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.scaled(11.5))
                .foregroundStyle(Color.muted)
            Text(value)
                .font(.figure(15, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 2 — 열두 달

    @ViewBuilder
    private func monthsPage(_ summary: Retrospective.Summary) -> some View {
        heading("열두 달", nil)

        // 연간 회고의 그림 그대로 (276 · 277번).
        RetrospectiveChart(period: period, points: weeklyValues,
                           monthlyContribution: monthlyContribution,
                           schedule: plan?.contributionSchedule(members: members), lumps: lumps)

        // 자란 돈(증감 − 넣은 돈)으로 고른다. 자란 달 · 줄어든 달이 없으면 그 줄도 없다.
        let extremes = YearEnd.extremes(of: bars)
        if extremes.best != nil || extremes.worst != nil {
            card {
                if let best = extremes.best {
                    extremeRow("가장 많이 자란 달", best)
                }
                if extremes.best != nil, extremes.worst != nil {
                    rule.padding(.vertical, 12)
                }
                if let worst = extremes.worst {
                    extremeRow("가장 많이 줄어든 달", worst)
                }
            }
        }

        if !summary.milestones.isEmpty {
            card {
                Text("넘은 고개").eyebrowStyle().padding(.bottom, 8)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(summary.milestones, id: \.self) { title in
                        HStack(spacing: 6) {
                            Text("🎉")
                            // 금액 가리기를 거친다 — 회고 카드와 같은 문(195번).
                            Text(ChangeLogView.shown(title, of: .milestone, isSubject: true,
                                                     hidden: AmountPrivacy.isHidden))
                                .font(.scaled(13, weight: .medium))
                                .foregroundStyle(Color.ink)
                        }
                    }
                }
            }
        }
    }

    private func extremeRow(_ label: String, _ bar: MonthBar) -> some View {
        let gained = bar.attribution?.gained ?? .zero(.krw)
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.scaled(11.5))
                    .foregroundStyle(Color.muted)
                Text(verbatim: "\(Calendar.app.component(.month, from: bar.monthStart))월")
                    .font(.scaled(16, weight: .semibold))
                    .foregroundStyle(Color.ink)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text("자란 돈")
                    .font(.scaled(11.5))
                    .foregroundStyle(Color.muted)
                Text(Won.compact(gained, sign: .always))
                    .font(.figure(16, weight: .semibold))
                    .foregroundStyle(gained.isNegative ? Color.loss : Color.gain)
            }
        }
    }

    // MARK: 3 — 우리가 한 일

    @ViewBuilder
    private func deedsPage(_ summary: Retrospective.Summary) -> some View {
        heading("우리가 한 일", nil)

        card {
            Text("주간 점검").eyebrowStyle().padding(.bottom, 6)
            Text(verbatim: "\(summary.reviewedWeeks) / \(summary.weeksInPeriod)주")
                .font(.figure(36, weight: .semibold))
                .foregroundStyle(Color.ink)
            if let note = weeksNote(summary) {
                Text(note)
                    .font(.figure(11.5))
                    .foregroundStyle(Color.muted)
                    .padding(.top, 3)
            }
        }

        if !summary.members.isEmpty {
            card {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(summary.members) { member in
                        HStack(spacing: 6) {
                            Circle().fill(Color.member(member.colorIndex)).frame(width: 7, height: 7)
                            Text(member.name)
                                .font(.scaled(13))
                                .foregroundStyle(Color.ink)
                                .lineLimit(1)
                            Text(verbatim: "\(member.enteredWeeks)주 적음")
                                .font(.scaled(11))
                                .foregroundStyle(Color.muted)
                            Spacer(minLength: 6)
                            if let change = member.change {
                                Text(Won.compact(change, sign: .always))
                                    .font(.figure(12.5, weight: .medium))
                                    .foregroundStyle(change.isNegative ? Color.loss : Color.gain)
                            }
                            if let end = member.end {
                                Text(Won.compact(end))
                                    .font(.figure(12.5, weight: .medium))
                                    .foregroundStyle(Color.ink)
                                    .frame(minWidth: Font.scaledLength(64), alignment: .trailing)
                            }
                        }
                    }
                }
            }
        }

        card {
            line("목 · 실 · 감", "\(summary.diaryDays)일 적음")
            if summary.structureChanges + summary.planChanges > 0 {
                rule.padding(.vertical, 11)
                line("바꾼 것", "계좌·종목 \(summary.structureChanges)건 · 계획 \(summary.planChanges)건")
            }
        }
    }

    /// `첫 기록부터 · 총액만 1주` — 해당하는 것만.
    private func weeksNote(_ summary: Retrospective.Summary) -> String? {
        var parts: [String] = []
        if summary.firstRecord != nil { parts.append("첫 기록부터") }
        if summary.totalOnlyWeeks > 0 { parts.append("총액만 \(summary.totalOnlyWeeks)주") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.scaled(13))
                .foregroundStyle(Color.muted)
            Spacer(minLength: 8)
            Text(value)
                .font(.figure(13, weight: .medium))
                .foregroundStyle(Color.ink)
        }
    }

    // MARK: 4 — 새해에 다시 볼 것

    @ViewBuilder
    private var newYearPage: some View {
        heading("새해에 다시 볼 것", "지금 계획의 값입니다. 누르면 고치는 곳으로 갑니다.")

        let limitKinds = self.limitKinds
        card {
            contributionRow
            rule
            planRow(icon: "chart.line.uptrend.xyaxis", title: "기대수익률 · 물가", lines: [ratesLine]) {
                go(.plan)
            }
            rule
            planRow(icon: "scalemass", title: "목표 비중",
                    lines: [driftCount > 0 ? "어긋난 종목 \(driftCount)개" : "어긋난 종목이 없습니다"]) {
                go(.drift)
            }
            if !limitKinds.isEmpty {
                rule
                planRow(icon: "hourglass", title: "세제혜택 한도",
                        lines: [limitKinds.map(\.label).joined(separator: " · "),
                                "새해에는 넣은 돈을 0부터 다시 셉니다"]) {
                    go(.diagnostics)
                }
            }
        }

        confirmSection

        // 292번부터 넣은 돈은 그때의 금액으로 센다 — 올려도 지난 회고는 움직이지 않는다(예전 글은 그 반대를 알렸다).
        footnote("금액을 올리면 그날부터의 계획선과 넣은 돈 어림이 새 금액을 씁니다. 지나온 계획선과 지난 회고는 그대로입니다.")
    }

    /// `매월 적립` 줄 — 지금 금액과 계획의 가정, 그리고 관리자에게는 `…으로 올리기`.
    @ViewBuilder
    private var contributionRow: some View {
        planRow(icon: "wonsign.circle", title: "매월 적립",
                value: Won.abbreviated(monthlyContribution, suffix: "원"),
                lines: contributionLines) {
            go(.plan)
        }
        if canManageHousehold, let plan,
           let offer = YearEndClosing.raiseOffer(plan: plan, year: route.year, logs: logs) {
            // 금액 가리기가 켜져 있으면 단추에도 금액을 적지 않는다.
            Button(hideAmounts ? "증가율만큼 올리기"
                               : "\(KoreanAmountFormatter.abbreviated(offer, suffix: "원"))으로 올리기") {
                YearEndClosing.raise(plan, to: offer, in: context)
            }
            .buttonStyle(SecondaryCapsule())
            .padding(.leading, Font.scaledLength(24) + 12)
            .padding(.bottom, 13)
        }
    }

    private var contributionLines: [String] {
        guard let plan else { return [] }
        var lines: [String] = []
        if plan.usesMemberContributions { lines.append("구성원별로 나눠 넣고 있습니다") }
        // `계획` 탭의 `적립액 연 증가율` — 계획선은 월 적립이 해마다 이만큼 는다고 보고 굴러간다.
        if plan.contributionGrowthBP > 0 {
            let growth = "\(PercentFormatter.oneDecimal(plan.contributionGrowth.fraction))%"
            lines.append("계획은 해마다 \(growth) 늘린다고 가정합니다")
        } else {
            lines.append("계획은 해마다 같은 금액을 넣는다고 가정합니다")
        }
        if let changed = YearEndClosing.contributionChangedAt(inWindowOf: route.year, logs: logs) {
            lines.append("\(DateText.full(changed)) 에 고쳤습니다")
        }
        return lines
    }

    /// `연 6.5% · 은퇴 후 4.0% · 물가 2.5%` — `계획` 탭의 세 칸과 같은 값 · 같은 자리수.
    private var ratesLine: String {
        guard let plan else { return "" }
        func percent(_ ratio: Ratio) -> String { "\(PercentFormatter.oneDecimal(ratio.fraction))%" }
        return "연 \(percent(plan.annualReturn)) · 은퇴 후 \(percent(plan.postRetirementReturn)) · 물가 \(percent(plan.inflation))"
    }

    /// 가진 세제혜택 계좌의 종류 — IRP · 연금저축 · ISA 가운데 있는 것만, 정해진 순서로.
    private var limitKinds: [AccountKind] {
        let present = Set(members.filter { !$0.isGone }
            .flatMap(\.sortedAccounts)
            .filter { !$0.isArchived && $0.kind.hasContributionLimit }
            .map(\.kind))
        return [AccountKind.irp, .pensionSavings, .isa].filter { present.contains($0) }
    }

    /// 누르는 줄 하나 — 아이콘 · 제목(아래 몇 줄) · 오른쪽 값 · 꺾쇠.
    private func planRow(icon: String, title: String, value: String = "", lines: [String],
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.scaled(15, weight: .regular))
                    .foregroundStyle(Color.brand)
                    .frame(width: Font.scaledLength(24))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.scaled(14, weight: .semibold))
                        .foregroundStyle(Color.ink)
                    ForEach(lines.filter { !$0.isEmpty }, id: \.self) { text in
                        Text(text)
                            .font(.figure(11.5))
                            .foregroundStyle(Color.muted)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if !value.isEmpty {
                    Text(value)
                        .font(.figure(13.5, weight: .semibold))
                        .foregroundStyle(Color.ink)
                        .fixedSize()
                }
                Image(systemName: "chevron.right")
                    .font(.scaled(11, weight: .semibold))
                    .foregroundStyle(Color.faint)
                    .padding(.top, 3)
            }
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// **이 계획으로 갑니다** — 값은 그대로 두고 계획을 다시 본 것으로 적는다. 이미 적었으면 그 날짜를 보인다.
    @ViewBuilder
    private var confirmSection: some View {
        if let done = YearEndClosing.confirmation(of: route.year, logs: logs) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.scaled(16))
                    .foregroundStyle(Color.gain)
                VStack(alignment: .leading, spacing: 2) {
                    Text(YearEndClosing.confirmSummary(closing: route.year))
                        .font(.scaled(14, weight: .semibold))
                        .foregroundStyle(Color.ink)
                    Text("\(DateText.full(done.at)) 확인" + (done.actor.isEmpty ? "" : " · \(done.actor)"))
                        .font(.figure(11.5))
                        .foregroundStyle(Color.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)
        } else if canManageHousehold, let plan {
            Button("이 계획으로 갑니다") {
                YearEndClosing.confirm(plan, closing: route.year, in: context)
            }
            .buttonStyle(PrimaryCapsule(fullWidth: true))
            .padding(.top, 4)
            footnote("값은 그대로 두고, 계획을 오늘 다시 본 것으로 변경 이력에 적습니다.")
        }
    }

    /// 줄을 눌렀다 — 갈 곳을 적어 두고 결산을 닫는다. 탭은 지금 바꾼다 — 창이 내려가면 그 탭이 드러난다.
    private func go(_ stop: Stop) {
        let app = AppRoute.shared
        switch stop {
        case .plan:
            // `만약에` 를 보던 채였어도, 안쪽 화면을 열어 둔 채였어도 계획 맨 앞으로 (281 · 288번).
            app.openPlan()
        case .drift:
            // 어긋난 종목이 있을 때만 좁혀 연다 — 없으면 좁힌 목록이 빈다.
            if driftCount > 0 { app.wantsDriftFilter = true }
            app.selectedTab = RootView.Tab.assets
        case .diagnostics:
            app.wantsDiagnostics = true
            app.selectedTab = RootView.Tab.lookBack
        }
        dismiss()
    }

    // MARK: 5 — 올해의 한 줄

    @ViewBuilder
    private func notePage(_ summary: Retrospective.Summary) -> some View {
        heading(noteTitle, nil)

        // 연간 회고 아래의 그 칸이다 (256번 B) — 여기서 적으면 회고에도 보인다.
        RetroNoteCard(period: period)

        Button {
            RetrospectiveCard.share(summary)
        } label: {
            Label("그림으로 공유", systemImage: "square.and.arrow.up")
                .font(.scaled(13.5, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .buttonStyle(.bordered)
        .tint(Color.ink)

        // 가족 밖에 보여 줄 때 — 금액 대신 비율 · 주수 · 계획 대비만 (284번 · K13).
        PlainShareButton { RetrospectiveCard.share(summary, plain: true) }

        footnote(PlainShareButton.footnote)
    }

    /// 올해를 닫는 12월에는 `올해의 한 줄`, 해가 넘어간 뒤에는 `2026년의 한 줄`.
    private var noteTitle: String {
        route.year == Calendar.app.component(.year, from: .now) ? "올해의 한 줄" : "\(route.year)년의 한 줄"
    }

    // MARK: - 부품

    /// 장의 머리 — 큰 제목과 (있으면) 작은 설명.
    private func heading(_ title: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.scaled(22, weight: .bold))
                .foregroundStyle(Color.ink)
            if let detail {
                Text(detail)
                    .font(.scaled(13))
                    .foregroundStyle(Color.muted)
                    .lineSpacing(3)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    /// 둥근 카드 한 장 — 줄은 안에서 세로로 쌓는다.
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.raised, in: RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
    }

    private var rule: some View {
        Rectangle().fill(Color.rule).frame(height: 1)
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.scaled(11))
            .foregroundStyle(Color.faint)
            .lineSpacing(3)
            .padding(.horizontal, 4)
    }

    /// 아래 띠 — 어느 장인지와 `다음`. 마지막 장에서는 `닫기`.
    private var bottomBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(pages) { item in
                    Circle()
                        .fill(item == page ? Color.brand : Color.rule)
                        .frame(width: 7, height: 7)
                }
            }
            .accessibilityHidden(true)
            Spacer(minLength: 8)
            Button(isLastPage ? "닫기" : "다음") {
                if isLastPage { dismiss() } else { advance() }
            }
            .buttonStyle(SecondaryCapsule())
        }
        .padding(.horizontal, Card.margin)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
    }

    private func advance() {
        let index = pageIndex
        guard index + 1 < pages.count else { return }
        withAnimation { page = pages[index + 1] }
    }

    /// CI 스크린샷이 장마다 찍을 수 있게 — `-yearEndPage months` (numbers · months · deeds · newYear · note).
    private static var argumentPage: Page {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-yearEndPage"),
              arguments.indices.contains(index + 1) else { return .numbers }
        switch arguments[index + 1] {
        case "months": return .months
        case "deeds": return .deeds
        case "newYear": return .newYear
        case "note": return .note
        default: return .numbers
        }
    }
}
