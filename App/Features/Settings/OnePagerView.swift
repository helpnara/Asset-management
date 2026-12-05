import Core
import Foundation
import SwiftUI

/// A4 한 장. `ImageRenderer` 가 이걸 PDF 로 그린다.
///
/// **원본 계획서의 A~H 블록을 한 장에 담는다** (docs/reference/one-pager-analysis.md,
/// docs/08-feedback.md 10번). 예전에는 총액·구성원 이름·최근 기록만 있어서
/// 원본에 한참 못 미쳤다.
///
/// **색은 `Paper` 고정 팔레트를 쓴다.** 화면이 다크여도 인쇄물은 흰 종이여야
/// 한다. 적응형 토큰(`Color.ink` 등)을 쓰면 다크 모드에서 검은 종이가 나온다.
///
/// 한 장에 다 넣기로 했으므로(사용자 결정) 글자가 작다. 대신 **무엇을 뺄지**를
/// 정해 두었다 — 뺀 것: 시뮬레이션, 주간 점검 진행 바, 변경 이력.
/// 변경 이력은 금액이 남으므로 남에게 건네는 문서에 들어가면 안 된다.
///
/// **구성원 카드는 2열이다** (docs/08-feedback.md 25·26번). 세로로 쌓으면
/// 한 장을 넘고, 무엇보다 카드 안에 성장 궤적을 넣을 자리가 없다.
/// 4인 가족이면 정확히 2×2 가 되고, 5명이면 3줄이 된다.
struct OnePagerView: View {
    let title: String
    let asOfNote: String
    let startedOn: Date?
    /// 수립일을 안 적었을 때 기간의 왼쪽에 쓴다.
    let startYear: Int
    let retirementYear: Int
    let declaration: String
    let rollup: Rollup
    let members: [Member]
    /// 로드맵 정거장. **미니 바차트와 같은 해를 쓰려고** 밖에서 만들어 넘긴다
    /// (docs/08-feedback.md 33번). 예전에는 마일스톤만 받아서 `지금` 과 `은퇴`
    /// 가 빠졌고, 그래서 아래 카드의 막대와 해가 어긋나 있었다.
    let roadmapStops: [Stop]
    let cashEvents: [CashEvent]
    let principles: [Principle]
    let todos: [TodoItem]
    let usShare: Decimal?
    let krShare: Decimal?
    /// 계획선 대비 — `계획 대비 +2,300만` (docs/08-feedback.md 46번).
    /// 종이에도 이 한 줄이 있어야 "지금 잘 가고 있나" 를 남에게 설명할 수 있다.
    let planGapText: String?
    /// 월 적립 합계와 그중 본인 부담. **계산은 밖에서 한다** — 구성원별로 나눠
    /// 넣지 않는 집은 계획에만 값이 있어서, 구성원 합만 세면 0원이 찍힌다.
    let monthlyTotalMinor: Int
    let ownContributionMinor: Int
    /// 구성원별로 나눠 넣고 있나. 아니면 카드의 `월 …` 줄을 아예 안 적는다.
    let showsMemberContribution: Bool
    /// 구성원 카드의 성장 궤적. 계산은 밖에서 해서 넘긴다 — 이 뷰는 그리기만 한다.
    let memberSeries: [MemberSeries]
    let today: Date
    let nextReview: Date?
    /// 은퇴 목표 게이지 (255번). 목표가 없으면 nil.
    var goal: Goal? = nil
    /// 자산군 · 지역 비중 막대 (255번).
    var mixes: [Mix] = []
    /// 진단 한눈에 — 이름과 상태만, 금액은 없다 (255번).
    var diagnoses: [DiagnosisLine] = []

    struct Goal: Hashable {
        /// 은퇴 목표 — 오늘 돈.
        let targetMinor: Int
        let nowMinor: Int
        /// 은퇴 시점 예상 — 오늘 돈. 궤적이 없으면 nil.
        let projectedRealMinor: Int?
        let retirementYear: Int
    }

    struct Mix: Hashable {
        struct Part: Hashable {
            let label: String
            let percent: Int
            let target: Int?
        }
        let title: String
        let parts: [Part]
    }

    struct DiagnosisLine: Hashable {
        let title: String
        let status: DiagnosisStatus
    }

    /// 로드맵 한 칸.
    struct Stop: Hashable {
        let year: Int
        let minor: Int
        let label: String
    }

    /// 한 구성원의 미니 바차트 (docs/08-feedback.md 26번).
    ///
    /// 원본 PDF 가 구성원마다 일곱 시점의 예상 금액을 막대로 그렸다.
    /// 2차에서 카드의 다섯 조각 중 이것 하나만 빠뜨렸다.
    struct MemberSeries: Hashable, Identifiable {
        struct Bar: Hashable {
            let year: Int
            let minor: Int
            /// 그 해의 나이. 자녀 카드에만 적는다 — "2035년 = 13세" 가 보이면
            /// 그 시점이 무엇을 뜻하는지 바로 읽힌다.
            let age: Int?
        }
        let memberID: UUID
        let bars: [Bar]
        var id: UUID { memberID }
    }

    /// 1페이지에 싣는 운용 원칙 개수. 나머지는 다음 주에 실린다 (24번).
    private let principlesOnPage = 5

    /// 카드에 늘어놓을 종목 줄 수. 넘치면 `외 N건` 으로 접는다.
    private let holdingRowsPerCard = 5

    /// A4 가로 폭(595pt @72dpi). PDF 로 뽑으므로 포인트 단위가 그대로 종이다.
    private let width: CGFloat = 595

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            summaryRow
            roadmapRow
            memberBlock
            twoColumns
            Spacer(minLength: 8)
            footer
        }
        .padding(32)
        .frame(width: width, alignment: .leading)
        .background(Paper.sheet)
    }

    // MARK: - A. 헤더

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("느 린 부 자")
                .font(.system(size: 7, weight: .medium))
                .tracking(2.5)
                .foregroundStyle(Paper.muted)
            HStack(alignment: .lastTextBaseline) {
                Text(title)
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(Paper.ink)
                Spacer()
                Text(periodText)
                    .font(.figure(8))
                    .foregroundStyle(Paper.muted)
            }
            // 기준 시점 선언. **같은 자산을 두 번 세지 않기 위한 것**이라
            // 원본에서도 제목 바로 아래 있었다.
            if !asOfNote.isEmpty {
                Text(asOfNote)
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(Paper.bodyText)
                    .padding(.top, 1)
            }
            // 머리 아래 굵은 선 + 가는 선 두 줄 — 인쇄물의 머리띠처럼 (255번 다듬기).
            VStack(spacing: 1.5) {
                Rectangle().fill(Paper.ink).frame(height: 2)
                Rectangle().fill(Paper.ink).frame(height: 0.4)
            }
            .padding(.top, 6)
        }
    }

    /// 수립일을 안 적었으면 **시작 연도**로 적는다. `~ 2049` 는 어디서
    /// 출발했는지가 빠져 문서로 어색하다 (docs/08-feedback.md 45번).
    private var periodText: String {
        let end = String(retirementYear)
        guard let startedOn else { return "\(String(startYear)) ~ \(end)" }
        return "\(DateText.full(startedOn)) ~ \(end)"
    }

    // MARK: - F. 가족 요약

    private var summaryRow: some View {
        HStack(alignment: .lastTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("가족 총자산")
                    .font(.system(size: 7))
                    .foregroundStyle(Paper.muted)
                Text(Won.abbreviated(rollup.netWorth, suffix: "원"))
                    .font(.figure(24, weight: .bold))
                    .foregroundStyle(Paper.ink)
                if let planGapText {
                    Text(planGapText)
                        .font(.figure(7.5, weight: .medium))
                        .foregroundStyle(Paper.bodyText)
                }
            }
            Spacer()
            figure("투자자산", Won.compact(rollup.investable))
            figure("비투자", Won.compact(rollup.assets - rollup.investable))
            figure("부채", Won.compact(rollup.liabilities))
            // **본인 부담을 따로 적는다** (27번). 회사 매칭까지 합친 숫자만 보면
            // 내 저축률을 부풀려 읽게 된다 — 진단은 이미 본인 부담만 센다.
            figure("월 적립", Won.compact(Money(minorUnits: monthlyTotalMinor, currency: .krw)),
                   sub: "본인 \(Won.compact(Money(minorUnits: ownContributionMinor, currency: .krw)))")
            // **한국을 미국과 나란히 적는다** (27번). 미국만 적으면 나머지가
            // 전부 한국인 것처럼 읽히는데, 그 외 국가가 따로 있다.
            if let countryText {
                figure("한국 · 미국", countryText)
            }
        }
        .padding(.top, 12)
    }

    private func figure(_ label: String, _ value: String, sub: String? = nil) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(label)
                .font(.system(size: 6.5))
                .foregroundStyle(Paper.muted)
            Text(value)
                .font(.figure(10, weight: .semibold))
                .foregroundStyle(Paper.ink)
            if let sub {
                Text(sub)
                    .font(.figure(6))
                    .foregroundStyle(Paper.muted)
            }
        }
    }

    /// `30 · 70%` — 한국과 미국을 한 칸에 나란히.
    private var countryText: String? {
        guard usShare != nil || krShare != nil else { return nil }
        let kr = krShare.map { "\(PercentFormatter.integer($0))" } ?? "–"
        let us = usShare.map { "\(PercentFormatter.integer($0))" } ?? "–"
        return "\(kr) · \(us)%"
    }

    // MARK: - B. 로드맵

    /// **현황판처럼 선 위에 점을 찍는다** (254번, 12-05 사용자: "로드맵 그림에서 홈 화면처럼 선이 보이게").
    /// 칸마다 위에 연도 · 나이, 가운데 선과 점, 아래 금액 · 이름. 지금은 채운 점, 은퇴는 굵은 테두리.
    private var roadmapRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            blockTitle("전체 자산 로드맵")
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(roadmapStops.enumerated()), id: \.element.year) { index, stop in
                    VStack(spacing: 2) {
                        HStack(spacing: 2) {
                            Text(verbatim: "\(stop.year)")
                                .font(.figure(7, weight: .medium))
                                .foregroundStyle(Paper.bodyText)
                            if let age = headAge(inYear: stop.year) {
                                Text(verbatim: "\(age)세")
                                    .font(.figure(6.5))
                                    .foregroundStyle(Paper.muted)
                            }
                        }
                        ZStack {
                            HStack(spacing: 0) {
                                Rectangle().fill(index > 0 ? Paper.ink.opacity(0.35) : Color.clear)
                                    .frame(height: 1)
                                Rectangle().fill(index < roadmapStops.count - 1 ? Paper.ink.opacity(0.35) : Color.clear)
                                    .frame(height: 1)
                            }
                            let isNow = index == 0
                            let isLast = index == roadmapStops.count - 1
                            Circle()
                                .fill(isNow ? Paper.ink : Paper.sheet)
                                .frame(width: isNow || isLast ? 7 : 5, height: isNow || isLast ? 7 : 5)
                                .overlay(Circle().stroke(Paper.ink, lineWidth: isLast ? 1.5 : 0.8))
                        }
                        .frame(height: 8)
                        Text(Won.compact(Money(minorUnits: stop.minor, currency: .krw)))
                            .font(.figure(index == 0 || index == roadmapStops.count - 1 ? 11 : 10, weight: .bold))
                            .foregroundStyle(Paper.ink)
                        Text(stop.label)
                            .font(.system(size: 6.5))
                            .foregroundStyle(Paper.muted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.top, 12)
    }

    /// 가장(`familyHead`, 구성원 순서의 첫 사람)의 그 해 나이. 생일 달까지는
    /// 보지 않는다 — 로드맵은 해 단위라 `2035년 51세` 면 충분하다. 계획 탭의
    /// 은퇴 목표 나이와 같은 사람이다 (168번).
    private func headAge(inYear year: Int) -> Int? {
        guard let head = members.familyHead else { return nil }
        let age = year - head.birthYear
        return age >= 0 ? age : nil
    }

    // MARK: - C. 구성원 카드 (2열)

    private var memberBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            blockTitle("구성원")
            // `LazyVGrid` 는 화면에 보이는 것만 그린다. PDF 는 한 번에 다
            // 그려져야 하므로 줄을 직접 짠다.
            ForEach(memberRows.indices, id: \.self) { index in
                let row = memberRows[index]
                HStack(alignment: .top, spacing: 10) {
                    ForEach(row, id: \.id) { member in
                        memberCard(member)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    // 홀수 명이면 마지막 줄의 빈 칸을 남겨 폭을 맞춘다.
                    if row.count == 1 {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(.top, 12)
    }

    private var memberRows: [[Member]] {
        stride(from: 0, to: members.count, by: 2).map { start in
            Array(members[start..<min(start + 2, members.count)])
        }
    }

    private func memberCard(_ member: Member) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(member.name.isEmpty ? "이름 없음" : member.name)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Paper.ink)
                Text("\(member.age)세")
                    .font(.system(size: 7))
                    .foregroundStyle(Paper.faint)
                if member.taxResidency != .korea {
                    Text(member.taxResidency.label)
                        .font(.system(size: 6))
                        .foregroundStyle(Paper.muted)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 0.5)
                        .background(Paper.rule)
                }
                Spacer(minLength: 2)
                Text(Won.compact(rollup.byMember[member.id] ?? .zero(.krw)))
                    .font(.figure(9, weight: .semibold))
                    .foregroundStyle(Paper.ink)
            }

            if showsMemberContribution {
                Text(contributionText(member))
                    .font(.figure(6.5))
                    .foregroundStyle(Paper.muted)
            }
            // 이름 · 합계 아래 가는 선 — 카드 머리와 종목 줄을 가른다 (255번 다듬기).
            Rectangle().fill(Paper.rule).frame(height: 0.5).padding(.vertical, 1)

            // 보유 종목 — 상태 태그가 중요하다. `동결`·`신규` 가 원본의 핵심이었다.
            // 칸이 좁아졌으므로 넘치는 것은 접는다. 한 장을 넘기지 않는 것이
            // 이 문서의 첫 번째 규칙이다.
            // **카드 높이를 맞춘다** (254번, 12-05 사용자: "가족 구성원별 카드 높이가 제각각이라 보기가 싫어").
            // 종목 줄 수를 모든 카드에서 같은 칸 수(`holdingSlots`)로, 모자라면 빈 줄로 채운다 — 그래야 아래 막대 그림도
            // 네 카드에서 같은 높이에 선다. `외 N건` · `※` 줄도 한 카드라도 있으면 모든 카드에 자리를 둔다.
            ForEach(visibleHoldings(of: member), id: \.id) { holding in
                HStack(spacing: 3) {
                    Text(holdingLabel(holding))
                        .font(.system(size: 6.5))
                        .foregroundStyle(Paper.bodyText)
                        .lineLimit(1)
                    if holding.status != .accumulating {
                        Text(holding.status.label)
                            .font(.system(size: 5.5))
                            .foregroundStyle(Paper.muted)
                            .padding(.horizontal, 2)
                            .background(Paper.rule)
                    }
                    Spacer(minLength: 2)
                    Text(Won.compact(holding.value))
                        .font(.figure(6.5))
                        .foregroundStyle(Paper.bodyText)
                }
            }
            ForEach(0..<max(0, holdingSlots - visibleHoldings(of: member).count), id: \.self) { _ in
                Text(verbatim: " ")
                    .font(.system(size: 6.5))
            }
            if reservesHiddenLine {
                Text(hiddenHoldingCount(of: member) > 0 ? "외 \(hiddenHoldingCount(of: member))건" : " ")
                    .font(.system(size: 6))
                    .foregroundStyle(Paper.faint)
            }
            if reservesNote {
                Text(member.note.isEmpty ? " " : "※ \(member.note)")
                    .font(.system(size: 6))
                    .foregroundStyle(Paper.muted)
                    .lineLimit(1)
            }

            if let series = memberSeries.first(where: { $0.memberID == member.id }),
               series.bars.count > 1 {
                miniChart(series)
                    .padding(.top, 3)
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Paper.sheet)
        .overlay {
            Rectangle().stroke(Paper.ink.opacity(0.18), lineWidth: 0.6)
        }
    }

    /// 모든 카드가 같이 쓰는 종목 줄 칸 수 — 가장 많은 사람에 맞추되 `holdingRowsPerCard` 를 넘지 않는다.
    private var holdingSlots: Int {
        min(holdingRowsPerCard, members.map { allHoldings(of: $0).count }.max() ?? 0)
    }
    private var reservesHiddenLine: Bool { members.contains { hiddenHoldingCount(of: $0) > 0 } }
    private var reservesNote: Bool { members.contains { !$0.note.isEmpty } }

    private func holdingLabel(_ holding: Holding) -> String {
        let account = holding.account
        let accountName = account.map { $0.name.isEmpty ? $0.kind.label : $0.name } ?? ""
        let name = holding.name.isEmpty ? "이름 없음" : holding.name
        return accountName.isEmpty ? name : "\(accountName) · \(name)"
    }

    private func allHoldings(of member: Member) -> [Holding] {
        member.sortedAccounts.flatMap(\.sortedHoldings)
    }

    private func visibleHoldings(of member: Member) -> [Holding] {
        Array(allHoldings(of: member).prefix(holdingRowsPerCard))
    }

    private func hiddenHoldingCount(of member: Member) -> Int {
        max(0, allHoldings(of: member).count - holdingRowsPerCard)
    }

    /// 성장 궤적 미니 바차트 (26번).
    ///
    /// **로드맵과 같은 해를 쓴다.** 그래야 1페이지 안에서 위의 로드맵 줄과
    /// 구성원 카드가 같은 시간축을 갖는다.
    private func miniChart(_ series: MemberSeries) -> some View {
        // **막대마다 그때 금액 · 연도 · 나이** (254번). 벽에 붙여 두고 멀리서 읽는 종이라 막대만으로는 숫자를 모른다.
        let maxValue = max(series.bars.map(\.minor).max() ?? 1, 1)
        let barArea: CGFloat = 24
        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(series.bars.enumerated()), id: \.element.year) { index, bar in
                let isLast = index == series.bars.count - 1
                VStack(spacing: 1) {
                    Spacer(minLength: 0)
                    Text(Won.compact(Money(minorUnits: bar.minor, currency: .krw)))
                        .font(.figure(5.5, weight: isLast ? .bold : .medium))
                        .foregroundStyle(isLast ? Paper.ink : Paper.bodyText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Rectangle()
                        .fill(Paper.ink.opacity(isLast ? 0.85 : 0.55))
                        // maxValue 가 0 이면 NaN 높이가 된다 — 레이아웃이 깨진다 (159번).
                        .frame(height: maxValue > 0
                               ? max(1, barArea * CGFloat(bar.minor) / CGFloat(maxValue))
                               : 1)
                    Text(verbatim: "\(bar.year)")
                        .font(.figure(5.5, weight: .medium))
                        .foregroundStyle(Paper.bodyText)
                    Text(bar.age.map { "\($0)세" } ?? " ")
                        .font(.figure(5))
                        .foregroundStyle(Paper.muted)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 50)
    }

    /// 본인 부담과 회사 매칭을 나눠 적는다 — 원본이 그렇게 적었다.
    private func contributionText(_ member: Member) -> String {
        let own = Money(minorUnits: member.monthlyContributionMinor, currency: .krw)
        guard member.employerMatchMinor > 0 else { return "월 \(Won.compact(own))" }
        let match = Money(minorUnits: member.employerMatchMinor, currency: .krw)
        let total = Money(minorUnits: member.monthlyContributionMinor + member.employerMatchMinor,
                          currency: .krw)
        return "월 \(Won.compact(total)) (본인 \(Won.compact(own)) · 회사 \(Won.compact(match)))"
    }

    // MARK: - D · E · G — 두 칸으로 나눠 담는다

    private var twoColumns: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                if !principles.isEmpty {
                    // **몇 개 중 몇 개인지 적는다** (24번). 원칙은 계속 늘어나는데
                    // 종이는 한 장이라 다 실을 수 없다. 감추는 것이 아니라
                    // 주마다 돌아가며 싣는다는 것을 사람이 알 수 있어야 한다.
                    blockTitle(principleTitle)
                    ForEach(rotatedPrinciples) { principle in
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(principle.order). \(principle.title)")
                                .font(.system(size: 7, weight: .semibold))
                                .foregroundStyle(Paper.ink)
                            if !principle.detail.isEmpty {
                                Text(principle.detail)
                                    .font(.system(size: 6.5))
                                    .foregroundStyle(Paper.muted)
                            }
                        }
                        .padding(.bottom, 1)
                    }
                }
                // **목돈 · 챙길 것은 왼쪽 원칙 아래로** (255번 — CI 382 스크린샷에서 오른쪽 칸이 길어 한 장을 83pt 넘었다).
                // 두 칸의 길이를 맞춰 한 장에 들어가게.
                if !cashEvents.isEmpty {
                    blockTitle("목돈 흐름")
                        .padding(.top, 5)
                    ForEach(cashEvents.sorted { $0.date < $1.date }) { event in
                        HStack {
                            Text("\(yearText(event.date)) \(event.label.isEmpty ? "목돈" : event.label)")
                                .font(.system(size: 7))
                                .foregroundStyle(Paper.bodyText)
                            Spacer()
                            Text(Won.compact(event.amount))
                                .font(.figure(7))
                                .foregroundStyle(Paper.ink)
                        }
                    }
                }
                // **날짜 있는 것만** 싣는다 (172번). 날짜 없는 메모는 원칙으로 갔다.
                let dated = todos.filter { !$0.isDone && $0.dueDate != nil }
                    .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
                if !dated.isEmpty {
                    blockTitle("챙길 것")
                        .padding(.top, 5)
                    ForEach(dated) { todo in
                        HStack(alignment: .top, spacing: 3) {
                            Text(todo.title)
                                .font(.system(size: 7))
                                .foregroundStyle(Paper.bodyText)
                            Spacer()
                            if let due = todo.dueDate {
                                Text("\(dateText(due)) · \(todo.dueText)")
                                    .font(.figure(6.5))
                                    .foregroundStyle(Paper.muted)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                // **오른쪽 칸을 채운다** (255번, 12-05 사용자: "우측 하단에 여백도 많이 남아서 보기가 싫으니").
                // 벽에 붙여 두고 매주 보는 종이 — 목표까지 어디쯤인지, 자산이 어떻게 나뉘었는지, 진단이 어떤지를 한눈에.
                if let goal { goalBlock(goal) }
                if !mixes.isEmpty { mixBlock.padding(.top, goal == nil ? 0 : 6) }
                if !diagnoses.isEmpty { diagnosisBlock.padding(.top, 6) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 10)
    }

    // MARK: - 오른쪽 칸 (255번)

    /// `은퇴 목표 25억 (오늘 돈)` · 지금 막대 · 은퇴 시점 예상 눈금. 금액은 모두 오늘 돈.
    private func goalBlock(_ goal: Goal) -> some View {
        let now = max(0, Double(goal.nowMinor) / Double(max(goal.targetMinor, 1)))
        let projected = goal.projectedRealMinor.map { max(0, Double($0) / Double(max(goal.targetMinor, 1))) }
        return VStack(alignment: .leading, spacing: 3) {
            blockTitle("은퇴 목표")
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(Won.compact(Money(minorUnits: goal.targetMinor, currency: .krw)))
                    .font(.figure(11, weight: .bold))
                    .foregroundStyle(Paper.ink)
                Text("오늘 돈 · \(String(goal.retirementYear))년")
                    .font(.system(size: 6.5))
                    .foregroundStyle(Paper.muted)
                Spacer(minLength: 2)
                Text("지금 \(Int((min(now, 9.99) * 100).rounded()))%")
                    .font(.figure(8, weight: .semibold))
                    .foregroundStyle(Paper.ink)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Paper.rule)
                    Rectangle().fill(Paper.ink.opacity(0.8))
                        .frame(width: proxy.size.width * CGFloat(min(now, 1)))
                    if let projected {
                        // 은퇴 시점 예상 자리 — 세로 눈금
                        Rectangle().fill(Paper.ink)
                            .frame(width: 1.2, height: 9)
                            .offset(x: proxy.size.width * CGFloat(min(projected, 1)) - 0.6)
                    }
                }
            }
            .frame(height: 6)
            if let projected, let real = goal.projectedRealMinor {
                Text("눈금: 은퇴 시점 예상 \(Won.compact(Money(minorUnits: real, currency: .krw))) (오늘 돈) · 목표의 \(Int((projected * 100).rounded()))%")
                    .font(.system(size: 6))
                    .foregroundStyle(Paper.muted)
            }
        }
    }

    /// 자산군 · 지역 — 회색 띠 하나에 칸을 나누고, 아래에 `주식 62 (목표 60)`.
    private var mixBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            blockTitle("자산 비중")
            ForEach(mixes, id: \.title) { mix in
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(mix.title)
                        .font(.system(size: 6.5, weight: .medium))
                        .foregroundStyle(Paper.bodyText)
                    GeometryReader { proxy in
                        HStack(spacing: 0.8) {
                            ForEach(Array(mix.parts.enumerated()), id: \.element.label) { index, part in
                                Rectangle()
                                    .fill(Paper.ink.opacity(shade(index)))
                                    .frame(width: max(0, proxy.size.width * CGFloat(part.percent) / 100 - 0.8))
                            }
                        }
                    }
                    .frame(height: 6)
                    Text(mix.parts.map { part in
                        part.target.map { "\(part.label) \(part.percent) (목표 \($0))" } ?? "\(part.label) \(part.percent)"
                    }.joined(separator: " · ") + "%")
                        .font(.figure(6))
                        .foregroundStyle(Paper.muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 막대 칸의 회색 — 큰 것부터 진하게. 흑백 인쇄에서도 칸이 갈린다.
    private func shade(_ index: Int) -> Double {
        [0.85, 0.6, 0.4, 0.25, 0.15, 0.08][min(index, 5)]
    }

    /// 진단 한눈에 — 두 칸씩 `조치 · 부동산 비중` 처럼. 금액은 없다(남에게 건네도 되게).
    private var diagnosisBlock: some View {
        let rows = stride(from: 0, to: diagnoses.count, by: 2).map { Array(diagnoses[$0..<min($0 + 2, diagnoses.count)]) }
        return VStack(alignment: .leading, spacing: 3) {
            blockTitle("자산 진단")
            ForEach(rows.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    ForEach(rows[index], id: \.title) { line in
                        HStack(spacing: 3) {
                            Text(line.status.label)
                                .font(.system(size: 5.5, weight: .bold))
                                .foregroundStyle(line.status == .act ? Paper.sheet : Paper.ink)
                                .frame(width: 24)
                                .padding(.vertical, 1)
                                .background(statusFill(line.status))
                                .overlay(Rectangle().stroke(Paper.ink.opacity(0.6), lineWidth: 0.4))
                            Text(line.title)
                                .font(.system(size: 6.5))
                                .foregroundStyle(Paper.bodyText)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    if rows[index].count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
    }

    /// 흑백에서도 갈리게 — 조치는 검정 바탕, 주의는 회색, 지킴 · 입력 필요는 흰 바탕.
    private func statusFill(_ status: DiagnosisStatus) -> Color {
        switch status {
        case .act: return Paper.ink
        case .watch: return Paper.rule
        case .pass, .unknown: return Paper.sheet
        }
    }

    private var principleTitle: String {
        guard principles.count > principlesOnPage else { return "운용 원칙" }
        return "운용 원칙   \(principles.count)개 중 \(principlesOnPage)개 (이번 주)"
    }

    /// 이번 주에 실을 다섯. 같은 주에는 늘 같은 다섯이다 (24번).
    private var rotatedPrinciples: [Principle] {
        let sorted = principles.sorted { $0.order < $1.order }
        let picked = PrincipleRotation.indices(count: sorted.count,
                                               take: principlesOnPage,
                                               on: today)
        return picked.compactMap { sorted.indices.contains($0) ? sorted[$0] : nil }
    }

    // MARK: - H. 푸터

    private var footer: some View {
        VStack(alignment: .leading, spacing: 3) {
            Rectangle().fill(Paper.rule).frame(height: 0.5)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(declaration)
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(Paper.ink)
                Spacer(minLength: 4)
                // **임박한 만기** — 원본 푸터의 세 칸 중 빠져 있던 것 (27·28번).
                if let maturityText {
                    Text(maturityText)
                        .font(.figure(7))
                        .foregroundStyle(Paper.ink)
                }
                if let nextReview {
                    Text("다음 점검 \(dateText(nextReview))")
                        .font(.figure(7))
                        .foregroundStyle(Paper.muted)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text("입력한 가정에 따른 계산이며 미래 수익을 보장하지 않습니다. 시세를 외부에서 가져오지 않고 직접 적어 넣은 숫자입니다.")
                    .font(.system(size: 6))
                    .foregroundStyle(Paper.faint)
                Spacer(minLength: 6)
                // 남에게 건네는 종이에 앱 이름 한 줄 (docs/10 §3-5).
                Text("느린 부자")
                    .font(.system(size: 6, weight: .medium))
                    .foregroundStyle(Paper.muted)
            }
        }
        .padding(.top, 8)
    }

    /// 앞으로 1년 안에 오는 만기 둘까지. 지난 것은 적지 않는다 —
    /// 종이는 "앞으로 무엇을 해야 하는가" 를 적는 자리다.
    private var maturityText: String? {
        let upcoming = members
            .flatMap(\.sortedAccounts)
            .filter { !$0.isArchived }
            .compactMap { account -> (String, Date)? in
                guard let date = account.maturesOn, date >= today,
                      let limit = Calendar.app.date(byAdding: .year, value: 1, to: today),
                      date <= limit
                else { return nil }
                return (account.weightLabel, date)
            }
            .sorted { $0.1 < $1.1 }
            .prefix(2)
        guard !upcoming.isEmpty else { return nil }
        return "임박한 만기 " + upcoming
            .map { "\($0.0) \(DateText.full($0.1))" }
            .joined(separator: " · ")
    }

    // MARK: - 부품

    /// 구역 제목 — 작은 굵은 글자 + 오른쪽 끝까지 가는 가는 선 (255번 · 다듬기). 구역의 시작이 한눈에 보이게.
    private func blockTitle(_ text: String) -> some View {
        HStack(spacing: 5) {
            Text(text)
                .font(.system(size: 7, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(Paper.ink)
                .fixedSize()
            Rectangle().fill(Paper.rule).frame(height: 0.6)
        }
    }

    /// 날짜 모양은 `DateText` 한 곳에서 (192번 H). 포맷터를 안 만드니 카드마다 불러도 가볍다.
    private func dateText(_ date: Date) -> String {
        DateText.full(date)
    }

    private func yearText(_ date: Date) -> String {
        String(Calendar.app.component(.year, from: date))
    }
}
