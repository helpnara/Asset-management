import XCTest
@testable import SlowRich

/// **현황판 `지금 할 일`** (282번) — 카드 둘을 하나로 합칠 때의 설정 옮기기와, 달 · 남은 날을 적는 말.
@MainActor
final class NowItemsTests: XCTestCase {

    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "now-items-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    /// `이번 주 점검` 만 끄고 `챙길 것` 은 켜 둔 기기 — 합친 카드를 한 번 다시 켠다.
    func testMigrationUnhidesWhenOnlyWeeklyWasHidden() {
        defaults.set("diary,weekly", forKey: DashboardCard.hiddenKey)
        DashboardCard.migrateNowCard(defaults)
        XCTAssertEqual(defaults.string(forKey: DashboardCard.hiddenKey), "diary")
        XCTAssertTrue(defaults.bool(forKey: DashboardCard.nowCardMigratedKey))
    }

    /// 둘 다 꺼 둔 기기는 그대로 숨긴다. 옛 이름 `todos` 는 읽을 때 버려진다.
    func testMigrationKeepsHiddenWhenBothWereHidden() {
        defaults.set("weekly,todos", forKey: DashboardCard.hiddenKey)
        DashboardCard.migrateNowCard(defaults)
        XCTAssertEqual(defaults.string(forKey: DashboardCard.hiddenKey), "weekly,todos")
        XCTAssertEqual(DashboardCard.hidden(from: "weekly,todos"), [.weekly])
    }

    /// `챙길 것` 만 꺼 둔 기기는 손대지 않는다 — 합친 카드는 보인다.
    func testMigrationLeavesTodosOnlyAlone() {
        defaults.set("todos", forKey: DashboardCard.hiddenKey)
        DashboardCard.migrateNowCard(defaults)
        XCTAssertEqual(defaults.string(forKey: DashboardCard.hiddenKey), "todos")
        XCTAssertTrue(DashboardCard.hidden(from: "todos").isEmpty)
    }

    /// 한 번만 한다 — 그 뒤에 사람이 다시 끈 것은 건드리지 않는다.
    func testMigrationRunsOnce() {
        DashboardCard.migrateNowCard(defaults)
        defaults.set("weekly", forKey: DashboardCard.hiddenKey)
        DashboardCard.migrateNowCard(defaults)
        XCTAssertEqual(defaults.string(forKey: DashboardCard.hiddenKey), "weekly")
    }

    /// 저장된 순서에 남은 옛 이름은 버려지고, `지금 할 일` 은 이번 주 점검이 있던 자리를 지킨다.
    func testSavedOrderDropsOldName() {
        let order = DashboardCard.order(from: "principle,todos,weekly,hero")
        XCTAssertEqual(Set(order), Set(DashboardCard.allCases))
        XCTAssertEqual(order.count, DashboardCard.allCases.count)
        let principle = order.firstIndex(of: .principle) ?? -1
        let weekly = order.firstIndex(of: .weekly) ?? -1
        let hero = order.firstIndex(of: .hero) ?? -1
        XCTAssertTrue(principle >= 0 && principle < weekly && weekly < hero)
    }

    /// 달 표시는 `2026-12` 꼴 — 달이 바뀌면 값이 달라져 `이번 달 적립` 줄이 다시 뜬다.
    func testContributionSeenStamp() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        let december = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9)))
        let january = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 16, hour: 9)))
        XCTAssertEqual(ContributionSeen.stamp(december, calendar: calendar), "2026-12")
        XCTAssertEqual(ContributionSeen.stamp(january, calendar: calendar), "2027-1")
        // 달 한가운데 날이라 기기 시간대가 어디든 같은 달이다.
        XCTAssertTrue(ContributionSeen.isSeen("2026-12", asOf: december))
        XCTAssertFalse(ContributionSeen.isSeen("2026-11", asOf: december))
        XCTAssertFalse(ContributionSeen.isSeen("", asOf: december))
        XCTAssertFalse(ContributionSeen.isSeen("2026-12", asOf: january))
    }

    func testDaysText() {
        XCTAssertEqual(NowItems.daysText(-3), "3일 지남")
        XCTAssertEqual(NowItems.daysText(0), "오늘")
        XCTAssertEqual(NowItems.daysText(26), "26일 남음")
    }
}
