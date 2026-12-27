import Core
import Foundation

/// **계획을 따라가고 있나 — 현황판 줄과 `실제 넣는 금액` 화면이 함께 쓰는 말** (docs/08-feedback.md 292번).
///
/// 2026-12-27 사용자: *"못 따라가고 있다면 그때 계획을 수정하는 것이고, 그 동안은 앱 피드백을 통해서 계속 따라 갈 수
/// 있게 해주는 앱이 되어야"*. 그래서 계획과 다르게 넣는 동안은 **줄로만 알리고**, 오래(여섯 달) 이어지면 그때 한 번
/// "다시 계획대로 넣을지 · 계획을 고칠지" 를 묻는다. 셈은 `Core.ContributionSchedule` 이 한다.
enum ContributionFollow {

    /// `조금 더 지켜봅니다` 를 누르면 이 날까지는 묻지 않는다 — 기기마다의 설정이다.
    static let snoozeKey = "actualContribution.reviewSnoozedUntil"
    /// 미뤄 두는 달 수.
    static let snoozeMonths = 3

    static func isSnoozed(_ until: Double, now: Date = .now) -> Bool {
        now.timeIntervalSince1970 < until
    }

    static func snoozeDeadline(from now: Date = .now, calendar: Calendar = .app) -> Double {
        (calendar.date(byAdding: .month, value: snoozeMonths, to: now) ?? now).timeIntervalSince1970
    }

    /// 지금 물을 때인가 — 오래 어긋났고, 미뤄 두지 않았다.
    static func asksReview(_ deviation: ContributionSchedule.Deviation, snoozedUntil: Double, now: Date = .now) -> Bool {
        deviation.needsReview && !isSnoozed(snoozedUntil, now: now)
    }

    /// `계획보다 매달 50만원 덜 넣는 중` · `계획보다 매달 30만원 더 넣는 중`
    static func title(_ deviation: ContributionSchedule.Deviation) -> String {
        let size = Won.abbreviated(Money(minorUnits: abs(deviation.delta.minorUnits), currency: .krw), suffix: "원")
        return "계획보다 매달 \(size) \(deviation.isUnder ? "덜" : "더") 넣는 중"
    }

    /// `4달째 · 계획 250만 · 실제 200만`. 물을 때가 되면 `6달째 · 계획대로 넣을지 계획을 고칠지 정할 때입니다`.
    static func detail(_ deviation: ContributionSchedule.Deviation, asksReview: Bool) -> String {
        let span = deviation.months > 0 ? "\(deviation.months)달째" : "이번 달부터"
        if asksReview { return "\(span) · 계획대로 넣을지 계획을 고칠지 정할 때입니다" }
        return "\(span) · 계획 \(Won.abbreviated(deviation.planned)) · 실제 \(Won.abbreviated(deviation.paid))"
    }
}
