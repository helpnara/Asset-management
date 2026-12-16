import Core
import CoreData
import Foundation

/// **결산을 여는 길** (docs/08-feedback.md 283번 · docs/17 K4).
/// `AppRoute.yearEnd` 에 실으면 `RootView` 가 탭 바깥에서 전체 화면으로 띄운다.
struct YearEndRoute: Identifiable, Hashable {
    let year: Int
    /// **그해를 닫는 때에 열었나** — 그해의 마지막 점검 뒤부터 이듬해 1월 31일까지. 그러면 `새해에 다시 볼 것` 장이 있고,
    /// 끝까지 넘기면 현황판 `지금 할 일` 의 줄이 꺼진다. 지난 해 결산을 다시 열 때는 그 장 없이 네 장이다.
    let isClosing: Bool
    var id: Int { year }
}

/// **이 기기에서 결산을 끝까지 넘겨 봤나** (283번). 현황판 `지금 할 일` 의 결산 줄이 이것으로 꺼진다.
///
/// `이번 달 적립` 과 같은 기억 방식이다(`ContributionSeen`) — 이 기기에만 적는다(동기화 안 함 · 모델 그대로).
/// 가족 넷이 각자 넘겨 본다.
enum YearEndSeen {
    /// 이름에 점을 넣지 않는다 — `UserDefaults` 에 직접 쓰고 화면이 `@AppStorage` 로 지켜본다(`ContributionSeen.key` 와 같은 까닭).
    static let key = "yearEndSeenYear"

    /// 화면은 `@AppStorage(key)` 로 값을 쥐고 이것으로 묻는다 — 그래야 넘겨 본 순간 줄이 사라진다.
    static func isSeen(_ stored: Int, year: Int) -> Bool { stored >= year }

    static func markSeen(_ year: Int) {
        // CI 스크린샷이 결산을 찍으려고 연 것(`-startYearEnd`)은 본 것으로 치지 않는다 — 시뮬레이터에 남아
        // 뒤에 찍는 현황판에서 결산 줄이 사라진다.
        guard !ProcessInfo.processInfo.arguments.contains("-startYearEnd") else { return }
        let defaults = UserDefaults.standard
        if defaults.integer(forKey: key) < year { defaults.set(year, forKey: key) }
    }
}

/// **한 해 결산 · 새해 계획** 의 앱 쪽 셈 (283번). 날짜 · 금액 판정은 `Core` 의 `YearEnd` 가 하고,
/// 여기는 관리 객체에서 그 재료를 뽑고 단추 둘이 하는 일을 적는다.
@MainActor
enum YearEndClosing {

    // MARK: - 언제 · 어느 해

    /// **지금 닫을 해.** 12월은 그해의 마지막 점검을 끝낸 뒤부터, 1월은 한 달 내내 지난해 — 그 밖에는 없다.
    static func closingYear(sessions: [ReviewSession], asOf now: Date = .now) -> Int? {
        let anchors = sessions.filter { !$0.isGone && $0.isComplete }.map(\.weekAnchor)
        if let year = YearEnd.closingYear(asOf: now, completedAnchors: anchors) { return year }
        // CI 스크린샷이 줄을 찍을 수 있게 — 닫는 때가 아니어도(마지막 점검 전 · 2 ~ 11월) 올해를 닫는 것으로 친다.
        // 1월에는 위에서 이미 지난해가 나온다.
        if ProcessInfo.processInfo.arguments.contains("-showYearEndRow") {
            return Calendar.app.component(.year, from: now)
        }
        return nil
    }

    /// 그해의 회고 기간 — 1월 1일부터 이듬해 1월 1일 앞까지.
    static func period(of year: Int, calendar: Calendar = .app) -> Retrospective.Period {
        let inside = calendar.date(from: DateComponents(year: year, month: 7, day: 1)) ?? .now
        return Retrospective.Period.containing(inside, scope: .year, calendar: calendar)
    }

    /// **그해에 넘겨 볼 숫자가 있나** — 증감을 낼 수 있어야 한다(앞 기록이 있거나, 그해에 두 번 이상 적었거나).
    /// 문 넷(현황판 · 점검 완료 · 회고 · 결산 자신)이 같은 판정을 쓴다.
    static func hasFigures(year: Int, snapshots: [Snapshot]) -> Bool {
        let period = period(of: year)
        let ends = PeriodEnds.find(in: snapshots.filter { !$0.isGone },
                                   from: period.start, to: period.end) { $0.weekAnchor }
        return ends.base != nil && ends.last != nil
    }

    /// 그해의 결산을 여는 길. 지금 닫는 해면 `새해에 다시 볼 것` 장이 함께 열린다.
    static func route(for year: Int, sessions: [ReviewSession]) -> YearEndRoute {
        YearEndRoute(year: year, isClosing: closingYear(sessions: sessions) == year)
    }

    /// **그해를 닫는 창이 열리는 날** — 그해의 마지막 점검 주의 토요일(2026년은 12월 26일).
    /// 이날부터의 일(월 적립을 고쳤나 · 계획을 확인했나)이 "이번 결산에 한 일" 이다.
    static func windowStart(of year: Int, calendar: Calendar = .app) -> Date {
        let lastDay = calendar.date(from: DateComponents(year: year, month: 12, day: 31)) ?? .now
        return ReviewWeek.anchor(for: lastDay, calendar: calendar)
    }

    // MARK: - 매월 적립 올리기

    /// **이번 결산 창에서 `매월 적립` 을 고친 날** — 결산의 단추로 올렸든 `계획` 탭에서 고쳤든. 없으면 nil.
    /// 변경 이력의 `고친 것 — 월 적립 · …` 줄에서 읽는다(금액은 이력에 없다 — 이름만 본다).
    static func contributionChangedAt(inWindowOf year: Int, logs: [ChangeLog]) -> Date? {
        let start = windowStart(of: year)
        return logs
            .filter { !$0.isGone && $0.kind == .planValue && $0.at >= start }
            .filter { ChangeLogger.lists(Plan.contributionLabel, in: ChangeLogger.names(of: $0.summary)) }
            .map(\.at)
            .max()
    }

    /// **새해 월 적립으로 권할 금액** — 지금 값에 계획의 `적립액 연 증가율` 을 한 번 곱해 만원 단위로 맞춘 값.
    ///
    /// 권하지 않는 때: `구성원별로 나눠 넣기` 를 쓰는 계획(금액이 구성원마다 따로 있다) · 이번 결산 창에서 이미 고쳤을 때 ·
    /// 증가율이 0 이거나 올려도 같은 값일 때(`YearEnd.raisedContribution`).
    static func raiseOffer(plan: Plan, year: Int, logs: [ChangeLog]) -> Money? {
        guard !plan.isGone, !plan.usesMemberContributions,
              contributionChangedAt(inWindowOf: year, logs: logs) == nil else { return nil }
        return YearEnd.raisedContribution(plan.monthlyContribution, growth: plan.contributionGrowth)
    }

    /// 계획의 `매월 적립` 을 올린다. `계획` 탭에서 손으로 고친 것과 같은 자국을 남긴다 —
    /// `마지막 수정` 을 찍고 변경 이력에 `월 적립` 으로 적는다(금액은 안 적는다). 저장은 `Autosave` 가 한다.
    static func raise(_ plan: Plan, to amount: Money, in context: NSManagedObjectContext) {
        guard !plan.isGone, amount.minorUnits > plan.monthlyContributionMinor else { return }
        plan.monthlyContributionMinor = amount.minorUnits
        plan.touch()
        ChangeLogger.planChanged(labels: [Plan.contributionLabel], in: context)
    }

    // MARK: - 이 계획으로 갑니다

    /// 변경 이력에 남는 한 줄 — 쓰는 쪽과 읽는 쪽이 같은 글을 쓴다.
    static func confirmSummary(closing year: Int) -> String {
        "\(year + 1)년에도 이 계획으로 갑니다"
    }

    /// **이번 결산에서 계획을 확인한 기록** — 날짜와 누가. 없으면 nil.
    static func confirmation(of year: Int, logs: [ChangeLog]) -> (at: Date, actor: String)? {
        let start = windowStart(of: year)
        let summary = confirmSummary(closing: year)
        return logs
            .filter { !$0.isGone && $0.kind == .other && $0.at >= start && $0.summary == summary }
            .max { $0.at < $1.at }
            .map { (at: $0.at, actor: $0.actor) }
    }

    /// **값은 그대로 두고 계획을 다시 본 것으로 적는다.** 계획의 `마지막 수정` 이 오늘이 되어 현황판의 `계획 다시 보기`
    /// (1년 넘게 안 고친 계획, 43번)가 함께 꺼지고, 변경 이력에 한 줄이 남는다.
    static func confirm(_ plan: Plan, closing year: Int, in context: NSManagedObjectContext) {
        guard !plan.isGone else { return }
        // `touch()` 는 1초 안에 다시 부르면 넘어간다 — 방금 `올리기` 를 누른 뒤여도 날짜는 오늘이다.
        plan.touch()
        ChangeLogger.record(.other, subject: "계획", summary: confirmSummary(closing: year), in: context)
    }
}
