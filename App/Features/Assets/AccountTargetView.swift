import Core
import CoreData
import SwiftUI

/// 한 계좌 안 종목의 목표 비중을 세우는 곳 (docs/08-feedback.md 15번).
///
/// **목표가 붙는 층은 여기 하나뿐이다.** 계좌마다 투자 목적과 규모가 다르므로
/// "이 계좌를 무엇으로 채울 것인가" 가 사람이 실제로 정하는 단위다. 그 위의
/// 두 층(가족→구성원, 구성원→계좌)은 급여와 납입 한도가 정하는 값이라
/// 비율로 고를 수 있는 것이 아니다.
///
/// **합은 100%여야 한다.** 아니어도 막지는 않지만 눈에 띄게 적는다.
struct AccountTargetView: View {
    let account: Account

    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    /// 종목 목표를 스테퍼로 바꾸면 그 줄과 `목표 합` 이 바로 바뀌어야 한다 (72번).
    @Fetched private var holdings: [Holding]
    /// 세제혜택 고려 (279번) — `이번 달 적립` 화면에서 고른 방식 그대로.
    @AppStorage(ContributionMode.key) private var contributionTaxFirst = true
    @Environment(\.self) private var environment
    /// 관리자는 전부, `editor` 는 권한 받은 구성원의 계좌만 (FamilyRole.mayEdit(editorIDs:participantID:)).
    private var canEdit: Bool { environment.mayEdit(account.owner) }

    private var tolerance: Allocation.Tolerance {
        Plan.primary(plans)?.driftTolerance ?? Allocation.Tolerance()
    }

    /// 손잡이의 초안 — 종목 이름별 목표 bp (169번 후속).
    @State private var drafts: [String: Int] = [:]

    private var slices: [Allocation.Slice] {
        account.holdingSlices(tolerance: tolerance, overrides: drafts)
    }

    var body: some View {
        let _ = holdings.count
        List {
            Section {
                ForEach(account.weightedHoldings) { holding in
                    let slice = slices.first { $0.label == holding.weightLabel }
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(holding.weightLabel)
                                .font(.scaled(12.5))
                                .foregroundStyle(Color.bodyText)
                            Text(Won.abbreviated(holding.value, suffix: "원"))
                                .font(.figure(11))
                                .foregroundStyle(Color.faint)
                        }
                        Spacer(minLength: 6)
                        if let slice { WeightLabel(slice: slice, hidesNoTarget: true) }
                        // 1%p 단위. 목표는 정수로만 적는다.
                        if canEdit {
                            // 모델에 직접 묶지 않는다 (169번 후속). 쓰기는 손을 멈춘 뒤 한 번.
                            DeferredStepper(value: Binding(
                                get: { holding.targetWeightBP ?? 0 },
                                set: { holding.targetWeightBP = $0 }
                            ), range: 0...10_000, step: 100,
                            onDraft: { draft in
                                let label = holding.weightLabel
                                if let draft { drafts[label] = draft } else { drafts.removeValue(forKey: label) }
                            }) { _ in EmptyView() }
                            .labelsHidden()
                        }
                    }
                }
            } header: {
                HStack {
                    Text("종목 목표")
                    Spacer()
                    targetSum
                }
                .textCase(nil)
            } footer: {
                Text("이 계좌 안에서의 비중입니다. 같은 종목을 다른 계좌에도 갖고 있다면 그쪽은 따로 셉니다 — 계좌마다 목적과 규모가 다르기 때문입니다.")
            }

            if !splitSuggestion.isEmpty {
                Section {
                    ForEach(splitSuggestion, id: \.label) { row in
                        HStack {
                            Text(row.label)
                                .font(.scaled(12.5))
                                .foregroundStyle(Color.bodyText)
                            Spacer()
                            Text(Won.abbreviated(row.amount, suffix: "원"))
                                .font(.figure(13, weight: .semibold))
                                .foregroundStyle(Color.ink)
                        }
                    }
                } header: {
                    Text("이번 달 적립을 이렇게 나누면").textCase(nil)
                } footer: {
                    Text(splitBasis + "파는 이야기는 하지 않습니다. 매도는 세금과 수수료가 들고, 무엇을 팔지는 앱이 판단할 일이 아닙니다. 넣는 돈으로 맞춰 가면 목표에 가장 가까워집니다.")
                }
            }
        }
        // 넓은 화면에서 라벨과 값이 양 끝으로 벌어지지 않게 (161번).
        .readableWidth()
        .navigationTitle(account.weightLabel)
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if account.weightedHoldings.isEmpty {
                Text("먼저 종목을 등록하세요")
                    .font(.scaled(13))
                    .foregroundStyle(Color.muted)
            }
        }
    }

    /// 합계는 늘 보인다. 100%가 아니면 눈에 띄게 적되 막지는 않는다.
    private var targetSum: some View {
        let sum = account.targetSumBP
        let isHundred = sum == 10_000
        return Text("목표 합 \(PercentFormatter.integer(Decimal(sum) / 10_000))%")
            .font(.figure(11, weight: isHundred ? .regular : .semibold))
            .foregroundStyle(isHundred ? Color.gain : Color.loss)
    }

    /// **팔지 않고 적립으로 맞춘다** — 이 계좌 몫과 종목별 금액.
    ///
    /// 구성원 아래 한 줄 · 자세히 보기와 **같은 계산**이다(`Member.contributionPlan`, 278번). 예전에는 주인의 월 적립을
    /// 그 사람 **자산 전체**(보증금 · 청약 · 동결 종목까지)에서 이 계좌가 차지하는 몫으로 나눠, 월 50만원인데 1만원이 나왔다.
    /// 이제 `적립중` 종목만 모은다. 목표 손잡이를 돌리면 손을 멈춘 뒤(저장된 뒤) 다시 센다.
    private var accountPlan: ContributionPlanner.AccountPlan? {
        guard let owner = account.owner else { return nil }
        return owner.contributionPlan(plan: Plan.primary(plans), members: members, taxFirst: contributionTaxFirst).accounts
            .first { $0.id == account.id }
    }

    private var splitSuggestion: [(label: String, amount: Money)] {
        accountPlan?.lines.map { ($0.label, $0.amount) } ?? []
    }

    /// 근거 한 줄 — 누구의 월 적립 얼마 가운데 이 계좌 몫이 얼마인지.
    private var splitBasis: String {
        guard let owner = account.owner, let plan = accountPlan else { return "" }
        let monthly = Money(minorUnits: owner.monthlyContributionMinor(plan: Plan.primary(plans), members: members), currency: .krw)
        return "\(owner.name.isEmpty ? "이 사람" : owner.name) 월 적립 \(Won.abbreviated(monthly, suffix: "원")) 가운데 이 계좌 몫 \(Won.abbreviated(plan.amount, suffix: "원")) — 자산 탭 `이번 달 적립` 과 같은 계산입니다(\(contributionTaxFirst ? "세제혜택 계좌 먼저" : "모자란 종목 먼저")). 동결 종목에는 넣지 않습니다. "
    }
}

/// `15/20% 주의` — 실제와 목표가 한 줄에 서고, 그 옆에 판정이 붙는다.
///
/// 조치·주의만 있을 때는 "어떤 상황인지 파악이 어렵다" 는 지적을 받았다.
/// 숫자가 먼저고 배지는 그 숫자를 요약할 뿐이다.
struct WeightLabel: View {
    let slice: Allocation.Slice
    /// 목표가 붙지 않는 층(가족→구성원, 구성원→계좌)에서는 배지를 달지 않는다.
    var showsStatus: Bool = true
    /// 목표를 **세우는** 화면에서는 `목표 없음` 을 접는다. 머리글의 `목표 합` 이
    /// 이미 같은 말을 하고 있어서, 줄마다 반복하면 화면이 배지로 뒤덮인다.
    /// 자산 탭과 주간 점검에서는 그 배지가 유일한 신호라 그대로 둔다.
    var hidesNoTarget: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Text(slice.comparisonLabel)
                .font(.figure(11.5, weight: .medium))
                .foregroundStyle(slice.target == nil ? Color.muted : Color.ink)
                .lineLimit(1)
                .fixedSize()
            if showsStatus, !(hidesNoTarget && slice.status == .noTarget) {
                DriftBadge(status: slice.status)
            }
        }
    }
}

/// 목표 대비 상태 배지. `WeightLabel` 이 숫자와 함께 쓴다.
struct DriftBadge: View {
    let status: Allocation.DriftStatus

    var body: some View {
        if status != .onTrack {
            StatusBadge(text: status.label,
                        foreground: foreground,
                        background: background)
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var foreground: Color {
        switch status {
        case .over: return .loss       // 넘쳤다
        case .under: return .daughter  // 모자라다
        case .noTarget: return .muted
        case .onTrack: return .gain
        }
    }

    private var background: Color {
        switch status {
        case .over: return .lossSoft
        case .under: return .alertSoft
        case .noTarget: return .neutralSoft
        case .onTrack: return .gainSoft
        }
    }
}
