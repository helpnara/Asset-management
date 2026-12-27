import CoreData
import XCTest
@testable import SlowRich

/// **백업 왕복 · 형식 번호 · 못 읽은 칸** (docs/18-stage5-foundation.md 5-5 · 5-6).
///
/// 저장소는 둘 다 인메모리다 — 체험 자료를 채운 쪽에서 백업을 만들고, 빈 쪽으로 되돌린다.
/// 진짜 저장소 · iCloud 에는 닿지 않는다.
@MainActor
final class BackupTests: XCTestCase {

    private func json(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func data(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    /// 체험 자료 → 백업 → 빈 저장소로 되돌림. 엔티티마다 줄 수가 같아야 한다.
    func testRoundTripKeepsEveryEntity() throws {
        let sourceContainer = Persistence.makeTrialContainer()
        let source = sourceContainer.viewContext
        let document = BackupDocument.make(from: source)
        XCTAssertEqual(document.formatVersion, BackupDocument.currentFormat)

        let decoded = try BackupDocument.decode(try document.encoded())
        let targetContainer = Persistence.makeEmptyContainer()
        let target = targetContainer.viewContext
        XCTAssertTrue(BackupDocument.restore(decoded, into: target), "되돌리기 저장 실패: \(Autosave.shared.lastFailure ?? "")")

        // 가구는 되돌릴 때 새로 매단다. 변경 이력은 "백업 되돌리기" 한 줄이 더 붙는다.
        let skipped: Set<String> = ["Household", "ChangeLog"]
        for name in Persistence.managedObjectModel.entities.compactMap(\.name).sorted() where !skipped.contains(name) {
            let request = NSFetchRequest<NSManagedObject>(entityName: name)
            XCTAssertEqual(try target.count(for: request), try source.count(for: request), "\(name) 줄 수가 다르다")
        }
        let logs = NSFetchRequest<NSManagedObject>(entityName: "ChangeLog")
        XCTAssertGreaterThan(try target.count(for: logs), try source.count(for: logs))

        // 줄 수만이 아니라 값도 — 이름과 주마다의 순자산.
        XCTAssertEqual(Set(target.all(Member.self).map(\.name)), Set(source.all(Member.self).map(\.name)))
        XCTAssertEqual(Set(target.all(Holding.self).map(\.name)), Set(source.all(Holding.self).map(\.name)))
        func worth(_ context: NSManagedObjectContext) -> [Date: Int] {
            Dictionary(context.all(Snapshot.self).map { ($0.weekAnchor, $0.netWorthMinor) }, uniquingKeysWith: max)
        }
        XCTAssertEqual(worth(target), worth(source))
    }

    /// 캡처로 채우기가 기억한 계좌 표시 · 증권사 이름도 백업으로 돌아온다 (222번, 모델 3판).
    func testCaptureMemoryRoundTrips() throws {
        let source = Persistence.makeTrialContainer().viewContext
        let account = try XCTUnwrap(source.all(Account.self).first)
        let holding = try XCTUnwrap(account.sortedHoldings.first)
        account.captureKey = "012345678901"
        holding.captureName = "가나 증권 이름(예시)"
        let decoded = try BackupDocument.decode(try BackupDocument.make(from: source).encoded())
        let target = Persistence.makeEmptyContainer().viewContext
        XCTAssertTrue(BackupDocument.restore(decoded, into: target))
        XCTAssertEqual(target.all(Account.self).first { $0.id == account.id }?.captureKey, "012345678901")
        XCTAssertEqual(target.all(Holding.self).first { $0.id == holding.id }?.captureName, "가나 증권 이름(예시)")
    }

    /// 회고 한 줄(모델 4판, 256번 B)이 백업을 건너 그대로 온다.
    func testRetroNoteRoundTrips() throws {
        let source = Persistence.makeTrialContainer().viewContext
        let note = RetroNote(context: source)
        note.scopeRaw = "month"
        note.periodStart = Date(timeIntervalSince1970: 1_764_514_800)
        note.keptRaw = RetroNote.Kept.partly.rawValue
        note.body = "예시 — 둘째 주 적립을 미뤘다. 다음 달은 월급날 자동이체로."
        note.actor = "예시"
        let decoded = try BackupDocument.decode(try BackupDocument.make(from: source).encoded())
        let target = Persistence.makeEmptyContainer().viewContext
        XCTAssertTrue(BackupDocument.restore(decoded, into: target))
        let restored = try XCTUnwrap(target.all(RetroNote.self).first { $0.id == note.id })
        XCTAssertEqual(restored.kept, .partly)
        XCTAssertEqual(restored.body, note.body)
        XCTAssertEqual(restored.periodStart, note.periodStart)
        XCTAssertNotNil(restored.household)
    }

    /// 혼합형 펀드의 주식 비중(모델 5판, 258번)이 백업을 건너 그대로 온다.
    func testMixedFundShareRoundTrips() throws {
        let source = Persistence.makeTrialContainer().viewContext
        let holding = try XCTUnwrap(source.all(Holding.self).first)
        holding.equityShareBP = 7_000
        let decoded = try BackupDocument.decode(try BackupDocument.make(from: source).encoded())
        let target = Persistence.makeEmptyContainer().viewContext
        XCTAssertTrue(BackupDocument.restore(decoded, into: target))
        XCTAssertEqual(target.all(Holding.self).first { $0.id == holding.id }?.equityShareBP, 7_000)
    }

    /// 적립 금액 이력(모델 7판, 288번)이 백업을 건너 그대로 온다 — 되돌리기 지점도 이 문서를 쓴다.
    func testContributionStepsRoundTrip() throws {
        let source = Persistence.makeTrialContainer().viewContext
        let plan = try XCTUnwrap(Plan.primary(source.all(Plan.self)))
        plan.contributionStepsRaw = "2026-09-01=4120000;2027-01-05=4240000"
        let decoded = try BackupDocument.decode(try BackupDocument.make(from: source).encoded())
        let target = Persistence.makeEmptyContainer().viewContext
        XCTAssertTrue(BackupDocument.restore(decoded, into: target))
        let restored = try XCTUnwrap(target.all(Plan.self).first { $0.id == plan.id })
        XCTAssertEqual(restored.contributionStepsRaw, "2026-09-01=4120000;2027-01-05=4240000")
    }

    /// 실제 넣는 금액(모델 8판, 292번)도 백업을 건너 그대로 온다.
    func testActualContributionStepsRoundTrip() throws {
        let source = Persistence.makeTrialContainer().viewContext
        let plan = try XCTUnwrap(Plan.primary(source.all(Plan.self)))
        plan.actualContributionStepsRaw = "2026-09-01=2000000;2026-12-01=p"
        let decoded = try BackupDocument.decode(try BackupDocument.make(from: source).encoded())
        let target = Persistence.makeEmptyContainer().viewContext
        XCTAssertTrue(BackupDocument.restore(decoded, into: target))
        let restored = try XCTUnwrap(target.all(Plan.self).first { $0.id == plan.id })
        XCTAssertEqual(restored.actualContributionStepsRaw, "2026-09-01=2000000;2026-12-01=p")
    }

    /// 투자 국가(모델 6판, 273번)가 백업을 건너 그대로 온다 — 상장 한국 · 투자 미국.
    func testInvestmentCountryRoundTrips() throws {
        let source = Persistence.makeTrialContainer().viewContext
        let holding = try XCTUnwrap(source.all(Holding.self).first)
        holding.listingCountryCode = "KR"
        holding.investmentCountry = "US"
        let decoded = try BackupDocument.decode(try BackupDocument.make(from: source).encoded())
        let target = Persistence.makeEmptyContainer().viewContext
        XCTAssertTrue(BackupDocument.restore(decoded, into: target))
        let restored = try XCTUnwrap(target.all(Holding.self).first { $0.id == holding.id })
        XCTAssertEqual(restored.listingCountryCode, "KR")
        XCTAssertEqual(restored.investmentCountry, "US")
    }

    /// 더 새 판 앱이 만든 백업(형식 2)은 거절한다 — "업데이트하세요" (R6).
    func testNewerFormatIsRefused() throws {
        let sourceContainer = Persistence.makeTrialContainer()
        let source = sourceContainer.viewContext
        var object = try json(try BackupDocument.make(from: source).encoded())
        object["formatVersion"] = BackupDocument.currentFormat + 1
        XCTAssertThrowsError(try BackupDocument.decode(try data(object))) { error in
            XCTAssertEqual(error as? BackupDocument.ReadError, .newerFormat(BackupDocument.currentFormat + 1))
        }
    }

    /// 칸 하나가 빠지면 **그 칸 이름** 을 알려 준다.
    func testMissingFieldIsNamed() throws {
        let sourceContainer = Persistence.makeTrialContainer()
        let source = sourceContainer.viewContext
        var object = try json(try BackupDocument.make(from: source).encoded())
        var members = try XCTUnwrap(object["members"] as? [[String: Any]])
        members[0]["name"] = nil
        object["members"] = members
        XCTAssertThrowsError(try BackupDocument.decode(try data(object))) { error in
            XCTAssertEqual(error as? BackupDocument.ReadError, .field(path: "members[0].name", problem: "칸이 없음"))
        }
    }

    /// 금액 · 연도 · 비율이 범위 밖이면 되돌리기 전에 막고 그 칸을 알려 준다 (263번 A4).
    func testOutOfRangeValuesAreRefused() throws {
        let source = Persistence.makeTrialContainer().viewContext
        let base = try json(try BackupDocument.make(from: source).encoded())
        // 체험 자료 그대로는 통과한다.
        XCTAssertNil(BackupDocument.outOfRange(try data(base)))

        var object = base
        var plan = try XCTUnwrap(object["plan"] as? [String: Any])
        plan["monthlyContributionMinor"] = 5_000_000_000_000_000
        object["plan"] = plan
        XCTAssertThrowsError(try BackupDocument.decode(try data(object))) { error in
            XCTAssertEqual(error as? BackupDocument.ReadError,
                           .field(path: "plan.monthlyContributionMinor", problem: "금액이 1조 원을 넘습니다"))
        }

        object = base
        plan = try XCTUnwrap(object["plan"] as? [String: Any])
        plan["horizonYear"] = 100_000
        object["plan"] = plan
        XCTAssertEqual(BackupDocument.outOfRange(try data(object)),
                       .field(path: "plan.horizonYear", problem: "연도가 범위를 벗어났습니다"))

        object = base
        plan = try XCTUnwrap(object["plan"] as? [String: Any])
        plan["inflationBP"] = -10_000
        object["plan"] = plan
        XCTAssertEqual(BackupDocument.outOfRange(try data(object)),
                       .field(path: "plan.inflationBP", problem: "비율이 범위를 벗어났습니다"))
    }

    /// 백업이 아닌 파일은 백업이 아니라고만 한다.
    func testNotABackup() {
        for text in ["hello", "[1, 2, 3]", "{\"formatVersion\": \"x\"}"] {
            XCTAssertThrowsError(try BackupDocument.decode(Data(text.utf8)), text) { error in
                XCTAssertEqual(error as? BackupDocument.ReadError, .notBackup, text)
            }
        }
    }
}
