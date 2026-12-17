import Core
import CoreData
import Foundation

/// **저절로 남는 되돌리기 지점** (284번 · K18).
///
/// 백업은 손으로 만들어야 있었다 — 만들어 둔 적이 없는 날 잘못 지우면 돌아갈 자리가 없다. iCloud 는 잘못 지운 것도
/// 그대로 옮기므로 백업을 대신하지 못한다. 그래서 **주간 점검을 끝낼 때마다** 전체 백업과 같은 파일을 한 벌
/// 기기 안에 남기고, **되돌리기 직전**에도 한 벌 남긴다(잘못 되돌렸을 때 돌아올 자리).
///
/// - 어디에: 앱의 `Application Support/RestorePoints`. 파일 앱에는 보이지 않는다 — 금액이 든 파일이라 앱 잠금
///   밖에 내놓지 않는다. 꺼내 두려면 `설정 → 내보내기` 의 지점 줄에서 `파일로 꺼내기`.
/// - 얼마나: 점검 지점은 한 주에 하나 · 최근 8주, 되돌리기 직전 지점은 최근 2벌 (`Core.RestorePoints`).
/// - 누구나 남기고, 되돌리기는 관리자만 — 손으로 고른 백업 파일과 같은 규칙이다(40번).
/// - `데이터 전부 지우기` 는 지점도 함께 지운다. 전부 지운다고 했으면 전부다.
@MainActor
enum RestorePointStore {

    struct Point: Identifiable, Hashable {
        let entry: RestorePoints.Entry
        let url: URL
        let bytes: Int
        /// 점검 지점이면 그 주의 기준일, 되돌리기 직전 지점이면 만든 때.
        let date: Date?

        var id: String { entry.name }

        /// `2026.12.19 (토) 주 점검 뒤` · `되돌리기 직전 · 2026.12.19 15:30`
        var title: String {
            guard let date else { return entry.name }
            switch entry.kind {
            case .weekly:
                return "\(DateText.fullWithWeekday(date)) 주 점검 뒤"
            case .beforeRestore:
                let parts = Calendar.app.dateComponents([.hour, .minute], from: date)
                let time = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
                return "되돌리기 직전 · \(DateText.full(date)) \(time)"
            }
        }

        var detail: String {
            ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        }

        /// 꺼낼 때의 파일 이름 — 손으로 만든 백업과 같은 꼴이라 `백업 파일에서 되돌리기` 로 그대로 읽힌다.
        var exportName: String {
            switch entry.kind {
            case .weekly: return "느린부자 되돌리기 지점 \(entry.stamp).json"
            case .beforeRestore: return "느린부자 되돌리기 직전 \(entry.stamp).json"
            }
        }
    }

    /// 마지막으로 지점을 남기다 막힌 까닭. 조용히 남기는 것이라 실패도 조용하다 — 목록 아래에 적는다.
    private(set) static var lastFailure: String?

    /// **지금 보는 것이 체험 자료인가** (288번). 둘이다 — CI 의 인메모리 저장소, 그리고 사용자가
    /// `체험 자료로 둘러보기` 로 들어온 때. 뒤쪽은 `Persistence.mode` 가 진짜 저장소의 값 그대로라
    /// (체험 저장소는 `TrialMode` 가 따로 들고 화면에 갈아 끼운다) 그것만 보면 놓친다 — 빌드 206 ~ 208 이 그랬다.
    static var holdsSampleData: Bool {
        if case .inMemory = Persistence.mode { return true }
        return TrialMode.shared.isActive
    }

    /// 지점을 두는 폴더. 체험 자료일 때는 임시 폴더다 — 체험 자료가 진짜 지점 사이에 섞이지 않게,
    /// 체험 중의 `데이터 전부 지우기` · 되돌리기가 진짜 지점을 지우거나 밀어내지 않게.
    static var folder: URL? { pointsFolder(sampleData: holdsSampleData) }

    nonisolated static func pointsFolder(sampleData: Bool) -> URL? {
        let base: URL? = sampleData
            ? FileManager.default.temporaryDirectory
            : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return base?.appendingPathComponent("RestorePoints", isDirectory: true)
    }

    private static let beforeRestoreFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = .app
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Calendar.app.timeZone
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

    // MARK: - 읽기

    /// 되돌리기 직전 지점(새것부터) 다음에 점검 지점(새것부터). 이름 규칙에 안 맞는 파일은 건너뛴다.
    static func list(in folder: URL? = RestorePointStore.folder) -> [Point] {
        guard let folder,
              let urls = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { return [] }
        var located: [String: URL] = [:]
        var entries: [RestorePoints.Entry] = []
        for url in urls {
            guard let entry = RestorePoints.entry(named: url.lastPathComponent) else { continue }
            entries.append(entry)
            located[entry.name] = url
        }
        func points(_ kind: RestorePoints.Kind) -> [Point] {
            RestorePoints.newestFirst(entries.filter { $0.kind == kind }).compactMap { entry -> Point? in
                guard let url = located[entry.name] else { return nil }
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                return Point(entry: entry, url: url, bytes: size, date: date(of: entry))
            }
        }
        return points(.beforeRestore) + points(.weekly)
    }

    private static func date(of entry: RestorePoints.Entry) -> Date? {
        switch entry.kind {
        case .weekly: return DiaryExport.dayFormatter.date(from: entry.stamp)
        case .beforeRestore: return beforeRestoreFormatter.date(from: entry.stamp)
        }
    }

    /// 지점을 백업 문서로 읽는다. 손으로 고른 파일과 같은 검사를 거친다.
    static func load(_ point: Point) throws -> BackupDocument {
        try BackupDocument.decode(try Data(contentsOf: point.url))
    }

    // MARK: - 남기기

    /// **주간 점검을 끝낸 뒤.** 같은 주의 지점이 있으면 갈아 끼운다. 문서를 만드는 것만 여기서 하고,
    /// 글자로 바꿔 쓰는 일은 뒤에서 한다 — 점검 완료 화면이 멈칫하지 않게.
    static func saveWeekly(week: Date, from context: NSManagedObjectContext, in folder: URL? = RestorePointStore.folder) {
        guard let folder else { return }
        let document = BackupDocument.make(from: context)
        guard hasContent(document) else { return }
        let name = RestorePoints.fileName(kind: .weekly, stamp: DiaryExport.dayFormatter.string(from: week))
        Task.detached(priority: .utility) {
            let failure = write(document, named: name, in: folder)
            await MainActor.run { lastFailure = failure }
        }
    }

    /// **되돌리기 바로 앞.** 되돌리기가 저장소를 비우기 전에 끝나야 하므로 그 자리에서 쓴다.
    @discardableResult
    static func saveBeforeRestore(from context: NSManagedObjectContext, at now: Date = .now,
                                  in folder: URL? = RestorePointStore.folder) -> Bool {
        guard let folder else { return false }
        let document = BackupDocument.make(from: context)
        guard hasContent(document) else { return false }
        let name = RestorePoints.fileName(kind: .beforeRestore, stamp: beforeRestoreFormatter.string(from: now))
        lastFailure = write(document, named: name, in: folder)
        return lastFailure == nil
    }

    /// **가장 최근에 끝낸 점검의 지점이 없으면 지금 남긴다.** 점검을 다른 가족 폰에서 끝냈으면 이 폰은
    /// 지점을 남길 계기가 없다 — 앱이 뜬 뒤 한 번 본다. 이 판으로 올린 첫날의 첫 지점도 여기서 생긴다.
    static func catchUp(from context: NSManagedObjectContext, in folder: URL? = RestorePointStore.folder) {
        let latest = context.all(ReviewSession.self)
            .filter { !$0.isGone && $0.isComplete }
            .map(\.weekAnchor)
            .max()
        guard let latest else { return }
        let stamp = DiaryExport.dayFormatter.string(from: latest)
        let exists = list(in: folder).contains { $0.entry.kind == .weekly && $0.entry.stamp == stamp }
        if !exists { saveWeekly(week: latest, from: context, in: folder) }
    }

    /// 구성원도 주간 기록도 없는 저장소는 남기지 않는다 — 되돌릴 것이 없다.
    private static func hasContent(_ document: BackupDocument) -> Bool {
        !document.members.isEmpty || !document.snapshots.isEmpty
    }

    /// 쓰고 솎아 낸다. 막히면 그 까닭을 돌려준다.
    nonisolated private static func write(_ document: BackupDocument, named name: String, in folder: URL) -> String? {
        do {
            let data = try document.encoded()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent(name),
                           options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            prune(in: folder)
            return nil
        } catch {
            let problem = error as NSError
            return "\(problem.domain) \(problem.code) · \(problem.localizedDescription)"
        }
    }

    /// 한도를 넘은 옛 지점을 지운다 (`RestorePoints.expired`).
    nonisolated private static func prune(in folder: URL) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        let entries = names.compactMap { RestorePoints.entry(named: $0) }
        for entry in RestorePoints.expired(entries) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(entry.name))
        }
    }

    // MARK: - 지우기

    /// `데이터 전부 지우기` 와 함께. 폴더째 지운다.
    static func removeAll(in folder: URL? = RestorePointStore.folder) {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
        lastFailure = nil
    }

    // MARK: - CI

    /// CI 스크린샷이 목록을 찍게 (`-seedRestorePoints`) — 체험 자료의 마지막 두 점검 주와 되돌리기 직전 한 벌.
    /// 화면이 뜨기 전에 있어야 하므로 그 자리에서 쓴다.
    static func seedForScreenshots(from context: NSManagedObjectContext) {
        guard let folder else { return }
        removeAll(in: folder)
        let document = BackupDocument.make(from: context)
        let weeks = context.all(ReviewSession.self)
            .filter { !$0.isGone && $0.isComplete }
            .map(\.weekAnchor)
            .sorted()
            .suffix(2)
        for week in weeks {
            let name = RestorePoints.fileName(kind: .weekly, stamp: DiaryExport.dayFormatter.string(from: week))
            _ = write(document, named: name, in: folder)
        }
        if let last = weeks.last {
            let name = RestorePoints.fileName(kind: .beforeRestore, stamp: beforeRestoreFormatter.string(from: last))
            _ = write(document, named: name, in: folder)
        }
    }
}
