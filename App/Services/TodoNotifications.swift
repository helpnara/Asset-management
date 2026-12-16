import Core
import Foundation
import UserNotifications

/// 기한 알림.
///
/// 주간 점검 알림과 **따로 건다.** 토요일 알림은 "숫자를 적는" 행동을 부르고
/// 이건 "기한이 왔다"를 알린다. 둘을 한 알림에 섞으면 둘 다 무시하게 된다.
///
/// 앱이 뜰 때마다, 그리고 할 일을 고칠 때마다 통째로 다시 건다.
/// 개별 취소·갱신을 추적하면 어긋나는 자리가 생긴다.
enum TodoNotifications {

    private static let prefix = "todo-"
    private static let maturityPrefix = "maturity-"

    /// 여기서 건 알림의 종류 — 눌렀을 때 갈 곳을 가른다 (280번).
    enum Kind: Sendable {
        /// 챙길 것의 기한 (`30일 뒤까지` · `오늘까지`).
        case todo
        /// 계좌 만기.
        case maturity
    }

    /// 이 식별자가 여기서 건 알림이면 그 종류, 아니면 nil.
    ///
    /// **종류표(`categoryIdentifier`) 대신 식별자 머리로 가른다** (280번). 이 알림들은 종류표 없이
    /// 나가서, 누르면 기본 동작(주간 점검 열기)으로 빠졌다. 식별자는 예전 판이 걸어 둔 알림에도
    /// 그대로 붙어 있으므로, 고친 판을 한 번도 안 연 채 눌러도 제자리로 간다.
    static func kind(ofIdentifier identifier: String) -> Kind? {
        if identifier.hasPrefix(prefix) { return .todo }
        if identifier.hasPrefix(maturityPrefix) { return .maturity }
        return nil
    }

    /// 액터 경계를 건너는 입력. `@Model` 은 `Sendable` 이 아니므로 값만 뽑아 넘긴다
    /// (CLAUDE.md 규칙).
    struct Input: Sendable {
        struct Item: Sendable {
            var id: UUID
            var title: String
            var dueDate: Date
            var repeatsYearly: Bool
        }
        var items: [Item]
        /// 계좌 만기 (docs/08-feedback.md 28번). 할 일과 같은 길을 타되
        /// **미리** 알린다 — 만기 당일에 알아도 할 수 있는 것이 없다.
        var maturities: [Item]

        @MainActor
        init(items: [TodoItem], accounts: [Account]) {
            self.items = items.compactMap { item in
                // 막 지운 것은 빼고 (189번) — 지운 뒤라 `id` 가 비어 있을 수 있다.
                guard !item.isGone, !item.isDone, let due = item.dueDate else { return nil }
                return Item(id: item.id,
                            title: item.title.isEmpty ? "챙길 것" : item.title,
                            dueDate: due,
                            repeatsYearly: item.repeatsYearly)
            }

            let calendar = Calendar.app
            self.maturities = accounts.compactMap { account in
                guard !account.isGone, !account.isArchived, let matures = account.maturesOn else { return nil }
                // 30일 전에 알린다. 이미 30일 안이면 만기 당일에라도 알린다.
                let early = calendar.date(byAdding: .day, value: -30, to: matures) ?? matures
                let fireDate = early > .now ? early : matures
                guard fireDate > .now else { return nil }
                // 잠긴 화면에 뜨는 제목이라 **계좌 이름은 안 넣는다** (194번 P7) — 기관명이
                // 들어간 이름이 흔하다. 누구의 어떤 종류인지만.
                let owner = account.owner?.name ?? ""
                let name = account.kind.label
                return Item(id: account.id,
                            title: owner.isEmpty ? name : "\(owner) · \(name)",
                            dueDate: fireDate,
                            repeatsYearly: false)
            }
        }
    }

    static func refresh(_ input: Input) async {
        let center = UNUserNotificationCenter.current()
        guard await ReviewNotifications.authorizationStatus() != .denied else { return }

        let existing = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(prefix) || $0.hasPrefix(maturityPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: existing)

        let calendar = Calendar.app
        for item in input.items {
            // 지난 기한에는 걸지 않는다. 해마다 되돌아오는 것만 다음 해로 민다.
            //
            // **날짜로 견주고, 몇 해든 민다** (194번 D4). 예전에는 시각까지 견줘서 기한
            // 당일 아침에 앱을 열면(기한 시각이 만든 때의 시각이라 지금보다 앞일 수 있다)
            // 걸어 둔 9시 알림을 지우고 다시 안 걸었다. 한 해만 밀어서 두 해 넘게 지난
            // 반복 항목은 영영 안 알렸다.
            let today = calendar.startOfDay(for: .now)
            var due = calendar.startOfDay(for: item.dueDate)
            if due < today {
                guard item.repeatsYearly else { continue }
                var guardCount = 0
                while due < today, guardCount < 200,
                      let next = calendar.date(byAdding: .year, value: 1, to: due) {
                    due = next
                    guardCount += 1
                }
                guard due >= today else { continue }
            }

            // **30일 전에 한 번, 당일에 한 번** (172번). 만기(28번)와 같은 규칙 —
            // 당일에 알아도 할 수 있는 것이 없는 일이 많다.
            let early = calendar.date(byAdding: .day, value: -30, to: due) ?? due
            let fires: [(Date, String, String)] = early > .now
                ? [(early, "-early", "30일 뒤까지 — \(item.title)"), (due, "", "오늘까지 — \(item.title)")]
                : [(due, "", "오늘까지 — \(item.title)")]
            for (fireDate, suffix, title) in fires {
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = "더보기 → 챙길 것에서 확인하세요."
                content.sound = .default

                // 트리거는 날짜 숫자를 기기 달력으로 읽는다 — 그 달력으로 뽑는다 (194번 D2).
                var components = Calendar.current.dateComponents([.year, .month, .day], from: fireDate)
                components.hour = 9
                components.minute = 0

                let request = UNNotificationRequest(
                    identifier: prefix + item.id.uuidString + suffix,
                    content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                )
                try? await center.add(request)
            }
        }

        for item in input.maturities {
            let content = UNMutableNotificationContent()
            content.title = "만기가 다가옵니다 — \(item.title)"
            content.body = "연장할지 옮길지 정해 두세요. 자산 탭에서 계좌를 열면 날짜가 보입니다."
            content.sound = .default

            var components = Calendar.current.dateComponents([.year, .month, .day], from: item.dueDate)
            components.hour = 9
            components.minute = 0

            let request = UNNotificationRequest(
                identifier: maturityPrefix + item.id.uuidString,
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
            try? await center.add(request)
        }
    }
}
