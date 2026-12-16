import Core
import CoreData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 내보내기 — 1페이지 이미지와 CSV 백업.
///
/// CSV 는 **백업**이다. 가져오기는 만들지 않았지만(사용자가 직접 넣기로 했다)
/// 내보내기는 다르다. iCloud 가 꺼져 있거나 계정에 문제가 생겼을 때
/// 기록을 꺼낼 길이 하나도 없으면 몇 달치가 통째로 날아간다.
struct ExportView: View {
    @Fetched(sort: \Snapshot.weekAnchor) private var snapshots: [Snapshot]
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @Fetched private var holdings: [Holding]
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched(sort: \CashEvent.date) private var cashEvents: [CashEvent]
    @Fetched(sort: \IncomeStream.sortIndex) private var incomes: [IncomeStream]
    @Fetched(sort: \Principle.order) private var principles: [Principle]
    @Fetched(sort: \TodoItem.sortIndex) private var todos: [TodoItem]
    /// 목 · 실 · 감 (212번). 일기는 이 사람의 것이라 가족 공유와 상관없이 내보낸다.
    @Fetched(sort: \DiaryEntry.day) private var diaryEntries: [DiaryEntry]

    @Environment(\.managedObjectContext) private var context
    /// **되돌리기는 관리자만이다.** iCloud 는 삭제까지 퍼뜨리므로, 참가자가
    /// 자기 기기에서 되돌리면 관리자의 기록까지 갈아 끼운다 (40번).
    @Environment(\.canManageHousehold) private var canManageHousehold

    @State private var isRendering = false
    @State private var rendered: PDFFile?
    @State private var backup: JSONFile?

    /// 되돌리기 (docs/08-feedback.md 40번).
    @State private var isPickingBackup = false
    @State private var pending: BackupDocument?
    @State private var restoreProblem: String?
    /// 되돌리기가 저장에서 막혀 되돌리기 전으로 돌아갔다 (192번 B).
    @State private var restoreFailed = false
    /// 전체 백업을 만들지 못한 까닭 (5-5). 예전에는 빈 파일이 조용히 나갔다.
    @State private var backupProblem: String?
    /// 저절로 남긴 되돌리기 지점 (284번 · K18). 화면이 뜰 때와 되돌린 뒤에 다시 읽는다.
    @State private var points: [RestorePointStore.Point] = []

    /// 백업 각주 (152번 1-7). "사본이 이 아이폰 하나뿐" 은 iCloud 가 붙어
    /// 있으면 **틀린 말**이다. 그렇다고 iCloud 가 백업을 대신하지도 않는다 —
    /// 잘못 지운 것은 iCloud 로도 그대로 퍼진다. 저장 방식에 따라 다르게 적는다.
    private var backupFootnote: String {
        let common = "구성원 · 계좌 · 종목 · 계획 · 목돈 · 연금 · 챙길 것 · 인생 이벤트 · 주간 기록까지 전부 한 파일에 담습니다."
        let tail = "금액은 가리지 않고 그대로 나갑니다 — 백업이니까요."
        switch Persistence.mode {
        case .cloudKit:
            return common + " iCloud 로 기기끼리 맞추고는 있지만, 잘못 지운 것은 iCloud 로도 똑같이 퍼집니다. 앱을 업데이트하기 전이나 크게 손보기 전에 한 번씩 받아 파일 앱이나 메일로 보내 두세요. " + tail
        case .localOnly:
            return common + " 지금 이 기록의 사본은 이 기기 하나뿐입니다 — iCloud 에 붙지 못했습니다. 앱을 지우면 함께 사라지니 오늘 한 번 받아 두세요. " + tail
        case .inMemory:
            return common + " 지금은 체험 자료라 앱을 끄면 사라집니다. " + tail
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            list
                // CI 스크린샷이 아래쪽 구역을 찍게 (284번) — `-exportScrollTo restorePoints`.
                .task {
                    let arguments = ProcessInfo.processInfo.arguments
                    guard let index = arguments.firstIndex(of: "-exportScrollTo"),
                          arguments.indices.contains(index + 1) else { return }
                    try? await Task.sleep(for: .milliseconds(400))
                    proxy.scrollTo(arguments[index + 1], anchor: .top)
                }
        }
    }

    private var list: some View {
        List {
            Section {
                Button {
                    render()
                } label: {
                    Label("1페이지 PDF 만들기", systemImage: "doc.richtext")
                }
                .disabled(isRendering || members.isEmpty)
                // 진행은 아래 띠 (169번). 버튼 안 아이콘은 줄을 밀었다.
                .reportsProgress("PDF 만드는 중", when: isRendering)

                if let rendered {
                    ShareLink(item: rendered, preview: SharePreview(rendered.name)) {
                        Label("공유 · 저장", systemImage: "square.and.arrow.up")
                    }
                }

                // **뽑기 전에 눈으로 본다.** 한 장에 들어가는지는 렌더를 봐야
                // 알 수 있고, 원격 세션에서는 CI 스크린샷이 이 화면을 찍는다.
                NavigationLink(value: SettingsView.Destination.onePagerPreview) {
                    Label("1페이지 미리보기", systemImage: "doc.text.magnifyingglass")
                }
                // 문서의 제목 · 기준 시점 · 맨 밑 한 줄. 최종 출력물의 속성이라
                // 설정 목록이 아니라 여기 산다 (2026-09-12 사용자, 134번).
                NavigationLink(value: SettingsView.Destination.onePagerSettings) {
                    Label("1페이지 문서 설정", systemImage: "text.document")
                }
            } header: {
                Text("1페이지")
            } footer: {
                Text("현재 값으로 A4 한 장을 그립니다. PDF 라 인쇄해도 선명하고 글자를 고를 수 있습니다. 화면이 어두운 모드여도 종이는 흰색으로 나옵니다. 제목 · 기준 시점 · 맨 밑 한 줄은 1페이지 문서 설정에서 고칩니다.")
            }

            Section {
                ShareLink(item: snapshotCSV,
                          preview: SharePreview("주간 기록.csv")) {
                    Label("주간 기록 CSV", systemImage: "tablecells")
                }
                ShareLink(item: holdingsCSV,
                          preview: SharePreview("보유 종목.csv")) {
                    Label("보유 종목 CSV", systemImage: "list.bullet.rectangle")
                }
                if !diaryEntries.isEmpty {
                    ShareLink(item: DiaryExport.csv(diaryEntries),
                              preview: SharePreview("목실감 일기.csv")) {
                        Label("목 · 실 · 감 일기 CSV", systemImage: "book.closed")
                    }
                }
            } header: {
                Text("보기용 백업")
            } footer: {
                Text("스프레드시트(엑셀 · Numbers)로 열어 보는 용도입니다. 주간 기록 · 보유 종목 · 목 · 실 · 감 일기만 담깁니다.")
            }

            Section {
                Button {
                    let document = BackupDocument.make(from: context)
                    do {
                        backup = JSONFile(data: try document.encoded(), name: document.suggestedFileName)
                    } catch {
                        backup = nil
                        backupProblem = "\((error as NSError).domain) \((error as NSError).code) · \(error.localizedDescription)"
                    }
                } label: {
                    Label("전체 백업 만들기", systemImage: "shippingbox")
                }

                if let backup {
                    ShareLink(item: backup, preview: SharePreview(backup.name)) {
                        Label("공유 · 저장", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("전체 백업")
            } footer: {
                // **`LocalizedStringKey` 로 감싼다.** SwiftUI 의 마크다운은
                // 리터럴 문자열에만 걸린다 — 변수를 그냥 넘기면 `**전부**` 가
                // 별표째로 찍힌다 (빌드 82 스크린샷에서 잡았다).
                Text(LocalizedStringKey(backupFootnote))
            }

            // **저절로 남긴 되돌리기 지점** (284번 · K18). 백업을 만들어 둔 적이 없어도 돌아갈 자리가 있게.
            Section {
                if points.isEmpty {
                    Text("아직 없습니다. 주간 점검을 끝내면 그때의 기록이 한 벌 남습니다.")
                        .font(.scaled(12.5))
                        .foregroundStyle(Color.muted)
                } else {
                    ForEach(points) { point in
                        restorePointRow(point)
                    }
                }
            } header: {
                Text("저절로 남긴 되돌리기 지점")
            } footer: {
                Text(restorePointFootnote)
            }
            .id("restorePoints")

            // **되돌리기** (docs/08-feedback.md 40번).
            // 내보내기만 있고 되돌리기가 없었다. iCloud 는 삭제까지 동기화하므로
            // 잘못 지운 것을 되찾을 길이 하나도 없었다.
            if canManageHousehold {
                Section {
                    Button(role: .destructive) {
                        isPickingBackup = true
                    } label: {
                        Label("백업 파일에서 되돌리기", systemImage: "arrow.counterclockwise")
                    }
                } header: {
                    Text("되돌리기")
                } footer: {
                    Text("백업 파일을 골라 이 기기의 기록을 통째로 갈아 끼웁니다. 지금 들어 있는 것은 전부 지워지고, iCloud 로도 그렇게 퍼집니다. 되돌리기 전에 먼저 지금 상태로 백업을 하나 만들어 두세요 — 위의 `전체 백업 만들기` 입니다. 가족 공유 중이면 되돌리는 동안 다른 가족 폰에서는 앱을 닫아 두세요.")
                }
            } else {
                // 참가자 기기에는 되돌리기가 없다 (98번, A7). 있으면 관리자의
                // 기록까지 갈아 끼운다 — iCloud 는 삭제도 퍼뜨린다 (40번).
                Section {
                    Text("되돌리기는 관리자 기기에서만 할 수 있습니다. 참가자 기기에서 되돌리면 관리자의 기록까지 바뀌기 때문입니다. 필요하면 백업 파일을 관리자에게 보내세요.")
                        .font(.scaled(12))
                        .foregroundStyle(Color.muted)
                } header: {
                    Text("되돌리기")
                }
            }
        }
        .fileImporter(isPresented: $isPickingBackup,
                      allowedContentTypes: [.json]) { result in
            load(result)
        }
        .alert("이 백업으로 되돌릴까요?",
               isPresented: Binding(get: { pending != nil },
                                    set: { if !$0 { pending = nil } }),
               presenting: pending) { document in
            Button("되돌리기", role: .destructive) {
                // **되돌리기 직전의 상태를 한 벌 남긴다** (284번 · K18) — 잘못 되돌렸을 때 돌아올 자리.
                // 남기지 못해도 되돌리기는 한다(사람이 고른 일이다) — 못 남긴 까닭은 지점 목록 아래에 적힌다.
                RestorePointStore.saveBeforeRestore(from: context)
                restoreFailed = !BackupDocument.restore(document, into: context)
                pending = nil
                points = RestorePointStore.list()
            }
            Button("그만두기", role: .cancel) { pending = nil }
        } message: { document in
            // 되돌리기는 전부 지우고 다시 넣는다 — 그동안 다른 가족 폰에서 만들던 것은 함께 지워질 수
            // 있다 (199번 A7). 그 폰들에서 앱을 닫아 두라고 여기서 말한다.
            Text(summary(of: document) + "\n\n가족 공유 중이면 되돌리는 동안 다른 가족 폰에서는 앱을 닫아 두세요. 그 사이 다른 폰에서 새로 적은 것은 사라질 수 있습니다.")
        }
        .alert("이 파일은 읽을 수 없습니다",
               isPresented: Binding(get: { restoreProblem != nil },
                                    set: { if !$0 { restoreProblem = nil } }),
               presenting: restoreProblem) { _ in
            Button("확인", role: .cancel) { restoreProblem = nil }
        } message: { problem in
            Text(problem)
        }
        .alert("되돌리지 못했습니다", isPresented: $restoreFailed) {
            Button("확인", role: .cancel) {}
        } message: {
            // 어느 칸에서 막혔는지 (5-5) — 저장 실패 사유에 엔티티 · 칸 이름이 붙어 온다.
            Text("기기에 저장하지 못해 되돌리기 전 상태 그대로 두었습니다. 지워진 것은 없습니다.\n\n이유: \(Autosave.shared.lastFailure ?? "알 수 없음")\n\n설정 → 동기화의 진단 정보를 보내 주세요.")
        }
        .alert("백업을 만들지 못했습니다",
               isPresented: Binding(get: { backupProblem != nil },
                                    set: { if !$0 { backupProblem = nil } }),
               presenting: backupProblem) { _ in
            Button("확인", role: .cancel) { backupProblem = nil }
        } message: { problem in
            Text("빈 파일을 내보내지 않았습니다. 다시 눌러 보고, 같으면 진단 정보와 함께 알려 주세요.\n\n이유: \(problem)")
        }
        .readableWidth()
        .navigationTitle("내보내기")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // CI 스크린샷이 목록을 찍게 — 체험 자료로 지점 셋을 먼저 만든다.
            if ProcessInfo.processInfo.arguments.contains("-seedRestorePoints") {
                RestorePointStore.seedForScreenshots(from: context)
            }
            points = RestorePointStore.list()
        }
    }

    // MARK: - 되돌리기 지점 (284번)

    private var restorePointFootnote: String {
        var text = "주간 점검을 끝낼 때마다 그때의 기록 전부를 이 기기 안에 한 벌 남깁니다. 한 주에 하나씩 최근 \(RestorePoints.weeklyLimit)주치를 두고, 되돌리기 직전의 상태도 \(RestorePoints.beforeRestoreLimit)벌까지 남깁니다. 파일 앱에는 보이지 않고 앱을 지우면 함께 사라집니다 — 오래 둘 것은 줄을 눌러 파일로 꺼내 두세요."
        if !canManageHousehold { text += " 되돌리기는 관리자 기기에서만 할 수 있습니다." }
        if let failure = RestorePointStore.lastFailure { text += "\n\n마지막 지점을 남기지 못했습니다: \(failure)" }
        return text
    }

    /// 지점 한 줄. 누르면 `이 지점으로 되돌리기`(관리자) · `파일로 꺼내기` 가 뜬다.
    private func restorePointRow(_ point: RestorePointStore.Point) -> some View {
        Menu {
            if canManageHousehold {
                Button(role: .destructive) {
                    open(point)
                } label: {
                    Label("이 지점으로 되돌리기", systemImage: "arrow.counterclockwise")
                }
            }
            ShareLink(item: StoredBackupFile(url: point.url, name: point.exportName),
                      preview: SharePreview(point.exportName)) {
                Label("파일로 꺼내기", systemImage: "square.and.arrow.up")
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(point.title)
                        .font(.scaled(14))
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.leading)
                    Text(point.detail)
                        .font(.figure(11.5))
                        .foregroundStyle(Color.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: "ellipsis.circle")
                    .font(.scaled(15))
                    .foregroundStyle(Color.muted)
            }
            .contentShape(Rectangle())
        }
    }

    /// 지점을 읽어 **확인 창까지만** 띄운다 — 손으로 고른 파일과 같은 길이다.
    private func open(_ point: RestorePointStore.Point) {
        do {
            pending = try RestorePointStore.load(point)
        } catch let problem as BackupDocument.ReadError {
            restoreProblem = problem.message
        } catch {
            restoreProblem = "지점 파일을 읽지 못했습니다."
        }
    }

    // MARK: - 되돌리기

    /// 고른 파일을 읽어 **확인 창까지만** 띄운다. 되돌리기는 사람이 한 번 더
    /// 눌러야 일어난다 — 잘못 누르면 몇 달치가 사라지는 일이다.
    private func load(_ result: Result<URL, Error>) {
        guard case let .success(url) = result else {
            restoreProblem = "파일을 열지 못했습니다."
            return
        }
        // 파일 앱에서 고른 파일은 보안 범위 안에 있다. 열쇠를 쥐었다 놓아야 읽힌다.
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else {
            restoreProblem = "파일을 읽지 못했습니다."
            return
        }
        // 못 읽으면 **까닭과 칸** 을 보여 준다 (5-5) — 새 판 백업 · 깨진 칸 · 백업이 아님.
        do {
            pending = try BackupDocument.decode(data)
        } catch let problem as BackupDocument.ReadError {
            restoreProblem = problem.message
        } catch {
            restoreProblem = BackupDocument.ReadError.notBackup.message
        }
    }

    /// 무엇이 들어오는지 세어서 보여준다. "정말 되돌릴까요?" 만으로는
    /// 무엇으로 바뀌는지 알 수 없다.
    private func summary(of document: BackupDocument) -> String {
        let accountCount = document.members.reduce(0) { $0 + $1.accounts.count }
        let holdingCount = document.members.reduce(0) { sum, member in
            sum + member.accounts.reduce(0) { $0 + $1.holdings.count }
        }
        let counts = "구성원 \(document.members.count)명 · 계좌 \(accountCount)개 · 종목 \(holdingCount)개 · 주간 기록 \(document.snapshots.count)주"
        return DateText.full(document.exportedAt) + " 백업\n\n" + counts
            + "\n\n지금 이 기기에 있는 기록은 전부 지워지고 이 파일의 내용으로 바뀝니다. 지금 상태는 되돌리기 직전 지점으로 한 벌 남겨 둡니다."
    }

    // MARK: - 1페이지

    @MainActor
    private func render() {
        isRendering = true
        defer { isRendering = false }

        let plan = Plan.primary(plans)
        // 미리보기와 **같은 함수**로 만든다. 따로 만들면 조용히 어긋난다.
        let page = OnePagerBuilder.make(plan: plan, members: members, holdings: holdings,
                                        cashEvents: cashEvents, incomes: incomes,
                                        principles: principles, todos: todos, snapshots: snapshots)

        // **PDF 로 뽑는다.** 원본이 PDF 였고, 인쇄가 선명하고 글자를 고를 수 있다.
        // `ImageRenderer` 가 CGPDFContext 에 그려 주므로 뷰는 하나로 쓴다.
        let renderer = ImageRenderer(content: page)
        // `CGDataConsumer` 는 `NSMutableData` 로만 받는다.
        let buffer = NSMutableData()
        renderer.render { size, draw in
            guard let consumer = CGDataConsumer(data: buffer) else { return }
            var box = CGRect(origin: .zero, size: size)
            guard let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            context.closePDF()
        }
        let data = buffer as Data
        guard !data.isEmpty else { return }
        rendered = PDFFile(data: data, name: "\(plan?.title ?? "노후자금") 1페이지.pdf")
    }

    // MARK: - CSV

    /// 스프레드시트가 열 때 깨지지 않도록 큰따옴표를 두 번 쓰고 감싼다.
    private func cell(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private var snapshotCSV: CSVFile {
        var lines = ["주차,순자산,투자자산,부채"]
        // 기계가 읽는 날짜라 기기 달력 · 지역과 상관없이 같은 모양 (194번 D2).
        // 불기 기기에서 `2569-10-03` 이 나오던 자리다.
        let formatter = DiaryExport.dayFormatter
        for snapshot in snapshots {
            lines.append([
                formatter.string(from: snapshot.weekAnchor),
                "\(snapshot.netWorthMinor)",
                "\(snapshot.investableMinor)",
                "\(snapshot.liabilitiesMinor)"
            ].joined(separator: ","))
        }
        return CSVFile(text: lines.joined(separator: "\n"), name: "주간 기록.csv")
    }

    private var holdingsCSV: CSVFile {
        var lines = ["구성원,계좌,종목,자산군,상장국가,평가액,입력주기,투자국가"]
        for member in members {
            for account in member.sortedAccounts {
                for holding in account.sortedHoldings {
                    lines.append([
                        cell(member.name), cell(account.name), cell(holding.name),
                        cell(holding.assetClass.label), cell(holding.listingCountryCode),
                        "\(holding.valueMinor)", cell(holding.cadence.label),
                        // 투자 국가는 맨 끝에 (273번) — 앞 열 순서로 읽는 표를 깨지 않게.
                        cell(holding.investmentCountry)
                    ].joined(separator: ","))
                }
            }
        }
        return CSVFile(text: lines.joined(separator: "\n"), name: "보유 종목.csv")
    }
}

/// **공유는 파일로 한다** (212번, 빌드 137 기기 · 11-01 사용자: *"메시지로 보내기는 잘 되는데 파일로 저장하면
/// 로딩 중 상황이 발생"*).
///
/// 예전에는 CSV · PDF · 백업을 모두 `DataRepresentation`(데이터 덩어리)으로 넘겼다. 메시지처럼 내용을 받아
/// 붙이는 곳은 그걸로 되지만, `파일에 저장` 은 **이름 붙은 파일**을 기다리다 `로드 중` 에서 멈췄다 — CSV 에서
/// 드러났고, 같은 꼴인 1페이지 PDF 와 전체 백업도 같은 위험이었다. 백업은 "파일 앱에 보관해 두세요" 가
/// 안내라 막히면 안 되는 길이다.
///
/// 그래서 **임시 폴더에 실제 파일을 쓰고 그 주소를 건넨다**(`FileRepresentation` — 문서 파일의 정석).
/// 내보낼 때마다 새 폴더를 써서 같은 이름이 겹쳐도 앞의 것을 덮지 않는다. 임시 폴더는 시스템이 치운다.
/// 글로 받는 곳(메시지 본문 · 메모)을 위한 길은 CSV 에만 따로 둔다 — PDF · 백업은 파일 말고는 뜻이 없다.
enum ExportFile {
    static func write(_ data: Data, named name: String) throws -> SentTransferredFile {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return SentTransferredFile(url)
    }
}

/// `ShareLink` 에 넘길 CSV. 엑셀이 한글을 깨지 않도록 BOM 을 붙인다.
///
/// 길이 둘이다 — **먼저 파일**(`파일에 저장` · 엑셀 · 메일 첨부가 `.csv` 로 받는다), **그다음 글**(파일을 못 받는
/// 곳이 내용을 글로 붙인다). 순서가 우선순위다: 공유 창은 받는 쪽이 다룰 수 있는 첫 길을 고른다.
struct CSVFile: Transferable {
    let text: String
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            // BOM 없이 보내면 엑셀이 한글을 깨서 연다. 실제로 흔한 실패다.
            try ExportFile.write(Data([0xEF, 0xBB, 0xBF]) + Data(file.text.utf8), named: file.name)
        }
        .suggestedFileName { $0.name }
        ProxyRepresentation(exporting: { $0.text })
    }
}

/// 1페이지 PDF. 이미지가 아니라 PDF 인 이유는 인쇄가 선명하고 글자를
/// 고를 수 있기 때문이다 (docs/08-feedback.md 10번). 파일로 넘긴다 (212번 — 위 `ExportFile`).
struct PDFFile: Transferable {
    let data: Data
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { try ExportFile.write($0.data, named: $0.name) }
            .suggestedFileName { $0.name }
    }
}

/// 기기 안에 남긴 되돌리기 지점을 꺼낸다 (284번 · K18). 고를 때 읽어 이름 붙은 파일로 건넨다 — 목록을 그릴 때
/// 지점 열 벌을 전부 읽지 않게.
struct StoredBackupFile: Transferable {
    let url: URL
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { try ExportFile.write(Data(contentsOf: $0.url), named: $0.name) }
            .suggestedFileName { $0.name }
    }
}

/// 전체 백업 파일. 되살리는 기능은 없지만, **꺼내 둘 수는 있어야 한다.**
/// 파일로 넘긴다 (212번) — `파일에 저장` 이 막히면 백업을 보관할 길이 없다.
struct JSONFile: Transferable {
    let data: Data
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { try ExportFile.write($0.data, named: $0.name) }
            .suggestedFileName { $0.name }
    }
}
