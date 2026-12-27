import Core
import CoreData
import SwiftUI

/// **실제 넣는 금액** — `계획` 탭 → `실제 넣는 금액` (docs/08-feedback.md 292번).
///
/// 2026-12-27 사용자: *"계획은 수정하지 않고 실제로 넣은 금액에 대한 변경사항을 반영하는 것 … 계획이 자주 바뀌면 안되고,
/// 수립된 계획을 잘 따라가는지를 점검할 수 있는 앱이 되어야"*.
///
/// 계획의 `매월 적립` 은 그대로 두고, **계획과 다르게 넣고 있을 때만** `언제부터 얼마` 를 몇 줄 적는다. 넣은 돈 · 자란 돈
/// 어림과 현황판 `지금 할 일` 이 이것을 읽고, 계획선은 읽지 않는다. 달마다 적는 화면이 아니다(12-16 에 뺀 K3 과 다른 점).
/// 오래(여섯 달) 어긋나면 여기서 한 번 묻는다 — 다시 계획대로 넣을지, 계획을 고칠지.
struct ActualContributionView: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.canManageHousehold) private var canManageHousehold
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @Fetched(sort: \Snapshot.weekAnchor) private var snapshots: [Snapshot]
    /// 금액 가리기를 켜고 끄면 다시 그린다 — 글자는 `Won` 이 가린다.
    @AppStorage(AmountPrivacy.key) private var hideAmounts = false
    @AppStorage(ContributionFollow.snoozeKey) private var snoozedUntil = 0.0
    @State private var draft: ActualContributionDraft?

    var body: some View {
        if let plan = Plan.primary(plans), !plan.isGone {
            content(plan)
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private func content(_ plan: Plan) -> some View {
        let schedule = plan.contributionSchedule(members: members.filter { !$0.isGone })
        let deviation = schedule.deviation(asOf: .now)
        let asks = deviation.map { ContributionFollow.asksReview($0, snoozedUntil: snoozedUntil) } ?? false
        Form {
            statusSection(plan, schedule, deviation)
            if canManageHousehold, let deviation, asks {
                reviewSection(plan, deviation)
            }
            stepsSection(plan, schedule, deviation)
        }
        // 넓은 화면에서 라벨과 값이 양 끝으로 벌어지지 않게 (161번).
        .readableWidth()
        .navigationTitle("실제 넣는 금액")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $draft) { item in
            ActualContributionEditSheet(draft: item,
                                        onSave: { save(plan, $0) },
                                        onDelete: { delete(plan, $0) })
        }
    }

    // MARK: - 지금

    @ViewBuilder
    private func statusSection(_ plan: Plan, _ schedule: ContributionSchedule,
                               _ deviation: ContributionSchedule.Deviation?) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(deviation.map { ContributionFollow.title($0) } ?? "계획대로 넣는 중")
                    .font(.scaled(17, weight: .semibold))
                    .foregroundStyle(deviation?.isUnder == true ? Color.loss : Color.ink)
                if let deviation {
                    Text(deviation.months > 0
                         ? "\(DateText.full(deviation.since))부터 · \(deviation.months)달째"
                         : "\(DateText.full(deviation.since))부터")
                        .font(.figure(12))
                        .foregroundStyle(Color.muted)
                }
            }
            .padding(.vertical, 2)
            valueRow("계획", Won.abbreviated(schedule.planned(on: .now), suffix: "원"))
            valueRow("실제", deviation == nil ? "계획대로" : Won.abbreviated(schedule.paid(on: .now), suffix: "원"))
            if let gap = shortfall(plan, schedule) {
                valueRow("\(gap.amount.minorUnits < 0 ? "덜" : "더") 넣은 몫 · \(DateText.full(gap.since))부터",
                         Won.abbreviated(gap.amount, suffix: "원", sign: .always))
            }
        } footer: {
            Text("계획선은 계획 금액으로만 그립니다 — 여기 적는 금액은 계획을 바꾸지 않습니다. 돌아보기의 넣은 돈 · 자란 돈 어림과 현황판의 지금 할 일이 이 금액을 읽습니다.")
        }
    }

    /// 계획선이 출발한 뒤로 계획보다 덜(더) 넣은 몫 — 어림이다. 다르게 넣은 적이 없으면 nil.
    private func shortfall(_ plan: Plan, _ schedule: ContributionSchedule) -> (since: Date, amount: Money)? {
        guard let anchor = PlanTrack.anchor(plan: plan, snapshots: snapshots.filter { !$0.isGone }) else { return nil }
        let amount = schedule.shortfall(from: anchor.date, to: .now)
        return amount.minorUnits == 0 ? nil : (anchor.date, amount)
    }

    // MARK: - 오래 어긋났을 때만 묻는다

    @ViewBuilder
    private func reviewSection(_ plan: Plan, _ deviation: ContributionSchedule.Deviation) -> some View {
        Section {
            Button("다시 계획대로 넣겠습니다") { backToPlan(plan) }
            if !plan.usesMemberContributions {
                Button("계획을 \(Won.abbreviated(deviation.paid, suffix: "원"))으로 고칩니다") {
                    adopt(plan, deviation)
                }
            }
            Button("조금 더 지켜봅니다") { snoozedUntil = ContributionFollow.snoozeDeadline() }
                .foregroundStyle(Color.muted)
        } header: {
            Text("\(deviation.months)달째 계획과 다르게 넣고 있습니다")
        } footer: {
            Text(plan.usesMemberContributions
                 ? "계획 금액은 계획 탭의 구성원별 월 적립에서 고칩니다. 고친 날부터의 계획선이 새 금액을 쓰고, 지나온 계획선은 그대로 남습니다."
                 : "계획을 고치면 그날부터의 계획선이 새 금액을 씁니다. 지나온 계획선은 그대로 남습니다.")
        }
    }

    // MARK: - 줄

    @ViewBuilder
    private func stepsSection(_ plan: Plan, _ schedule: ContributionSchedule,
                              _ deviation: ContributionSchedule.Deviation?) -> some View {
        let steps = Array(plan.actualContributionSteps.reversed())
        Section {
            if steps.isEmpty {
                Text("적은 것이 없습니다 — 계획대로 넣는 것으로 봅니다.")
                    .font(.scaled(13))
                    .foregroundStyle(Color.muted)
            }
            ForEach(steps, id: \.date) { step in
                if canManageHousehold {
                    Button {
                        draft = ActualContributionDraft(original: step.date, date: step.date,
                                                        followsPlan: step.monthly == nil,
                                                        amountMinor: step.monthly?.minorUnits ?? schedule.planned(on: step.date).minorUnits)
                    } label: {
                        stepLabel(step)
                    }
                    .buttonStyle(.plain)
                } else {
                    stepLabel(step)
                }
            }
            if canManageHousehold {
                Button {
                    draft = ActualContributionDraft(original: nil, date: .now, followsPlan: false,
                                                    amountMinor: schedule.paid(on: .now).minorUnits)
                } label: {
                    Label("줄 더하기", systemImage: "plus")
                        .font(.scaled(12.5))
                }
                if deviation != nil {
                    Button("오늘부터 다시 계획대로") { backToPlan(plan) }
                        .font(.scaled(12.5))
                }
            }
        } header: {
            Text("언제부터 얼마")
        } footer: {
            Text(canManageHousehold
                 ? "계획과 다르게 넣고 있을 때만 적습니다. 달마다 적지 않아도 됩니다 — 금액이 달라진 날만 한 줄입니다. 밖에서 들어온 큰돈은 계획 탭의 목돈 이벤트에 적습니다."
                 : "실제 넣는 금액은 관리자만 고칠 수 있습니다.")
        }
    }

    private func stepLabel(_ step: ActualStep) -> some View {
        HStack {
            Text("\(DateText.full(step.date))부터")
                .font(.figure(15))
                .foregroundStyle(Color.bodyText)
            Spacer(minLength: 8)
            Text(step.monthly.map { Won.abbreviated($0, suffix: "원") } ?? "계획대로")
                .font(.figure(15, weight: .medium))
                .foregroundStyle(step.monthly == nil ? Color.muted : Color.ink)
        }
        .contentShape(Rectangle())
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Text(value)
                .font(.figure(15, weight: .medium))
                .foregroundStyle(Color.bodyText)
        }
    }

    // MARK: - 적기

    private func save(_ plan: Plan, _ item: ActualContributionDraft) {
        guard !plan.isGone else { return }
        // 날짜를 옮겼으면 옛 날짜의 줄은 지운다.
        if let original = item.original, original != Calendar.app.startOfDay(for: item.date) {
            plan.removeActualContribution(at: original)
        }
        plan.setActualContribution(item.followsPlan ? nil : Money(minorUnits: max(item.amountMinor, 0), currency: .krw),
                                   from: item.date)
        Autosave.shared.save(context)
    }

    private func delete(_ plan: Plan, _ date: Date) {
        guard !plan.isGone else { return }
        plan.removeActualContribution(at: date)
        Autosave.shared.save(context)
    }

    /// 오늘부터 다시 계획 금액으로 센다. 지난 줄은 남는다 — 덜 넣은 달은 덜 넣은 달이다.
    private func backToPlan(_ plan: Plan) {
        guard !plan.isGone else { return }
        plan.setActualContribution(nil, from: .now)
        Autosave.shared.save(context)
    }

    /// **계획을 실제에 맞춘다** — 오래 어긋났을 때만 여기서 권한다. `계획` 탭에서 손으로 고친 것과 같은 자국을 남기고
    /// (`마지막 수정` · 변경 이력의 `월 적립`), 오늘부터는 다시 계획대로다. 계획선은 고친 날부터 새 금액을 쓴다(288번).
    private func adopt(_ plan: Plan, _ deviation: ContributionSchedule.Deviation) {
        guard !plan.isGone, !plan.usesMemberContributions else { return }
        plan.monthlyContributionMinor = deviation.paid.minorUnits
        plan.touch()
        ChangeLogger.planChanged(labels: [Plan.contributionLabel], in: context)
        plan.setActualContribution(nil, from: .now)
        Autosave.shared.save(context)
    }
}

/// 고치는 중인 한 줄.
struct ActualContributionDraft: Identifiable {
    let id = UUID()
    /// 고치는 줄의 원래 날짜 — 새 줄이면 nil.
    var original: Date?
    var date: Date
    /// 그날부터 다시 계획대로인가.
    var followsPlan: Bool
    var amountMinor: Int
}

/// 줄 하나를 더하거나 고치는 시트.
struct ActualContributionEditSheet: View {
    @State var draft: ActualContributionDraft
    let onSave: (ActualContributionDraft) -> Void
    let onDelete: (Date) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DateField("언제부터", date: $draft.date, latest: .now)
                    Picker("넣는 금액", selection: $draft.followsPlan) {
                        Text("금액을 적는다").tag(false)
                        Text("계획대로").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if !draft.followsPlan {
                        MoneyField(title: "매월 넣는 금액", minorUnits: $draft.amountMinor)
                    }
                } footer: {
                    Text("그날부터 가족이 실제로 넣는 월 금액입니다(회사 매칭 포함). 계획대로를 고르면 그날부터 다시 계획 금액으로 셉니다.")
                }

                if let original = draft.original {
                    Section {
                        DeleteButton("이 줄을 삭제할까요?",
                                     consequence: "이 날짜부터의 넣은 돈 어림이 앞줄의 금액으로 돌아갑니다.") {
                            onDelete(original)
                            dismiss()
                        }
                    }
                }
            }
            .readableWidth()
            .navigationTitle(draft.original == nil ? "줄 더하기" : "줄 고치기")
            .navigationBarTitleDisplayMode(.inline)
            // 금액 칸의 `만 · 억 · 완료` 띠 (152번 3-1).
            .moneyKeyboardBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") {
                        MoneyKeyboard.shared.discardActive()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("완료") {
                        // 커서가 있는 금액 칸의 마지막 글자를 먼저 쓴다 (199번 A3 과 같은 꼴).
                        MoneyKeyboard.shared.commitActive()
                        onSave(draft)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
