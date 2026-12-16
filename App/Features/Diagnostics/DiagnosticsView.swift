import Core
import CoreData
import SwiftUI

/// 자산 진단 — 상시 점검.
///
/// **가장 큰 원칙: 최종 투자 목적은 노후준비다.** 화면 맨 위에 그 문장을 두고,
/// 그 아래 규칙들은 전부 "이게 은퇴 시점의 나에게 무슨 뜻인가"로 환원된다.
///
/// 규칙은 막지 않고 알린다. 그래서 상태가 `위반` 이 아니라 `조치` 다 —
/// 무엇을 하면 되는지까지 말해야 규칙이 산다 (설계 2.7).
struct DiagnosticsView: View {
    // 금액 가리기는 UserDefaults 를 직접 읽는다. 여기서 @AppStorage 로 한 번
    // 더 붙잡아야 토글한 순간 이 화면이 다시 그려진다.
    @AppStorage(AmountPrivacy.key) private var hideAmounts = false

    @Environment(\.managedObjectContext) private var context
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched private var holdings: [Holding]
    @Fetched private var accounts: [Account]
    @Fetched(sort: \CashEvent.date) private var cashEvents: [CashEvent]
    @Fetched(sort: \IncomeStream.sortIndex) private var incomes: [IncomeStream]
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    /// 진단 이력 (A9). 점검을 끝낼 때마다 그 주의 판정이 남는다.
    @Fetched private var sessions: [ReviewSession]

    @State private var isEditingCriteria = false
    /// 분류 한 번에 고치기 (274번).
    @State private var isReviewingClassification = false
    @Environment(\.canEdit) private var canEdit
    /// **마지막으로 끝난 궤적** (157번). 예전에는 `content(plan)` 이 화면을
    /// 그릴 때마다 30년치를 주 스레드에서 다시 굴렸다 — 기준을 한 칸 고칠
    /// 때마다 화면이 굳던 것이 이 때문이다.
    @State private var projected: ProjectionResult?
    @State private var isProjecting = false
    /// 몇 번째 계산인가 — 취소된 계산이 `반영 중` 을 내릴 때, 그 사이 다음 계산이 시작됐는지 이것으로 안다 (282번, `PlanView` 와 같은 꼴).
    @State private var projectionRun = 0
    // 진단 기준은 가구 하나에 한 벌이다 — 관리자만 바꾼다.
    @Environment(\.canManageHousehold) private var canManageHousehold

    var body: some View {
        Group {
            if let plan = Plan.primary(plans) {
                // **기준을 바꾸면 그 자리에서 다시 판정한다** (빌드 98 8번). `@Fetched`
                // 는 속성만 바뀐 것을 안 알려 줘서, 시트에서 기준을 고치고 닫아도
                // 이 화면은 옛 판정을 들고 있었다. 계획 객체를 직접 지켜본다.
                PlanObserver(plan: plan) { content(plan) }
            } else {
                MissingPlanView()
            }
        }
        .task(id: projectionInput) { await runProjection(projectionInput) }
        .reportsProgress("반영 중", when: isProjecting)
        .readableWidth()
        .background(Color.ground)
        .navigationTitle("자산 진단")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isEditingCriteria) {
            if let plan = Plan.primary(plans) { DiagnosticsCriteriaView(plan: plan) }
        }
        .sheet(isPresented: $isReviewingClassification) {
            ClassificationReviewView()
        }
    }

    /// 궤적에 들어가는 값들을 `Sendable` 값 하나로. 달라질 때만 다시 굴린다.
    private var projectionInput: ProjectionInput? {
        Plan.primary(plans)?.projectionInput(from: rollup.netWorth, cashEvents: cashEvents,
                                     incomes: incomes, members: members)
    }

    /// 한 번 굴린다. `.task(id:)` 가 값이 또 달라지면 이 작업을 취소한다.
    private func runProjection(_ input: ProjectionInput?) async {
        guard let input else { projected = nil; isProjecting = false; return }
        projectionRun += 1
        let run = projectionRun
        isProjecting = true
        // **취소돼도 `반영 중` 을 내린다** (282번). 끝까지 간 계산만 내리면, 계산 도중 다른 화면이 이 화면을 덮어
        // 취소됐을 때 띠가 돌아올 때까지 남는다(281번에서 `PlanView` 를 고친 것과 같은 병).
        // 그 사이 다음 계산이 시작됐으면 손대지 않는다 — 그쪽이 내린다.
        defer { if run == projectionRun { isProjecting = false } }
        let result = await Task.detached(priority: .userInitiated) {
            Projection.run(input)
        }.value
        guard !Task.isCancelled else { return }
        projected = result
    }

    @ViewBuilder
    private func content(_ plan: Plan) -> some View {
        // **궤적은 화면 그리기 밖에서** (157번). 아직 안 끝났으면 `projected`
        // 가 `nil` 이고, 진단은 "은퇴 시점 예상" 한 줄만 `입력 필요` 로 뜬다 —
        // 한 박자 뒤에 채워진다. 나머지 규칙은 궤적을 안 쓴다.
        let result = Diagnostics.run(plan.diagnosticsInput(
            rollup: rollup,
            accounts: accounts,
            projection: projected,
            members: members
        ))

        ScrollView {
            VStack(spacing: 12) {
                summary(result)
                ForEach(result.sorted) { card($0, plan: plan) }
                criteriaButton
                disclaimer
            }
            .padding(14)
        }
    }

    // MARK: - 요약

    private func summary(_ result: DiagnosticsResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("최종 투자 목적은 노후준비")
                .eyebrowStyle()

            HStack(spacing: 18) {
                tally("조치", result.count(.act), .loss)
                tally("주의", result.count(.watch), Color.caution)
                tally("지킴", result.count(.pass), .gain)
                if result.count(.unknown) > 0 {
                    tally("입력 필요", result.count(.unknown), .faint)
                }
                Spacer(minLength: 0)
            }

            Text(headline(result))
                .font(.scaled(12.5))
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)

            // 상시 고지 (docs/10 §2-2, 규제 R6). 맨 아래 긴 고지는 스크롤해야 보인다.
            Text("널리 쓰이는 경험칙이며 투자 조언이 아닙니다. 기준은 전부 직접 고칠 수 있습니다.")
                .font(.scaled(11))
                .foregroundStyle(Color.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private func tally(_ label: String, _ count: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(count)")
                .font(.figure(22, weight: .bold))
                .foregroundStyle(count > 0 ? color : Color.faint)
            Text(label)
                .font(.scaled(11))
                .foregroundStyle(Color.muted)
        }
    }

    private func headline(_ result: DiagnosticsResult) -> String {
        if result.count(.act) > 0 {
            return "할 일이 \(result.count(.act))개 있습니다. 급하지 않지만 미루면 은퇴 시점에서 되돌리기 어려워집니다."
        }
        if result.count(.watch) > 0 {
            return "당장 할 일은 없고 지켜볼 것이 \(result.count(.watch))개입니다."
        }
        if result.count(.unknown) > 0 {
            return "기준을 몇 개 더 넣으면 진단이 정확해집니다. 모르는 것은 모른다고 표시합니다."
        }
        return "기준을 모두 지키고 있습니다. 다음 점검 때 다시 봅니다."
    }

    // MARK: - 진단 카드

    private func card(_ diagnosis: Diagnosis, plan: Plan) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(diagnosis.title)
                    .font(.scaled(14, weight: .semibold))
                    .foregroundStyle(Color.ink)
                Spacer()
                StatusBadge(text: diagnosis.status.label,
                            foreground: color(diagnosis.status),
                            background: color(diagnosis.status).opacity(0.12))
            }

            Text(diagnosis.headline)
                .font(.figure(12.5))
                .foregroundStyle(Color.bodyText)
                .fixedSize(horizontal: false, vertical: true)

            // 결론에서 파생되는 숫자 하나 — 선저축이면 투자를 뺀 생활비.
            if let detail = diagnosis.detail {
                Text(detail)
                    .font(.figure(11.5))
                    .foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let progress = diagnosis.progress {
                gauge(progress, color: color(diagnosis.status))
            }

            history(diagnosis)

            Text(diagnosis.action)
                .font(.scaled(12))
                .foregroundStyle(Color.muted)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            // **정하는 자리로 가는 길** (176번). 채우는 순서는 이 진단의 답을
            // 만드는 값인데, 정하는 곳은 진단 기준이다. 답이 보이는 여기서
            // 지금 순서를 한 줄로 보이고 그 자리로 보낸다 — 정하는 자리를
            // 둘로 만들지는 않는다 (171 에서 정한 규칙).
            if diagnosis.kind == .taxAdvantagedOrder {
                HStack(spacing: 6) {
                    Text("채우는 순서: " + plan.contributionOrder.map(\.label).joined(separator: " → "))
                        .font(.scaled(11))
                        .foregroundStyle(Color.faint)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if canManageHousehold {
                        Button("순서 바꾸기") { isEditingCriteria = true }
                            .font(.scaled(11, weight: .medium))
                            .foregroundStyle(Color.brand)
                            .buttonStyle(.plain)
                    }
                }
            }

            // **분류 한 번에 고치기** (274번) — 곳마다 종목 편집을 열지 않게. 고칠 수 있는 기기에서만.
            if diagnosis.kind == .classification, diagnosis.status == .watch, canEdit {
                Button {
                    isReviewingClassification = true
                } label: {
                    Label("한 번에 고치기", systemImage: "checklist")
                        .font(.scaled(12.5, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.brand)
            }

            // 이유는 접어 둔다. 매주 볼 화면에 매번 펼쳐 두면 읽히지 않는다.
            // 펼침은 카드 안에서만 다시 그린다 (263번 B3) — 화면 전체의 상태로 두면 한 번 펼 때마다 진단 여덟 개를
            // 처음부터 다시 판정했다(종목별 지난 값 조회 포함).
            RationaleToggle(rationale: diagnosis.rationale)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    // MARK: - 이력 (A9)

    /// **언제부터 이랬나.** 최근 점검 여덟 주의 판정을 점으로, 지금 판정이 몇 주째
    /// 이어지는지를 글로 보인다. 이력이 없으면(이 칸이 생기기 전) 자리도 없다.
    @ViewBuilder
    private func history(_ diagnosis: Diagnosis) -> some View {
        let past = ReviewSession.diagnosisHistory(diagnosis.kind, sessions: sessions)
        if !past.isEmpty {
            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    ForEach(Array(past.enumerated()), id: \.offset) { _, item in
                        Circle()
                            .fill(color(item.status))
                            .frame(width: 7, height: 7)
                    }
                }
                Text(trend(diagnosis.status, past: past.map(\.status)))
                    .font(.scaled(11))
                    .foregroundStyle(Color.muted)
            }
        }
    }

    /// 지금 판정이 몇 주째인가. 최근 점검부터 거슬러 같은 판정이 이어진 수다.
    private func trend(_ current: DiagnosisStatus, past: [DiagnosisStatus]) -> String {
        let streak = past.reversed().prefix { $0 == current }.count
        if streak == 0, let last = past.last {
            return "지난 점검엔 \(last.label) → 지금 \(current.label)"
        }
        return streak == past.count
            ? "기록된 \(streak)주 내내 \(current.label)"
            : "\(streak)주째 \(current.label)"
    }

    /// 게이지는 1.0 을 기준선으로 둔다. 넘어가는 규칙(부동산 상한)과
    /// 채워야 하는 규칙(저축률)이 같은 모양이라 눈이 한 번에 읽는다.
    private func gauge(_ progress: Double, color: Color) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.rule)
                // 막대는 한 톤 누른다 — 판정 색은 띠지가 이미 말하고, 카드마다 진한 빨강 막대가 서면
                // 화면 전체가 다급해 보였다 (217번 D6).
                Capsule()
                    .fill(color.opacity(0.7))
                    .frame(width: geometry.size.width * min(max(progress, 0), 1.5) / 1.5)
                // 기준선. 이 선을 넘었는지 못 미쳤는지가 규칙의 전부다.
                Rectangle()
                    .fill(Color.ink.opacity(0.45))
                    .frame(width: 1.5)
                    .offset(x: geometry.size.width / 1.5)
            }
        }
        .frame(height: 6)
    }

    private func color(_ status: DiagnosisStatus) -> Color {
        switch status {
        case .pass: return .gain
        case .watch: return .caution
        case .act: return .loss
        case .unknown: return .faint
        }
    }

    // MARK: - 기준 · 고지

    @ViewBuilder
    private var criteriaButton: some View {
        if canManageHousehold {
            Button {
                isEditingCriteria = true
            } label: {
                Label("진단 기준 바꾸기", systemImage: "slider.horizontal.3")
                    .font(.scaled(13, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .tint(Color.brand)
        }
    }

    private var disclaimer: some View {
        Text("여기 기준은 널리 쓰이는 원칙일 뿐 정답이 아니고, 전부 직접 고칠 수 있습니다. 이 앱은 세법을 따라가지 않습니다 — 계좌 한도는 직접 확인해 넣으세요. 금액은 모두 세전입니다. 투자 권유가 아닙니다.")
            .font(.scaled(11))
            .foregroundStyle(Color.faint)
            .lineSpacing(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
    }

    private var cardBackground: some View {
        // 현황판 카드와 같은 모양 — 테두리 없이 바탕 위 둥근 면 하나 (217번 2차).
        RoundedRectangle(cornerRadius: Card.radius, style: .continuous)
            .fill(Color.raised)
    }

    private var rollup: Rollup {
        ValuationCache.shared.familyRollUp(holdings)
    }
}

/// 계획 객체의 속성 변화를 지켜보고 안의 내용을 다시 그린다. `@Fetched` 는
/// 목록의 늘고 줆만 알려 주므로, 값 하나가 바뀐 것에 반응하려면 이것이 필요하다.
private struct PlanObserver<Content: View>: View {
    @ObservedObject var plan: Plan
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
    }
}

/// `왜 이 기준인가` 펼치기 — 제 상태를 스스로 든다 (263번 B3).
private struct RationaleToggle: View {
    let rationale: String
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 4) {
                Text("왜 이 기준인가")
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.scaled(9))
            }
            .font(.scaled(11))
            .foregroundStyle(Color.brand)
        }

        if isExpanded {
            Text(rationale)
                .font(.scaled(11.5))
                .foregroundStyle(Color.faint)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 1)
        }
        }
    }
}
