import Core
import CoreData
import SwiftUI

/// **이번 달 적립 — 자세히** (278번, 12-15 사용자: *"구성원 아래에 적립 제안을 한줄 넣어서 매달 할당된 금액이 얼마이고
/// 그 금액으로 어떤 종목을 얼만큼 사는지"*).
///
/// 자산 탭의 한 줄을 누르면 뜬다. 계좌마다의 몫과 종목별 금액, 그리고 어떻게 셌는지를 적는다.
/// 금액을 고치는 자리는 여기가 아니다 — 월 적립은 `계획` 한 곳에서 정한다.
///
/// **현황판 `지금 할 일` · 점검 완료 `다음에 볼 것` 에서도 이 화면으로 온다** (282번). 그 길은 한 사람의 줄을 누른 것이
/// 아니라서, 받는 사람이 둘 이상이면 맨 위에서 사람을 바꿔 볼 수 있다 — 자산 탭의 한 줄로 들어와도 같다.
/// 열어 본 것으로 적는다(`ContributionSeen`) — 그 달에는 현황판이 다시 부르지 않는다.
struct ContributionPlanView: View {
    /// 처음 보일 사람 — 누른 줄의 사람.
    let member: Member
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @Environment(\.dismiss) private var dismiss
    /// **세제혜택 고려** (279번) — 이 기기에 기억한다. 자산 탭 한 줄과 계좌 목표 화면도 같은 값을 읽는다.
    @AppStorage(ContributionMode.key) private var taxFirst = true
    /// 맨 위 칸에서 고른 사람 (282번). 아직 안 골랐으면 처음 넘겨받은 사람.
    @State private var selectedID: UUID?

    /// 지금 보는 사람. 고른 사람이 그사이 지워졌으면 처음 사람으로 돌아간다.
    private var shown: Member {
        guard let selectedID else { return member }
        return members.first { !$0.isGone && $0.id == selectedID } ?? member
    }

    /// 바꿔 볼 수 있는 사람 — 이번 달 적립을 받는 사람(자산 탭에 한 줄이 서는 사람)과 지금 보는 사람. 구성원 순서대로.
    private func choices(including current: Member) -> [Member] {
        let receiving = Set(NowItems.shares(members: members, plan: Plan.primary(plans), taxFirst: taxFirst).map(\.id))
        return members.filter { !$0.isGone && (receiving.contains($0.id) || $0.id == current.id) }
    }

    var body: some View {
        NavigationStack {
            let current = shown
            // 값(`UUID`)만 쥔다 — 닫힘이 관리 객체를 붙잡지 않게.
            let currentID = current.id
            Group {
                if current.isGone {
                    Color.clear
                } else {
                    ContributionPlanPage(member: current,
                                         choices: choices(including: current),
                                         selection: Binding(get: { currentID }, set: { selectedID = $0 }))
                }
            }
            .readableWidth()
            .navigationTitle("이번 달 적립")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { dismiss() }
                }
            }
        }
        .onAppear { ContributionSeen.markSeen() }
    }
}

/// 한 사람의 이번 달 적립 — 위 화면이 고른 사람을 넘긴다.
private struct ContributionPlanPage: View {
    @ObservedObject var member: Member
    /// 둘 이상이면 맨 위에 고르는 칸이 선다.
    let choices: [Member]
    @Binding var selection: UUID
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @Fetched private var holdings: [Holding]
    @AppStorage(ContributionMode.key) private var taxFirst = true

    var body: some View {
        let _ = holdings.count
        if member.isGone {
            Color.clear
        } else {
            content
        }
    }

    @ViewBuilder private var content: some View {
        // 세제혜택 계좌가 없으면 두 방식이 같다 — 스위치를 보이지 않는다.
        let result = member.contributionPlan(plan: Plan.primary(plans), members: members, taxFirst: taxFirst)
        List {
            if choices.count > 1 {
                Section {
                    Picker("구성원", selection: $selection) {
                        ForEach(choices) { choice in
                            Text(choice.name.isEmpty ? "이름 없음" : choice.name).tag(choice.id)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }

            Section {
                HStack {
                    Text("\(member.name.isEmpty ? "이름 없음" : member.name) 월 적립")
                        .font(.scaled(13))
                        .foregroundStyle(Color.bodyText)
                    Spacer()
                    Text(Won.abbreviated(result.monthly, suffix: "원"))
                        .font(.figure(15, weight: .bold))
                        .foregroundStyle(Color.ink)
                }
            } footer: {
                Text("계획 탭의 월 적립(구성원별로 나눠 넣었으면 이 사람 칸 + 회사 매칭)입니다. 금액은 계획에서 바꿉니다.")
            }

            if member.hasTaxAdvantagedAccount {
                Section {
                    Toggle("세제혜택 고려", isOn: $taxFirst)
                } footer: {
                    if taxFirst {
                        Text("켬 — IRP · 연금저축 · ISA 를 채우는 순서대로, 올해 남은 한도까지 먼저 넣습니다. 남는 돈은 다른 계좌의 모자란 종목으로 갑니다. 순서와 `올해 넣은 돈` 은 돌아보기 → 자산 진단 → 진단 기준 바꾸기 → 세제혜택 계좌에서 정합니다.")
                    } else {
                        Text("끔 — 계좌 종류를 가리지 않고, 목표 비중에 가장 모자란 종목부터 모자란 만큼의 비율로 넣습니다. 목표 비중이 없는 계좌는 모자란 곳이 있는 동안 받지 않습니다.")
                    }
                }
            }

            if result.accounts.isEmpty {
                Section {
                    Text(result.monthly.minorUnits > 0
                         ? "받을 계좌가 없습니다. 매달 넣는 종목의 상태를 `적립중` 으로 두세요 — 올해 한도를 다 채운 계좌는 빠집니다."
                         : "월 적립이 0원입니다. 계획 탭에서 월 적립을 적으면 나눠 드립니다.")
                        .font(.scaled(12.5))
                        .foregroundStyle(Color.muted)
                }
            }

            ForEach(result.accounts) { account in
                Section {
                    if account.lines.isEmpty {
                        Text("종목 목표 비중이 없어 종목으로는 나누지 않았습니다. 계좌의 ⋯ → 목표 비중에서 정하면 나눠 드립니다.")
                            .font(.scaled(12))
                            .foregroundStyle(Color.muted)
                    }
                    ForEach(account.lines, id: \.label) { line in
                        HStack {
                            Text(line.label)
                                .font(.scaled(12.5))
                                .foregroundStyle(Color.bodyText)
                            Spacer()
                            Text(Won.abbreviated(line.amount, suffix: "원"))
                                .font(.figure(13, weight: .semibold))
                                .foregroundStyle(Color.ink)
                        }
                    }
                } header: {
                    HStack {
                        Text(account.name + limitNote(account))
                        Spacer()
                        Text(Won.abbreviated(account.amount, suffix: "원"))
                            .font(.figure(11, weight: .semibold))
                            .foregroundStyle(Color.ink)
                    }
                    .textCase(nil)
                }
            }

            if result.unallocated.minorUnits > 0 {
                Section {
                    HStack {
                        Text("넣을 곳이 없는 돈")
                            .font(.scaled(12.5))
                            .foregroundStyle(Color.bodyText)
                        Spacer()
                        Text(Won.abbreviated(result.unallocated, suffix: "원"))
                            .font(.figure(13, weight: .semibold))
                            .foregroundStyle(Color.ink)
                    }
                } footer: {
                    Text("남은 한도가 월 적립보다 작고, 받을 다른 계좌가 없습니다. 일반 계좌에 `적립중` 종목을 두면 그쪽으로 갑니다.")
                }
            }

            Section {
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if !result.filled.isEmpty {
                        Text("**올해 한도를 채워 뺀 계좌.** \(result.filled.joined(separator: " · "))")
                    }
                    Text("**어떻게 나눴나.** 상태가 `적립중` 인 종목만 모읍니다 — 계좌 안에서는 목표 비중에 모자란 종목부터 채웁니다. 올해 한도를 다 채운 계좌에는 넣지 않고, 어떤 계좌도 남은 한도보다 많이 받지 않습니다(남은 한도는 적어 둔 `올해 넣은 돈` 기준 — ISA 의 이월 한도는 앱이 모르니 연간 한도에 더해 적으세요). `동결` 종목과 보증금 · 부동산 · 받을 돈 계좌에는 넣지 않습니다. 이번 달 넣지 않는 종목은 종목 편집 → 상태에서 `동결` 로 두면 빠집니다. 파는 이야기는 하지 않습니다 — 넣는 돈으로 맞춰 가면 목표에 가까워집니다. 어림이며 투자 조언이 아닙니다.")
                }
            }
        }
    }

    /// 세제혜택 계좌 옆에 올해 남은 한도 — 한도를 안 적었으면 그렇다고.
    private func limitNote(_ account: ContributionPlanner.AccountPlan) -> String {
        guard account.isTaxAdvantaged else { return "" }
        guard let room = account.remainingLimit else { return " · 한도 안 적음" }
        return " · 남은 한도 \(Won.abbreviated(room, suffix: "원"))"
    }
}
