import Core
import CoreData
import XCTest
@testable import SlowRich

/// **저절로 남는 되돌리기 지점 · 계획선 위의 자리 · 금액을 뺀 그림의 숫자** (284번 · 2.0 ④).
///
/// 저장소는 인메모리, 지점 폴더는 시험마다 새 임시 폴더다 — 진짜 지점 폴더에는 닿지 않는다.
/// 날짜의 요일과 퍼센트 기댓값은 파이썬(`datetime` · `Decimal`)으로 따로 셌다 — 2026-12-19 는 토요일이다.
@MainActor
final class RestorePointStoreTests: XCTestCase {

    private func makeFolder() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("restore-points-test-\(UUID().uuidString)", isDirectory: true)
    }

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        Calendar.app.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func won(_ value: Int) -> Money { Money(minorUnits: value, currency: .krw) }

    // MARK: - 지점

    /// 되돌리기 직전 지점을 남기고, 목록에서 읽고, 그 지점으로 빈 저장소를 되살린다.
    func testBeforeRestorePointRoundTrips() throws {
        let folder = makeFolder()
        defer { RestorePointStore.removeAll(in: folder) }
        let source = Persistence.makeTrialContainer().viewContext

        XCTAssertTrue(RestorePointStore.saveBeforeRestore(from: source, at: day(2026, 12, 19, hour: 15, minute: 30),
                                                          in: folder))
        let points = RestorePointStore.list(in: folder)
        XCTAssertEqual(points.map(\.entry.name), ["before-restore-20261219-153000.json"])
        XCTAssertEqual(points.first?.title, "되돌리기 직전 · 2026.12.19 15:30")
        XCTAssertGreaterThan(points.first?.bytes ?? 0, 0)

        let document = try RestorePointStore.load(try XCTUnwrap(points.first))
        let target = Persistence.makeEmptyContainer().viewContext
        XCTAssertTrue(BackupDocument.restore(document, into: target))
        XCTAssertEqual(Set(target.all(Member.self).map(\.name)), Set(source.all(Member.self).map(\.name)))
        XCTAssertEqual(target.all(Snapshot.self).count, source.all(Snapshot.self).count)
    }

    /// 빈 저장소는 남기지 않는다 — 되돌릴 것이 없다.
    func testEmptyStoreLeavesNoPoint() {
        let folder = makeFolder()
        defer { RestorePointStore.removeAll(in: folder) }
        let empty = Persistence.makeEmptyContainer().viewContext
        XCTAssertFalse(RestorePointStore.saveBeforeRestore(from: empty, in: folder))
        XCTAssertTrue(RestorePointStore.list(in: folder).isEmpty)
    }

    /// 되돌리기 직전 지점은 두 벌까지다 — 셋째를 남기면 가장 오래된 것이 지워진다.
    func testBeforeRestorePointsKeepTheNewestTwo() {
        let folder = makeFolder()
        defer { RestorePointStore.removeAll(in: folder) }
        let source = Persistence.makeTrialContainer().viewContext
        for hour in [9, 10, 11] {
            XCTAssertTrue(RestorePointStore.saveBeforeRestore(from: source, at: day(2026, 12, 19, hour: hour), in: folder))
        }
        XCTAssertEqual(RestorePointStore.list(in: folder).map(\.entry.stamp), ["20261219-110000", "20261219-100000"])
    }

    /// 목록은 되돌리기 직전 지점 다음에 점검 지점, 각각 새것부터. 규칙 밖의 파일은 보이지 않는다.
    func testListOrderTitlesAndUnknownFiles() throws {
        let folder = makeFolder()
        defer { RestorePointStore.removeAll(in: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["weekly-2026-12-12.json", "weekly-2026-12-19.json", "before-restore-20261214-080500.json",
                     "느린부자 백업 2026-12-19.json", "weekly-notes.txt"] {
            try Data("{}".utf8).write(to: folder.appendingPathComponent(name))
        }
        let points = RestorePointStore.list(in: folder)
        XCTAssertEqual(points.map(\.title), ["되돌리기 직전 · 2026.12.14 08:05",
                                             "2026.12.19 (토) 주 점검 뒤",
                                             "2026.12.12 (토) 주 점검 뒤"])
        XCTAssertEqual(points.map(\.exportName), ["느린부자 되돌리기 직전 20261214-080500.json",
                                                  "느린부자 되돌리기 지점 2026-12-19.json",
                                                  "느린부자 되돌리기 지점 2026-12-12.json"])
        // 모양만 맞고 속이 백업이 아닌 지점은 읽을 때 걸러진다 — 확인 창까지 가지 않는다.
        XCTAssertThrowsError(try RestorePointStore.load(points[0]))
    }

    /// 가장 최근에 끝낸 점검의 지점이 없으면 남기고, 있으면 다시 쓰지 않는다. 쓰는 일은 뒤에서 하므로 기다린다.
    func testCatchUpLeavesOnePointForTheLatestReview() async throws {
        let folder = makeFolder()
        defer { RestorePointStore.removeAll(in: folder) }
        let source = Persistence.makeTrialContainer().viewContext
        let latest = try XCTUnwrap(source.all(ReviewSession.self).filter(\.isComplete).map(\.weekAnchor).max())
        let expected = RestorePoints.fileName(kind: .weekly, stamp: DiaryExport.dayFormatter.string(from: latest))

        RestorePointStore.catchUp(from: source, in: folder)
        // 쓰는 일은 낮은 우선순위로 뒤에서 한다 — 바쁜 CI 러너에서는 10초 안에 차례가 안 오기도 했다
        // (12-17 CI 424: 다른 시험은 다 통과했는데 이 기다림만 넘겼다). 넉넉히 기다리고, 그래도 없으면
        // 폴더에 든 것과 마지막 실패 까닭을 함께 적어 "늦은 것" 과 "못 쓴 것" 을 가린다.
        var names: [String] = []
        for _ in 0..<600 {
            names = RestorePointStore.list(in: folder).map(\.entry.name)
            if !names.isEmpty { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let found = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        XCTAssertEqual(names, [expected],
                       "폴더: \(found) · 마지막 실패: \(RestorePointStore.lastFailure ?? "없음")")

        // 한 번 더 불러도 같은 한 벌이다.
        RestorePointStore.catchUp(from: source, in: folder)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(RestorePointStore.list(in: folder).map(\.entry.name), [expected])
    }

    /// **체험 자료의 지점은 진짜 지점 폴더에 닿지 않는다** (288번). 빌드 206 ~ 208 은 사용자가 들어온 체험을
    /// 진짜로 보아, 체험 가족의 지점을 진짜 폴더에 쓰고 체험 중의 `데이터 전부 지우기` 가 진짜 지점을 지웠다.
    func testSampleDataKeepsItsPointsApart() throws {
        let sample = try XCTUnwrap(RestorePointStore.pointsFolder(sampleData: true))
        let real = try XCTUnwrap(RestorePointStore.pointsFolder(sampleData: false))
        XCTAssertNotEqual(sample.standardizedFileURL.path, real.standardizedFileURL.path)
        XCTAssertTrue(sample.standardizedFileURL.path
            .hasPrefix(FileManager.default.temporaryDirectory.standardizedFileURL.path))
        XCTAssertFalse(real.standardizedFileURL.path
            .hasPrefix(FileManager.default.temporaryDirectory.standardizedFileURL.path))
    }

    /// 전부 지우기는 지점도 지운다.
    func testRemoveAll() {
        let folder = makeFolder()
        let source = Persistence.makeTrialContainer().viewContext
        XCTAssertTrue(RestorePointStore.saveBeforeRestore(from: source, in: folder))
        RestorePointStore.removeAll(in: folder)
        XCTAssertTrue(RestorePointStore.list(in: folder).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    // MARK: - 계획선 위의 자리 (K10)

    private func gap(delta: Int, onPlan: Int = 1_000_000_000, withinBand: Bool = false, lead: Int?) -> PlanTrack.Gap {
        PlanTrack.Gap(onPlan: won(onPlan), actual: won(onPlan + delta), delta: won(delta), isAhead: delta > 0,
                      isWithinBand: withinBand, text: withinBand ? "계획대로 가고 있습니다" : "금액 줄",
                      compact: "", leadMonths: lead)
    }

    func testLeadTextFollowsTheSign() {
        XCTAssertEqual(gap(delta: 23_000_000, lead: 4).leadText, "약 4개월 앞")
        XCTAssertEqual(gap(delta: -80_000_000, lead: -15).leadText, "약 1년 3개월 뒤")
        XCTAssertNil(gap(delta: 23_000_000, lead: nil).leadText)
        XCTAssertEqual(gap(delta: 23_000_000, lead: 4).textWithLead, "금액 줄 · 약 4개월 앞")
        XCTAssertEqual(gap(delta: 23_000_000, lead: nil).textWithLead, "금액 줄")
    }

    /// 금액 없이 적는 꼴 — 달 수가 있으면 달 수로, 없으면 계획 금액에 견준 비율로.
    func testPlainTextCarriesNoAmount() {
        XCTAssertEqual(gap(delta: 23_000_000, lead: 4).plainText, "계획보다 약 4개월 앞서 있습니다")
        XCTAssertEqual(gap(delta: -80_000_000, lead: -15).plainText, "계획보다 약 1년 3개월 뒤에 있습니다")
        // 2,300만 / 10억 = 2.3%, 8,000만 / 10억 = 8.0%
        XCTAssertEqual(gap(delta: 23_000_000, lead: nil).plainText, "계획보다 2.3% 앞서 있습니다")
        XCTAssertEqual(gap(delta: -80_000_000, lead: nil).plainText, "계획보다 8.0% 뒤에 있습니다")
        XCTAssertEqual(gap(delta: 1_000_000, withinBand: true, lead: nil).plainText, "계획대로 가고 있습니다")
    }

    // MARK: - 금액을 뺀 그림의 숫자 (K13)

    /// 지난 기록에 견준 증감률. 10억에서 1,200만 늘면 +1.2%, 500만 줄면 −0.5%.
    func testChangePercent() {
        XCTAssertEqual(ReviewShareCard.changePercent(change: won(12_000_000), total: won(1_012_000_000)), "+1.2%")
        XCTAssertEqual(ReviewShareCard.changePercent(change: won(-5_000_000), total: won(995_000_000)), "−0.5%")
        XCTAssertEqual(ReviewShareCard.changePercent(change: won(0), total: won(1_000_000_000)), "0.0%")
        // 지난 총액이 0 이하면 견줄 수 없다.
        XCTAssertNil(ReviewShareCard.changePercent(change: won(5_000_000), total: won(5_000_000)))
        XCTAssertNil(ReviewShareCard.changePercent(change: won(5_000_000), total: won(-1_000_000)))
    }

    /// 구성원의 몫은 합이 100 이 되게 맞춘다. 빚이 더 많은 구성원이 있으면 몫을 내지 않는다.
    func testMemberSharesSumToOneHundred() {
        func line(_ value: Int) -> ReviewShareCard.MemberLine {
            ReviewShareCard.MemberLine(id: UUID(), name: "", value: won(value), colorIndex: 0)
        }
        let uneven = [line(620_000_000), line(300_000_000), line(80_000_000)]
        XCTAssertEqual(uneven.map { ReviewShareCard.memberShares(uneven)[$0.id] }, [62, 30, 8])
        let thirds = [line(1), line(1), line(1)]
        XCTAssertEqual(thirds.map { ReviewShareCard.memberShares(thirds)[$0.id] }, [34, 33, 33])
        XCTAssertTrue(ReviewShareCard.memberShares([line(100), line(-10)]).isEmpty)
        XCTAssertTrue(ReviewShareCard.memberShares([line(0), line(0)]).isEmpty)
    }

    /// 회고 그림의 비율 — 기간을 연 금액에 견준다.
    func testRetrospectivePercent() {
        XCTAssertEqual(RetrospectiveCard.percent(won(34_000_000), of: won(1_000_000_000)), "+3.4%")
        XCTAssertEqual(RetrospectiveCard.percent(won(-21_000_000), of: won(1_000_000_000)), "−2.1%")
        XCTAssertNil(RetrospectiveCard.percent(won(34_000_000), of: nil))
        XCTAssertNil(RetrospectiveCard.percent(won(34_000_000), of: won(0)))
    }
}
