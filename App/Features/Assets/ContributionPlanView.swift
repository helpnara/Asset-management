import Core
import CoreData
import SwiftUI

/// **이번 달 적립 — 자세히** (278번, 12-15 사용자: *"구성원 아래에 적립 제안을 한줄 넣어서 매달 할당된 금액이 얼마이고
/// 그 금액으로 어떤 종목을 얼만큼 사는지"*).
///
/// 자산 탭의 한 줄을 누르면 뜬다. 계좌마다의 몫과 종목별 금액, 그리고 어떻게 셌는지를 적는다.
/// 금액을 고치는 자리는 여기가 아니다 — 월 적립은 `계획` 한 곳에서 정한다.
struct ContributionPlanView: View {
    @ObservedObject var member: Member
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @Fetched private var holdings: [Holding]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let _ = holdings.count
        NavigationStack {
            if member.isGone {
                Color.clear
            } else {
                content
            }
        }
    }

    @ViewBuilder private var content: some View {
        let result = member.contributionPlan(plan: Plan.primary(plans), members: members)
        List {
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

            if result.accounts.isEmpty {
                Section {
                    Text(result.monthly.minorUnits > 0
                         ? "적립중인 종목이 없습니다. 매달 넣는 종목의 상태를 `적립중` 으로 두세요."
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
                        Text(account.name)
                        Spacer()
                        Text(Won.abbreviated(account.amount, suffix: "원"))
                            .font(.figure(11, weight: .semibold))
                            .foregroundStyle(Color.ink)
                    }
                    .textCase(nil)
                }
            }

            Section {
            } footer: {
                Text("**어떻게 나눴나.** 상태가 `적립중` 인 종목만 모읍니다 — 계좌 몫은 적립중 종목의 금액 비율로, 계좌 안에서는 목표 비중에 모자란 종목부터 채웁니다. `동결` 종목과 보증금 · 부동산 · 받을 돈 계좌에는 넣지 않습니다. 이번 달 넣지 않는 종목은 종목 편집 → 상태에서 `동결` 로 두면 빠집니다. 파는 이야기는 하지 않습니다 — 넣는 돈으로 맞춰 가면 목표에 가까워집니다. 어림이며 투자 조언이 아닙니다.")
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
}
