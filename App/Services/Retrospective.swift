import Core
import CoreData
import Foundation

/// **월간 · 연간 회고** (docs/08-feedback.md 86 · 87번, C4 · C5).
///
/// 매주 점검의 보상이 한 달 단위로도 있어야 계속 쓴다. 한 달(또는 한 해)의
/// 기록을 한 번에 읽어 값 하나로 만든다 — 화면과 그림(공유용)이 같은 값을 쓴다.
/// 관리 객체는 여기서 끝난다. 나가는 것은 값뿐이다.
enum Retrospective {

    enum Scope: String, CaseIterable, Identifiable, Sendable {
        case month = "월간"
        case year = "연간"
        var id: String { rawValue }
    }

    struct Period: Hashable, Sendable {
        let scope: Scope
        /// 시작(포함) — 그 달 1일 또는 그 해 1월 1일.
        let start: Date
        /// 끝(제외) — 다음 달 1일 또는 다음 해 1월 1일.
        let end: Date

        var title: String {
            let calendar = Calendar.app
            let year = calendar.component(.year, from: start)
            switch scope {
            case .month: return "\(year)년 \(calendar.component(.month, from: start))월"
            case .year: return "\(year)년"
            }
        }

        /// 오늘이 속한 기간에서 `offset` 만큼 앞뒤로.
        static func containing(_ date: Date, scope: Scope, offset: Int = 0,
                               calendar: Calendar = .app) -> Period {
            let component: Calendar.Component = scope == .month ? .month : .year
            let parts: Set<Calendar.Component> = scope == .month ? [.year, .month] : [.year]
            let base = calendar.date(from: calendar.dateComponents(parts, from: date)) ?? date
            let start = calendar.date(byAdding: component, value: offset, to: base) ?? base
            let end = calendar.date(byAdding: component, value: 1, to: start) ?? start
            return Period(scope: scope, start: start, end: end)
        }

        func shifted(by delta: Int, calendar: Calendar = .app) -> Period {
            Period.containing(start, scope: scope, offset: delta, calendar: calendar)
        }

        /// 오늘을 포함하거나 지난 기간인가. 미래는 회고할 것이 없다.
        func isCurrent(asOf date: Date = .now) -> Bool { start <= date && date < end }
        func isFuture(asOf date: Date = .now) -> Bool { start > date }
    }

    struct MemberLine: Identifiable, Hashable, Sendable {
        let id: UUID
        let name: String
        let colorIndex: Int
        let start: Money?
        let end: Money?
        /// 그 기간에 제 몫을 적은 주.
        let enteredWeeks: Int

        var change: Money? {
            guard let start, let end else { return nil }
            return end - start
        }
    }

    struct Summary: Hashable, Sendable {
        let period: Period
        /// 시작 기준 스냅샷의 주차와 값 — 기간 앞의 마지막 기록. 앞 기록이 없으면 **기간 안의 첫 기록**
        /// (둘 이상 적혔을 때, 283번 — `PeriodEnds`).
        let baseAnchor: Date?
        let baseTotal: Money?
        /// **이 기간 앞에 기록이 하나도 없을 때** 기간 안의 첫 기록 날짜 (283번) — 앱을 쓰기 시작한 달 · 해다.
        /// 그러면 증감은 이 날부터 재고(`첫 기록 09.05부터`), 주간 점검도 이 주부터 센다.
        let firstRecord: Date?
        /// 기간 안의 마지막 기록.
        let endAnchor: Date?
        let endTotal: Money?
        let attribution: ChangeAttribution?
        /// 기간 안의 토요일 수 (오늘까지) / 끝낸 주 / 총액만 적은 주.
        let weeksInPeriod: Int
        let reviewedWeeks: Int
        let totalOnlyWeeks: Int
        let members: [MemberLine]
        let planGapText: String?
        /// 금액 없이 적은 계획 대비 (284번 · K13 — 금액을 뺀 공유 그림). `계획보다 약 4개월 앞서 있습니다`.
        let planGapPlainText: String?
        let planGapIsAhead: Bool
        let diaryDays: Int
        let structureChanges: Int
        let planChanges: Int
        let milestones: [String]

        var hasRecords: Bool { endTotal != nil }
        /// 증감을 **기간 안의 첫 기록부터** 쟀나 — 카드가 그 날짜를 적는다.
        var measuredFromFirstRecord: Bool { firstRecord != nil && baseTotal != nil }

        /// `11 / 12주 · 첫 기록부터 · 총액만 1주` — 회고 카드와 결산 3장이 같은 말을 쓴다.
        var reviewText: String {
            "\(reviewedWeeks) / \(weeksInPeriod)주"
                + (firstRecord != nil ? " · 첫 기록부터" : "")
                + (totalOnlyWeeks > 0 ? " · 총액만 \(totalOnlyWeeks)주" : "")
        }
    }

    // MARK: - 계산

    @MainActor
    static func summarize(
        period: Period,
        snapshots: [Snapshot],
        sessions: [ReviewSession],
        members: [Member],
        plan: Plan?,
        cashEvents: [CashEvent],
        incomes: [IncomeStream],
        diary: [DiaryEntry],
        logs: [ChangeLog],
        planProjection: ProjectionResult?? = nil,
        asOf now: Date = .now,
        calendar: Calendar = .app
    ) -> Summary {
        // **앞 기록이 없으면 기간 안의 첫 기록에서 잰다** (283번). 예전에는 기간 앞의 기록만 기준으로 삼아,
        // 앱을 쓰기 시작한 해(우리 가족의 2026년)는 석 달을 적었어도 연간 회고가 `증감을 낼 수 없습니다` 였다.
        // 달 막대(`PeriodBars`)와 같은 규칙이라 열두 달의 증감을 더하면 그해의 증감이다.
        let ends = PeriodEnds.find(in: snapshots, from: period.start, to: period.end) { $0.weekAnchor }
        let base = ends.base
        let last = ends.last
        let firstRecord: Date? = snapshots.contains { $0.weekAnchor < period.start } ? nil
            : snapshots.filter { $0.weekAnchor >= period.start && $0.weekAnchor < period.end }
                .map(\.weekAnchor).min()

        var attribution: ChangeAttribution?
        if let base, let last, let plan {
            let lumps = cashEvents
                // 날짜로 견준다 — 목돈은 만든 시각을 들고 있어서, 기준 토요일 오후에 받은
                // 목돈이 빠지거나 두 번 세였다. 예상선(`eventMonth`)과 같은 규칙 (194번 3단계).
                .filter {
                    let day = calendar.startOfDay(for: $0.date)
                    return day > base.weekAnchor && day <= last.weekAnchor
                }
                .reduce(Money.zero(.krw)) { $0 + $1.amount }
            attribution = ChangeAttribution.estimate(
                from: Money(minorUnits: base.netWorthMinor, currency: .krw),
                to: Money(minorUnits: last.netWorthMinor, currency: .krw),
                // 그때그때의 금액으로 — 계획 금액을 고친 날과 실제 넣는 금액을 적어 둔 구간을 따른다 (292번).
                schedule: plan.contributionSchedule(members: members, now: now, calendar: calendar),
                since: base.weekAnchor, until: last.weekAnchor, lumpSums: lumps, calendar: calendar)
        }

        // 기간 안의 토요일 — 오늘까지만. 아직 안 온 주를 빠뜨렸다고 세지 않는다.
        // **쓰기 시작한 달 · 해는 첫 기록의 주부터** (283번) — 9월에 시작한 해를 `12 / 50주` 라고 하지 않는다.
        // 기준일은 적은 기기의 토요일 자정이라 날 번호로 견준다(시간대가 달라도 같은 토요일이면 같다, 194번 D3).
        var weeks = 0
        var cursor = ReviewWeek.anchor(for: period.start, calendar: calendar)
        if cursor < period.start { cursor = calendar.date(byAdding: .day, value: 7, to: cursor) ?? cursor }
        let cap = min(period.end, now)
        let firstKey = firstRecord.map { ReviewWeek.dayKey($0) }
        while cursor < cap {
            if let firstKey {
                if ReviewWeek.dayKey(cursor) >= firstKey { weeks += 1 }
            } else {
                weeks += 1
            }
            guard let next = calendar.date(byAdding: .day, value: 7, to: cursor) else { break }
            cursor = next
        }
        let inPeriod = sessions.filter { $0.isComplete && $0.weekAnchor >= period.start && $0.weekAnchor < period.end }

        let lines = members.map { member -> MemberLine in
            func value(_ snapshot: Snapshot?) -> Money? {
                snapshot?.sortedLines.first { $0.memberID == member.id }
                    .map { Money(minorUnits: $0.valueMinor, currency: .krw) }
            }
            return MemberLine(
                id: member.id,
                name: member.name.isEmpty ? "이름 없음" : member.name,
                colorIndex: member.colorIndex,
                start: value(base), end: value(last),
                enteredWeeks: inPeriod.filter { $0.enteredMemberIDSet.contains(member.id) }.count)
        }

        var gapText: String?
        var gapPlainText: String?
        var gapAhead = false
        if let last {
            // 부르는 쪽이 이미 굴린 계획선이 있으면 그것을 쓴다 (263번 B1). 현황판은 본문에서 이 요약을 만들어,
            // 일기 한 글자를 칠 때마다 수백 달치 계획선을 처음부터 다시 굴렸다 — 같은 계획선을 `.task` 에서 이미 굴려 둔다.
            let projection: ProjectionResult?
            if case .some(let given) = planProjection {
                projection = given
            } else {
                projection = PlanTrack.projection(plan: plan, snapshots: snapshots, cashEvents: cashEvents,
                                                  incomes: incomes, members: members)
            }
            if let gap = PlanTrack.gap(projection, actual: Money(minorUnits: last.netWorthMinor, currency: .krw),
                                       at: last.weekAnchor) {
                // 금액 옆에 계획선 위의 자리를 함께 (284번 · K10) — 현황판 · 점검 완료와 같은 줄.
                gapText = gap.textWithLead
                gapPlainText = gap.plainText
                gapAhead = gap.isAhead
            }
        }

        let diaryDays = diary.filter {
            $0.day >= period.start && $0.day < period.end
                && !($0.goal.isEmpty && $0.result.isEmpty && $0.gratitude.isEmpty)
        }.count
        let periodLogs = logs.filter { $0.at >= period.start && $0.at < period.end }

        return Summary(
            period: period,
            baseAnchor: base?.weekAnchor,
            baseTotal: base.map { Money(minorUnits: $0.netWorthMinor, currency: .krw) },
            firstRecord: firstRecord,
            endAnchor: last?.weekAnchor,
            endTotal: last.map { Money(minorUnits: $0.netWorthMinor, currency: .krw) },
            attribution: attribution,
            weeksInPeriod: weeks,
            reviewedWeeks: inPeriod.count,
            totalOnlyWeeks: inPeriod.filter(\.isTotalOnly).count,
            members: lines,
            planGapText: gapText,
            planGapPlainText: gapPlainText,
            planGapIsAhead: gapAhead,
            diaryDays: diaryDays,
            structureChanges: periodLogs.filter { $0.kind == .structure }.count,
            planChanges: periodLogs.filter { $0.kind == .planValue }.count,
            milestones: periodLogs.filter { $0.kind == .milestone }.sorted { $0.at < $1.at }.map(\.subject)
        )
    }
}
