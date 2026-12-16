import Charts
import Core
import CoreData
import SwiftUI

/// 한 사람의 자산이 어떻게 늘어 왔고 어떻게 늘어갈지.
///
/// **월에 얼마를 더 넣으면 좋을지 판단하려고 만든 화면이다**
/// (docs/08-feedback.md 9번). 그래서 적립 손잡이가 붙어 있고, 돌리면 궤적이
/// 즉시 다시 그려진다. `만약에`(계획 탭)와 달리 **한 사람만** 본다.
///
/// 과거 선은 새로 만든 데이터가 아니다. `SnapshotLine` 이 주간 점검 때마다
/// 구성원별 값을 적어 왔다 — 화면만 없었다.
struct MemberTrajectoryView: View {
    let member: Member

    @Environment(\.dismiss) private var dismiss
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched private var holdings: [Holding]
    @Fetched(sort: \Snapshot.weekAnchor) private var snapshots: [Snapshot]
    /// 구성원별 주간 값 — 한 번에 읽는다 (263번 B5). 예전에는 스냅샷마다 `sortedLines` 를 불러
    /// 5년이면 처음 열 때 저장소를 260번 따로 읽었다.
    @Fetched private var lines: [SnapshotLine]
    @Fetched(sort: \UserMilestone.year) private var userMilestones: [UserMilestone]

    /// 손잡이. nil 이면 지금 계획대로다.
    @State private var monthlyMinor: Int?
    /// **마지막으로 끝난 궤적** (157번). 예전에는 계산 프로퍼티라 손잡이를
    /// 끄는 동안 프레임마다 궤적 전체를 주 스레드에서 다시 굴렸다.
    @State private var projected: ProjectionResult?
    @State private var isProjecting = false
    /// 몇 번째 계산인가 — 취소된 계산이 `반영 중` 을 내릴 때, 그 사이 다음 계산이 시작됐는지 이것으로 안다 (282번, `PlanView` 와 같은 꼴).
    @State private var projectionRun = 0

    private var plan: Plan? { Plan.primary(plans) }

    var body: some View {
        // **지워진 구성원을 다시 그리지 않는다** (263번 A1 · 189번 규칙). 이 화면을 열어 둔 채 백업 되돌리기를
        // 하거나 다른 기기에서 구성원을 지우면, 저장 뒤 `member.id` 가 nil 이 되어 읽는 순간 죽는다.
        if member.isGone {
            Color.ground.onAppear { dismiss() }
        } else {
            content
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headline
                chart
                knob
                disclaimer
            }
            .padding(16)
        }
        .task(id: projectionInput) { await runProjection(projectionInput) }
        .reportsProgress("반영 중", when: isProjecting)
        .background(Color.ground)
        .readableWidth()
        .navigationTitle(member.name.isEmpty ? "구성원" : member.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - 머리글

    private var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("지금")
                .eyebrowStyle()
            Text(Won.abbreviated(currentBalance, suffix: "원"))
                .font(.figure(28, weight: .bold))
                .foregroundStyle(Color.ink)
            if let end = projection?.point(inYear: retirementYear)?.nominal {
                Text("\(String(retirementYear))년 \(member.targetRetirementAge)세에 \(Won.compact(end))")
                    .font(.figure(12))
                    .foregroundStyle(Color.muted)
            }
            if retirementYear != householdRetirementYear {
                Text("가구 은퇴 연도는 \(String(householdRetirementYear))년입니다. 이 사람은 은퇴 나이를 따로 적어 두었습니다.")
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 궤적

    private var chart: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("궤적")
                .font(.scaled(12.5, weight: .medium))
                .foregroundStyle(Color.bodyText)
            TrajectoryChart(
                points: points,
                today: Calendar.app.startOfDay(for: .now),
                targetMinor: 0,
                retirementDate: Plan.endDate(
                    retirementYear: retirementYear,
                    notBefore: Calendar.app.startOfDay(for: .now)
                ),
                events: events,
                title: "\(member.name.isEmpty ? "이름 없음" : member.name) 궤적"
            )
        }
        .padding(14)
        .background(Color.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// **이 사람의** 인생 이벤트만 눈금으로 세운다 (docs/08-feedback.md 32번).
    /// 가족 전체의 일(전세 만기 등)은 현황판 궤적에 있으므로 여기서는 뺀다 —
    /// 한 사람의 화면에 가족 일까지 세우면 눈금만 늘어난다.
    private var events: [TrajectoryChart.EventMark] {
        let calendar = Calendar.app
        let thisYear = calendar.component(.year, from: .now)
        return userMilestones.compactMap { milestone in
            guard milestone.memberID == member.id, milestone.year >= thisYear,
                  let date = calendar.date(from: DateComponents(year: milestone.year, month: 1, day: 1))
            else { return nil }
            return .init(date: date,
                         label: milestone.label.isEmpty ? "인생 이벤트" : milestone.label)
        }
    }

    /// 과거는 매주 적어 둔 구성원별 값, 미래는 이 사람 몫의 예측.
    private var points: [TrajectoryChart.Point] {
        // 스냅샷마다 이 사람의 줄 — 같은 스냅샷에 둘이면 예전 `sortedLines.first` 처럼 순서가 앞선 것.
        let memberID = member.id
        var best: [NSManagedObjectID: (sortIndex: Int, minor: Int)] = [:]
        for line in lines where !line.isDeleted && line.memberID == memberID {
            guard let snapshot = line.snapshot else { continue }
            if let current = best[snapshot.objectID], current.sortIndex <= line.sortIndex { continue }
            best[snapshot.objectID] = (line.sortIndex, line.valueMinor)
        }
        var result: [TrajectoryChart.Point] = snapshots.compactMap { snapshot in
            guard let value = best[snapshot.objectID] else { return nil }
            return .init(date: snapshot.weekAnchor, minor: value.minor, series: .actual)
        }
        if let projection {
            // 예측은 연 단위로만 남긴다. 매달 찍으면 선이 두꺼워지기만 한다.
            var seenYear = -1
            for point in projection.points {
                let year = Calendar.app.component(.year, from: point.date)
                guard year != seenYear else { continue }
                seenYear = year
                result.append(.init(date: point.date,
                                    minor: point.nominal.minorUnits,
                                    realMinor: point.real.minorUnits,
                                    series: .projected))
            }
        }
        return result
    }

    // MARK: - 손잡이

    private var knob: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("이 사람의 월 적립 (회사 매칭 포함)")
                    .font(.scaled(12.5))
                    .foregroundStyle(Color.bodyText)
                Spacer()
                Text(Won.abbreviated(Money(minorUnits: effectiveMonthly, currency: .krw),
                                     suffix: "원"))
                    .font(.figure(15, weight: .bold))
                    .foregroundStyle(Color.ink)
            }
            Slider(
                value: Binding(
                    get: { Double(effectiveMonthly) },
                    set: { monthlyMinor = Int(($0 / 100_000).rounded()) * 100_000 }
                ),
                in: 0...5_000_000, step: 100_000
            )
            .tint(Color.brand)

            if monthlyMinor != nil, monthlyMinor != plannedMonthly {
                Button("계획값으로 되돌리기") { monthlyMinor = nil }
                    .font(.scaled(12))
            }
        }
        .padding(14)
        .background(Color.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var disclaimer: some View {
        Text("손잡이를 돌려도 계획은 바뀌지 않습니다. 얼마를 더 넣으면 어떻게 되는지 보는 곳입니다.")
            .font(.scaled(11))
            .foregroundStyle(Color.faint)
    }

    // MARK: - 계산

    /// 이 사람 몫의 월 적립. 1페이지의 구성원 미니 차트와 **같은 계산**을 쓴다 —
    /// 두 화면의 숫자가 어긋나면 안 된다 (docs/08-feedback.md 33번).
    ///
    /// 구성원별로 나눠 넣고 있으면 그 사람 칸(본인 + 회사 매칭), 아니면 계획의
    /// 한 덩어리를 **자산 비중대로** 나눈 몫이다. 예전에는 본인 부담만 봐서,
    /// 계획에만 적어 둔 집에서는 손잡이가 0원에서 시작했다.
    private var effectiveMonthly: Int {
        monthlyMinor ?? plannedMonthly
    }

    private var plannedMonthly: Int {
        guard let plan else { return member.monthlyContributionMinor }
        let family = ValuationCache.shared.familyRollUp(holdings).netWorth
        return plan.memberMonthlyContributionMinor(member, familyTotal: family)
    }

    /// **이 사람의 은퇴 해.** 구성원 편집에 적어 둔 은퇴 나이를 쓴다
    /// (docs/08-feedback.md 38번). 예전에는 가구 공통 은퇴 연도만 봐서,
    /// 아내가 먼저 은퇴해도 궤적이 그대로였다.
    private var retirementYear: Int {
        member.retirementYear
    }

    /// 가구 공통 은퇴 연도. 화면에 함께 적어 두 값이 다르다는 것을 보인다.
    private var householdRetirementYear: Int {
        plan?.retirementYear ?? Calendar.app.component(.year, from: .now) + 23
    }

    private var currentBalance: Money {
        Money(minorUnits: member.sortedAccounts.reduce(0) { sum, account in
            let value = account.sortedHoldings.reduce(0) { $0 + $1.valueMinor }
            return sum + (account.kind.isLiability ? -value : value)
        }, currency: .krw)
    }

    /// 이 사람 몫만 굴린다. 수익률·물가 가정은 가구 공통이다.
    /// 화면은 마지막으로 끝난 결과를 그리기만 한다 (157번).
    private var projection: ProjectionResult? { projected }

    /// 굴리기 전의 값. 로드맵 분해 시트와 같은 계산이다 (85번).
    private var projectionInput: ProjectionInput? {
        plan?.memberProjectionInput(member, balance: currentBalance, monthlyMinor: effectiveMonthly)
    }

    /// 한 번 굴린다. 손잡이를 연달아 끌어도 `.task(id:)` 가 앞의 것을 취소하므로
    /// 계산은 멈춘 자리에서 한 번이다.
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
}
