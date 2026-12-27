import Core
import CoreData
import SwiftUI
import UIKit

/// **월간 · 연간 회고** (docs/08-feedback.md 86 · 87번, C4 · C5).
///
/// "9월 요약: +N · 넣은 N · 자란 N · 점검 4/4주 · 조치 3→2" — 매주 점검의
/// 보상이 한 달 단위로도 있어야 계속 쓴다. 연간은 같은 틀의 연말 결산이다.
/// 계산은 `Retrospective.summarize` 가 하고, 이 화면과 공유용 그림이 같은 값을 쓴다.
struct RetrospectiveView: View {
    /// **돌아보기 탭의 첫 화면으로 설 때** (281번) — 위에 네 칸 카드와 `회고` 머리글을 얹고 제목은 탭 이름을 쓴다.
    /// 끄면 예전처럼 `회고` 한 화면이다.
    var showsShortcuts = false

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

    @State private var scope: Retrospective.Scope = RetrospectiveView.argumentScope
    /// 월간은 지난달에서, 연간은 올해에서 시작한다 — 회고는 뒤를 본다.
    /// 이번 달에서 시작한다 (141번). 예전에는 지난달이라 열 때마다 8월이었다.
    @State private var monthOffset = 0
    @State private var yearOffset = 0
    /// 알림 · 현황판 카드에서 왔으면 지난달에서 연다 (194번 D1).
    @State private var route = AppRoute.shared

    private var period: Retrospective.Period {
        Retrospective.Period.containing(.now, scope: scope,
                                        offset: scope == .month ? monthOffset : yearOffset)
    }

    private var summary: Retrospective.Summary {
        Retrospective.summarize(period: period, snapshots: snapshots, sessions: sessions,
                                members: members, plan: Plan.primary(plans), cashEvents: cashEvents,
                                incomes: incomes, diary: diary, logs: logs)
    }

    var body: some View {
        // 한 번 그릴 때 한 번만 만든다 (263번 B2) — 예전에는 카드와 공유 단추가 따로 읽어 계획선을 두 번 굴렸다.
        let current = summary
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if showsShortcuts {
                    LookBackShortcuts()
                    // 바탕 위의 머리글 — 현황판의 구역 머리글과 같은 글씨.
                    Text("회고")
                        .font(.scaled(15, weight: .bold))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 4)
                        .padding(.top, 10)
                }
                Picker("범위", selection: $scope) {
                    ForEach(Retrospective.Scope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                periodBar
                    .onChange(of: route.retrospectiveFromLastMonth, initial: true) { _, fromLastMonth in
                        guard fromLastMonth else { return }
                        route.retrospectiveFromLastMonth = false
                        scope = .month
                        monthOffset = -1
                        // 1월 1일이면 지난달은 작년 12월이다 — 연간으로 바꿔도 작년이 보이게.
                        let lastMonth = Retrospective.Period.containing(.now, scope: .month, offset: -1)
                        let thisYear = Retrospective.Period.containing(.now, scope: .year)
                        yearOffset = lastMonth.start < thisYear.start ? -1 : 0
                    }
                    // 점검 완료의 `n월 회고` (282번) — 지난달 · 연간을 보던 채였어도 이번 달을 연다.
                    .onChange(of: route.retrospectiveFromThisMonth, initial: true) { _, fromThisMonth in
                        guard fromThisMonth else { return }
                        route.retrospectiveFromThisMonth = false
                        scope = .month
                        monthOffset = 0
                        yearOffset = 0
                    }
                // **그해의 결산을 넘겨 본다** (283번 · K4) — 연간에서는 늘, 월간에서는 12월을 볼 때.
                // 1월 1일 알림(`지난달 회고가 준비됐습니다`)을 누르면 12월 회고가 열리고 이 줄이 그 위에 있다.
                if let year = yearEndYear {
                    yearEndRow(YearEndClosing.route(for: year, sessions: sessions))
                }
                // CI 가 금액을 뺀 공유 그림을 찍는 자리 (284번) — 공유 창은 시뮬레이터 그림으로 남길 수 없다.
                if PlainShareButton.showsPreview {
                    RetrospectiveCard(summary: current, forPrint: true, plain: true)
                        .environment(\.colorScheme, .light)
                }
                RetrospectiveCard(summary: current)
                // 달마다 · 주마다 그림 (276번) — 월봉 · 연봉 대신 넣은 돈 · 자란 돈 막대.
                RetrospectiveChart(period: period, points: weeklyValues,
                                   monthlyContribution: Plan.primary(plans)?.effectiveMonthlyContribution(members: members)
                                       ?? .zero(.krw),
                                   schedule: Plan.primary(plans)?.contributionSchedule(members: members),
                                   lumps: cashEvents.map { DatedAmount(date: $0.date, amount: $0.amount) })
                // 숫자 아래 — 우리가 한 일 (256번 B). 진행 중인 기간에도 적을 수 있다.
                RetroNoteCard(period: period)

                Button {
                    share()
                } label: {
                    Label("그림으로 공유", systemImage: "square.and.arrow.up")
                        .font(.scaled(13.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .tint(Color.ink)
                .disabled(!current.hasRecords)

                // 가족 밖에 보여 줄 때 — 금액 대신 비율 · 주수 · 계획 대비만 (284번 · K13).
                if current.hasRecords {
                    PlainShareButton { RetrospectiveCard.share(summary, plain: true) }
                }

                Text("넣은 돈은 그때그때의 월 적립을 날수로 나눠 어림한 값입니다. " + PlainShareButton.footnote)
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
                    .lineSpacing(3)
            }
            .padding(16)
        }
        .background(Color.ground)
        .readableWidth()
        .navigationTitle(showsShortcuts ? "돌아보기" : "회고")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 주별 순자산 — 회고 그림의 재료 (276번). 관리 객체는 여기서 값으로 바꾼다.
    private var weeklyValues: [WeeklyValue] {
        snapshots.map { WeeklyValue(date: $0.weekAnchor, value: Money(minorUnits: $0.netWorthMinor, currency: .krw)) }
    }

    private var periodBar: some View {
        HStack {
            // 아이콘만 있는 버튼은 음성 안내 이름을 붙인다 (192번 F).
            Button { step(-1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("이전 기간")
            Spacer()
            VStack(spacing: 1) {
                Text(period.title)
                    .font(.scaled(15, weight: .bold))
                    .foregroundStyle(Color.ink)
                if period.isCurrent() {
                    Text("진행 중 · 오늘까지")
                        .font(.scaled(11))
                        .foregroundStyle(Color.muted)
                }
            }
            Spacer()
            Button { step(1) } label: { Image(systemName: "chevron.right") }
                .disabled(period.isCurrent())
                .accessibilityLabel("다음 기간")
        }
        .font(.scaled(14, weight: .semibold))
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 4)
    }

    private func step(_ delta: Int) {
        if scope == .month { monthOffset += delta } else { yearOffset += delta }
    }

    /// CI 스크린샷이 연간을 바로 찍게 — `-retrospectiveScope year` (283번). 사람이 쓸 때는 늘 월간에서 시작한다.
    private static var argumentScope: Retrospective.Scope {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-retrospectiveScope"),
              arguments.indices.contains(index + 1), arguments[index + 1] == "year" else { return .month }
        return .year
    }

    /// 결산 줄을 세울 해 — 연간은 보는 해, 월간은 12월을 볼 때 그해. 넘겨 볼 숫자(증감)가 있는 해만.
    private var yearEndYear: Int? {
        let calendar = Calendar.app
        if scope == .month, calendar.component(.month, from: period.start) != 12 { return nil }
        let year = calendar.component(.year, from: period.start)
        return YearEndClosing.hasFigures(year: year, snapshots: snapshots) ? year : nil
    }

    /// 누르면 결산이 전체 화면으로 열린다(`RootView`). 그해를 닫는 때면 다섯 장, 아니면 `새해에 다시 볼 것` 없이 네 장.
    private func yearEndRow(_ target: YearEndRoute) -> some View {
        Button {
            route.yearEnd = target
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "flag.checkered")
                    .font(.scaled(15, weight: .medium))
                    .foregroundStyle(Color.brand)
                    .frame(width: Font.scaledLength(24))
                VStack(alignment: .leading, spacing: 2) {
                    // 연도는 글자 그대로 — 숫자로 끼우면 `2,026년` 이 된다.
                    Text(verbatim: "\(target.year)년 결산 넘겨 보기")
                        .font(.scaled(14, weight: .semibold))
                        .foregroundStyle(Color.ink)
                    Text(target.isClosing ? "다섯 장 · 한 해의 숫자부터 새해 계획까지"
                                          : "네 장 · 한 해의 숫자 · 열두 달 · 우리가 한 일 · 한 줄")
                        .font(.scaled(11.5))
                        .foregroundStyle(Color.muted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.scaled(11, weight: .semibold))
                    .foregroundStyle(Color.faint)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 그림으로 만들어 공유 시트를 띄운다 — 결산의 마지막 장도 같은 그림을 쓴다(`RetrospectiveCard.share`).
    private func share() {
        RetrospectiveCard.share(summary)
    }
}

/// 회고 한 장. 화면과 공유 그림이 같은 부품을 쓴다. `forPrint` 면 가리기를
/// 거치지 않고 종이 색으로 그린다.
struct RetrospectiveCard: View {
    let summary: Retrospective.Summary
    var forPrint = false
    /// **금액을 뺀 그림** (284번 · K13) — 금액 대신 비율 · 주수 · 계획선 위의 자리만 담는다. 종이 색으로 그린다
    /// (`forPrint` 와 함께 쓴다).
    var plain = false

    /// **그림으로 만들어 공유 시트를 띄운다.** 그림은 가리기를 거치지 않는다 — 공유하려고 만든 것이니
    /// 숫자가 있어야 한다. 회고 화면과 결산의 마지막 장(283번)이 같은 그림을 낸다.
    @MainActor
    static func share(_ summary: Retrospective.Summary, plain: Bool = false) {
        let renderer = ImageRenderer(content:
            RetrospectiveCard(summary: summary, forPrint: true, plain: plain)
                .frame(width: 420)
                .padding(20)
                .background(Color.white)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = 3
        guard let image = renderer.uiImage else { return }
        let controller = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        guard let top = FamilyShareSheet.topViewController() else { return }
        controller.popoverPresentationController?.sourceView = top.view
        top.present(controller, animated: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(summary.period.title).eyebrowStyle().padding(.bottom, 6)
            if summary.hasRecords {
                headline
                Rectangle().fill(rule).frame(height: 1).padding(.vertical, 12)
                attributionRows
                Rectangle().fill(rule).frame(height: 1).padding(.vertical, 12)
                reviewRows
                if !summary.members.isEmpty {
                    Rectangle().fill(rule).frame(height: 1).padding(.vertical, 12)
                    memberRows
                }
                if !summary.milestones.isEmpty {
                    Rectangle().fill(rule).frame(height: 1).padding(.vertical, 12)
                    if plain {
                        // 고개의 이름에는 금액이 들어 있다(`5억을 넘었습니다`) — 몇 개인지만 적는다.
                        HStack(spacing: 6) {
                            Text("🎉")
                            Text("넘은 고개 \(summary.milestones.count)개")
                                .font(.scaled(12, weight: .medium))
                                .foregroundStyle(ink)
                        }
                    } else {
                        milestoneRows
                    }
                }
                if forPrint { signature }
            } else {
                Text("이 기간에는 기록이 없습니다")
                    .font(.scaled(13))
                    .foregroundStyle(muted)
                    .padding(.vertical, 20)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(forPrint ? Color.white : Color.raised,
                    in: RoundedRectangle(cornerRadius: forPrint ? 0 : 12, style: .continuous))
    }

    // 종이는 흰 바탕에 검정이다. 화면은 팔레트를 따른다.
    private var ink: Color { forPrint ? Color(hex: 0x0B1017) : .ink }
    private var muted: Color { forPrint ? Color(hex: 0x5B6670) : .muted }
    private var rule: Color { forPrint ? Color(hex: 0xE3E7EA) : .rule }
    private var gain: Color { forPrint ? Color(hex: 0x2A7A66) : .gain }
    private var loss: Color { forPrint ? Color(hex: 0x8E4650) : .loss }

    private func longMoney(_ value: Money) -> String {
        forPrint ? KoreanAmountFormatter.abbreviated(value) : Won.abbreviated(value)
    }

    private func money(_ value: Money, sign: KoreanAmountFormatter.SignStyle = .negativeOnly) -> String {
        forPrint ? KoreanAmountFormatter.compact(value, sign: sign) : Won.compact(value, sign: sign)
    }

    /// 기간을 연 금액에 견준 비율 — `+3.4%` (284번). 연 금액이 0 이하면 견줄 수 없다.
    static func percent(_ value: Money, of base: Money?) -> String? {
        guard let base, base.minorUnits > 0 else { return nil }
        let text = PercentFormatter.oneDecimal(Decimal(value.minorUnits) / Decimal(base.minorUnits))
        if text.hasPrefix("-") { return "−" + String(text.dropFirst()) + "%" }
        return (value.minorUnits > 0 ? "+" : "") + text + "%"
    }

    @ViewBuilder
    private var plainHeadline: some View {
        if let change = summary.attribution?.change {
            if let percent = Self.percent(change, of: summary.baseTotal) {
                Text(percent)
                    .font(.figure(30, weight: .semibold))
                    .foregroundStyle(change.isNegative ? loss : gain)
            } else {
                Text(change.isNegative ? "줄었습니다" : "늘었습니다")
                    .font(.scaled(22, weight: .semibold))
                    .foregroundStyle(change.isNegative ? loss : gain)
            }
            Text(summary.measuredFromFirstRecord && summary.firstRecord != nil
                 ? "순자산 · 첫 기록 \(DateText.short(summary.firstRecord ?? .now))부터"
                 : "순자산 · 기간을 열 때보다")
                .font(.figure(12))
                .foregroundStyle(muted)
        } else {
            Text("첫 기록입니다")
                .font(.scaled(22, weight: .semibold))
                .foregroundStyle(ink)
        }
        if let text = summary.planGapPlainText {
            Text(text)
                .font(.figure(12, weight: .medium))
                .foregroundStyle(summary.planGapIsAhead ? gain : loss)
                .padding(.top, 2)
        }
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            if plain {
                plainHeadline
            } else if let change = summary.attribution?.change {
                Text((forPrint ? KoreanAmountFormatter.abbreviated(change, suffix: "원", sign: .always)
                               : Won.abbreviated(change, suffix: "원", sign: .always)))
                    .font(.figure(30, weight: .semibold))
                    .foregroundStyle(change.isNegative ? loss : gain)
            } else if let end = summary.endTotal {
                Text(forPrint ? KoreanAmountFormatter.abbreviated(end, suffix: "원") : Won.abbreviated(end, suffix: "원"))
                    .font(.figure(30, weight: .semibold))
                    .foregroundStyle(ink)
            }
            if plain {
                EmptyView()
            } else if let base = summary.baseTotal, let end = summary.endTotal {
                // 한 달 사이는 억 단위 한 자리로는 같아 보인다 — 만 단위까지 적는다.
                Text("\(longMoney(base)) → \(longMoney(end))")
                    .font(.figure(12))
                    .foregroundStyle(muted)
                // 쓰기 시작한 달 · 해는 첫 기록에서 잰다 (283번) — 1월 1일부터의 숫자로 읽히지 않게 날짜를 적는다.
                // 현황판의 `올해 · 09.19부터` 와 같은 말이다.
                if summary.measuredFromFirstRecord, let first = summary.firstRecord {
                    Text("첫 기록 \(DateText.short(first))부터")
                        .font(.figure(11))
                        .foregroundStyle(muted)
                }
            } else if summary.endTotal != nil {
                // 앞 기록도 없고 이 기간에 한 번만 적었다 — 견줄 것이 없다.
                Text("첫 기록입니다 · 다음 점검부터 증감이 보입니다")
                    .font(.scaled(11))
                    .foregroundStyle(muted)
            }
            if !plain, let text = summary.planGapText {
                Text(text)
                    .font(.figure(12, weight: .medium))
                    .foregroundStyle(summary.planGapIsAhead ? gain : loss)
                    .padding(.top, 2)
            }
        }
    }

    @ViewBuilder
    private var attributionRows: some View {
        if plain, let split = summary.attribution {
            // 금액 대신 기간을 연 금액에 견준 비율로 — 셋의 관계(증감 = 넣은 돈 + 자란 돈)는 그대로 읽힌다.
            HStack(spacing: 0) {
                stat("증감", Self.percent(split.change, of: summary.baseTotal) ?? "—",
                     split.change.isNegative ? loss : gain)
                stat("넣은 돈", Self.percent(split.contributed, of: summary.baseTotal) ?? "—", ink)
                stat("자란 돈", Self.percent(split.gained, of: summary.baseTotal) ?? "—",
                     split.gained.isNegative ? loss : gain)
            }
        } else if let split = summary.attribution {
            HStack(spacing: 0) {
                stat("증감", money(split.change, sign: .always), split.change.isNegative ? loss : gain)
                stat("넣은 돈", money(split.contributed, sign: .always), ink)
                stat("자란 돈", money(split.gained, sign: .always), split.gained.isNegative ? loss : gain)
            }
        }
    }

    private func stat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.scaled(11))
                .foregroundStyle(muted)
            Text(value)
                .font(.figure(14, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var reviewRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            line("주간 점검", summary.reviewText)
            line("목 · 실 · 감", "\(summary.diaryDays)일 적음")
            if summary.structureChanges + summary.planChanges > 0 {
                line("바꾼 것", "계좌·종목 \(summary.structureChanges)건 · 계획 \(summary.planChanges)건")
            }
        }
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.scaled(12))
                .foregroundStyle(muted)
            Spacer()
            Text(value)
                .font(.figure(12, weight: .medium))
                .foregroundStyle(ink)
        }
    }

    private var memberRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(summary.members) { member in
                HStack(spacing: 6) {
                    Circle().fill(Color.member(member.colorIndex)).frame(width: 7, height: 7)
                    Text(member.name)
                        .font(.scaled(12))
                        .foregroundStyle(ink)
                    Text("\(member.enteredWeeks)주 적음")
                        .font(.scaled(11))
                        .foregroundStyle(muted)
                    Spacer()
                    if !plain, let change = member.change {
                        Text(money(change, sign: .always))
                            .font(.figure(12, weight: .medium))
                            .foregroundStyle(change.isNegative ? loss : gain)
                    }
                    if !plain, let end = member.end {
                        Text(money(end))
                            .font(.figure(12, weight: .medium))
                            .foregroundStyle(ink)
                            .frame(minWidth: Font.scaledLength(64), alignment: .trailing)
                    }
                }
            }
        }
    }

    private var milestoneRows: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(summary.milestones, id: \.self) { title in
                HStack(spacing: 6) {
                    Text("🎉")
                    // 화면에서는 금액 가리기를 거친다 (195번 · 194번 P2 의 빠진 자리). "5억을 넘었습니다"
                    // 가 가리기를 켜도 보였다. 공유 그림(`forPrint`)은 다른 숫자처럼 그대로.
                    Text(forPrint ? title
                         : ChangeLogView.shown(title, of: .milestone, isSubject: true,
                                               hidden: AmountPrivacy.isHidden))
                        .font(.scaled(12, weight: .medium))
                        .foregroundStyle(ink)
                }
            }
        }
    }

    /// 공유 그림 맨 아래 한 줄 (docs/10 §3-5). 카톡으로 간 그림이 이 앱이 알려지는
    /// 유일한 길이다 — 광고가 없으니. 화면에는 안 찍는다.
    private var signature: some View {
        HStack {
            Spacer()
            Text("느린 부자")
                .font(.scaled(11, weight: .medium))
                .foregroundStyle(muted)
        }
        .padding(.top, 14)
    }
}
