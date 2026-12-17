import Core
import CoreData
import Observation
import PhotosUI
import SwiftUI
import UIKit

/// 주간 점검 — 이 앱의 심장.
///
/// 스프레드시트에서 한 주를 한 행씩 채우던 감각을 그대로 옮긴다.
/// 전 종목을 목록으로 늘어놓고 위에서 아래로 훑으며 적는다. 어디까지 했는지,
/// 앞뒤 값이 어떤지가 항상 보인다.
///
/// 목표는 자산 24건을 3분 안에 끝내는 것이다 (ADR-0005).
struct WeeklyReviewView: View {
    // 금액 가리기는 UserDefaults 를 직접 읽는다. 여기서 @AppStorage 로 한 번
    // 더 붙잡아야 토글한 순간 이 화면이 다시 그려진다.
    @AppStorage(AmountPrivacy.key) private var hideAmounts = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context

    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @Environment(\.self) private var environment

    /// **적을 수 있는 구성원만 큐에 넣는다.** `editor` 는 본인 것만이다
    /// (docs/09 4단계). 총액·구성원별 분해는 `members` 전체로 낸다 — 남의
    /// 값은 못 고쳐도 가족 총액에는 들어가야 한다.
    private var editableMembers: [Member] { members.filter { environment.mayEdit($0) } }
    @Fetched private var sessions: [ReviewSession]
    @Fetched(sort: \Snapshot.weekAnchor) private var snapshots: [Snapshot]
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    // 진단 이력(A9)에 쓴다 — 점검을 끝내는 순간의 판정을 남긴다.
    @Fetched private var accounts: [Account]
    @Fetched(sort: \CashEvent.date) private var cashEvents: [CashEvent]
    @Fetched(sort: \IncomeStream.sortIndex) private var incomes: [IncomeStream]

    @FocusState private var focusedID: UUID?
    /// **커서가 떠난 줄** (144-C, 빌드 77 에서 고침). 처음에는 커서가 **닿은** 줄을
    /// 넣었는데, 열 때 커서가 저절로 앉는 줄까지 "다녀간 줄" 이 되어 다시 열면
    /// 그 줄을 건너뛰었다. 이제 떠날 때 넣는다 — `다음`·`변동 없음`·다른 줄 탭·
    /// 완료 전부 "떠남" 이다. 화면의 진행은 지금 줄까지 센다(`shownVisited`).
    @State private var visited: Set<UUID> = []
    @State private var completed: ReviewSession?
    /// **열고 닫을 때까지의 장부** — 열 때 정한 큐 · 열 때 값 · 이 기기가 쓴 값 (199번 A1 후속).
    /// 화면의 `@State` 에 두었더니 빌드 127 에서 `나중에` 가 아무것도 되돌리지 않았다(사용자). 화면이
    /// 점검 도중 다시 만들어지면 `@State` 가 처음으로 돌아가고, 다시 뜨면서 "열 때 값" 을 **고친 값으로**
    /// 새로 잡는다 — 그러면 되돌릴 것이 없다. 장부는 화면 밖(`AppRoute`)에 두고 창이 닫힐 때만 비운다.
    private var ledger: ReviewLedger { AppRoute.shared.reviewLedger }
    /// 확인 창이 닫힌 뒤 특정 줄로 스크롤하고 포커스를 주기 위해 붙잡아 둔다 (112번).
    @State private var scrollProxy: ScrollViewProxy?
    /// 크게 바뀐 항목을 한 번 확인받는 중 (B2).
    @State private var isConfirmingLargeChanges = false
    /// `나중에` 를 눌렀는데 적은 것이 있어 되묻는 중 (199번 C1).
    @State private var isConfirmingLater = false
    /// `남은 n건 모두 변동 없음` 을 눌러 되묻는 중 (219번 A).
    @State private var isConfirmingRest = false
    /// 누른 순간의 남은 수와 커서 자리 — 확인 창이 뜨면 키보드가 내려가 커서가 빠지므로 그 전에 잡아 둔다.
    @State private var restCount = 0
    @State private var restReturnID: UUID?

    /// **활성 행에 친 글자** (144-A). 활성 행의 입력칸은 비어 있고 지난 값은 회색
    /// 자리표시로만 보인다 — 여덟 자리를 지우고 치는 수고를 없앤다. 어느 줄의
    /// 글자인지 `id` 로 못 박는다: 포커스가 옮겨 가는 순간 새 줄의 세터가 한 번
    /// 불리는데, 그때 앞 줄의 글자가 딸려 들어가면 안 된다.
    private struct Draft { var id: UUID; var text: String }
    @State private var draft: Draft?
    /// 한도까지만 올렸다고 알리는 띠 (159번). 아무 일도 안 일어난 것처럼
    /// 보이면 고장과 구별되지 않는다.
    @State private var limitNote = false
    /// 포커스를 받은 순간의 값. 자리표시로 보이고, 친 것을 다 지우면 이리로 돌아간다.
    @State private var focusOriginal = 0

    /// **캡처로 채우기** (222번) — 고른 그림 · 읽는 중 · 확인 시트에 건넬 읽은 결과.
    @State private var capturePicks: [PhotosPickerItem] = []
    @State private var isReadingCaptures = false
    @State private var captureDraft: CaptureFillDraft?
    /// 캡처로 채울 수 있는 계좌 — 이 기기에서 적을 수 있는 구성원의 것.
    private var fillableAccounts: [Account] { editableMembers.flatMap(\.sortedAccounts) }

    /// **점검 안에서 종목 추가** (282번 · K5) — 계좌 고르는 줄이 펼쳐졌나 · 폼에 올린 새 종목.
    /// 넣고 있는 종목 자체는 장부(`ledger.adding`)가 쥔다 — 시트가 내려간 뒤(`onDismiss`)에는 이 칸이 이미 비어 있다.
    @State private var isChoosingAccount = false
    @State private var addingHolding: Holding?
    /// 새 종목을 넣을 수 있는 계좌 — 이 기기에서 적을 수 있는 구성원의, 보관하지 않은 계좌.
    private var addableAccounts: [Account] { fillableAccounts.filter { !$0.isGone && !$0.isArchived } }

    /// **이번 주에 커서가 다녀간 줄** 을 기기에 남긴다 (144-C, 빌드 76 에서 고침).
    /// 처음에는 `lastEnteredAt` 으로 "적은 줄" 을 가렸는데, 점검을 끝내는 순간
    /// 큐 전체에 시각이 찍히므로(변동 없음도 기록이다) 다시 열면 늘 맨 위였다.
    /// 사용자가 뜻한 "안 적은 줄" 은 **아직 손이 안 간 줄**이라, 커서가 간 줄만
    /// 따로 센다. 자료가 아니라 이 기기의 편의라 UserDefaults 면 된다.
    private enum VisitedStore {
        static let weekKey = "review.visited.week"
        static let idsKey = "review.visited.ids"

        static func load(anchor: Date) -> Set<UUID> {
            let defaults = UserDefaults.standard
            guard defaults.double(forKey: weekKey) == anchor.timeIntervalSince1970 else { return [] }
            return Set((defaults.stringArray(forKey: idsKey) ?? []).compactMap(UUID.init(uuidString:)))
        }

        static func save(_ ids: Set<UUID>, anchor: Date) {
            let defaults = UserDefaults.standard
            defaults.set(anchor.timeIntervalSince1970, forKey: weekKey)
            defaults.set(ids.map(\.uuidString).sorted(), forKey: idsKey)
        }
    }

    /// **"월 1회로 바꿀까요?" 를 `그대로 두기` 한 종목** (237번) — 이 기기에서는 다시 묻지 않는다.
    /// 자료가 아니라 이 기기의 편의라 UserDefaults 면 된다(`VisitedStore` 와 같은 까닭).
    private enum MonthlyHintStore {
        static let key = "review.monthlyHint.dismissed"
        static var dismissed: Set<UUID> {
            Set((UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:)))
        }
        static func dismiss(_ id: UUID) {
            UserDefaults.standard.set(dismissed.union([id]).map(\.uuidString).sorted(), forKey: key)
        }
    }

    /// 지금 줄이 "월 1회로 바꿀까요?" 를 물을 종목이면 그 id (237번). 커서가 옮겨 올 때 한 번 잰다.
    @State private var monthlyHintID: UUID?
    /// 이 점검에서 `월 1회로` 를 누른 종목 — 바꿨다는 한 줄을 남긴다.
    @State private var madeMonthly: Set<UUID> = []

    /// `고정` 은 큐에서 빼고, `월 1회` 는 그 달에 이미 적었으면 뺀다 (92번).
    /// 열린 뒤에는 열 때 정한 큐를 지킨다 (105번).
    private func queue(for member: Member) -> [Holding] {
        member.sortedAccounts.flatMap { account in
            account.sortedHoldings.filter { isQueued($0) }
        }
    }

    private func isQueued(_ holding: Holding) -> Bool {
        if let queuedIDs = ledger.queuedIDs { return queuedIDs.contains(holding.id) }
        return holding.isDue()
    }

    private var queue: [Holding] { editableMembers.flatMap { queue(for: $0) } }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        ForEach(editableMembers) { member in
                            let rows = queue(for: member)
                            if !rows.isEmpty {
                                Section {
                                    // 계좌마다 소제목을 단다. 증권사 앱을 옮겨가며 적으므로
                                    // 지금 어느 계좌를 보고 있는지가 보여야 한다.
                                    ForEach(member.sortedAccounts) { account in
                                        let items = account.sortedHoldings.filter { isQueued($0) }
                                        if !items.isEmpty {
                                            accountLabel(account, items: items)
                                            ForEach(items) { holding in
                                                row(holding).id(holding.id)
                                            }
                                        }
                                    }
                                } header: {
                                    memberHeader(member, count: rows.count)
                                }
                            }
                        }
                        footer
                    }
                }
                .onAppear { scrollProxy = proxy }
                .onChange(of: focusedID) { oldValue, newValue in
                    // 줄이 바뀌면 친 글자는 버리고 그 줄의 값을 자리표시로 (144-A).
                    draft = nil
                    focusOriginal = newValue.flatMap { id in queue.first { $0.id == id } }?.valueMinor ?? 0
                    // 사람이 직접 다른 줄을 누르면 그 줄은 다시 받는다.
                    if let newValue { ledger.blocked.remove(newValue) }
                    // 떠난 줄이 "다녀간 줄" 이다 (144-C).
                    if let oldValue {
                        visited.insert(oldValue)
                        VisitedStore.save(visited, anchor: ReviewWeek.anchor(for: .now))
                    }
                    monthlyHintID = newValue.flatMap { monthlyHintTarget($0) }
                    guard let newValue else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
            }
            .background(Color.canvas)
            .safeAreaInset(edge: .top, spacing: 0) {
                progressBar
                    // **`남은 n건 모두 변동 없음` 의 확인 창은 늘 있는 진행 막대에 단다** (빌드 143 사용자:
                    // "해당 항목만 변동 없음으로 넘어가고 … 다시 들어가면 개수만 줄어든다"). 처음에는 단추에
                    // 달았는데, 창이 뜨며 키보드가 내려가 커서가 빠지면(`focusedID == nil`) 입력 띠가 통째로
                    // 사라지고 창도 함께 닫혔다 — 커서가 있던 줄만 "다녀간 줄" 이 되고 끝내기는 안 불렸다.
                    // 화면의 "크게 바뀐 항목" 창과는 다른 갈래라 둘이 엉키지 않는다(빌드 127).
                    .confirmationDialog("남은 \(restCount)건을 변동 없음으로 두고 점검을 끝낼까요?",
                                        isPresented: $isConfirmingRest, titleVisibility: .visible) {
                        Button("변동 없음으로 끝내기") { finishRest() }
                        // 이름 있는 단추로 늘 보이게 (빌드 127 — `.cancel` 은 iOS 가 감춘다).
                        Button("계속 적기") { focus(restReturnID) }
                    } message: {
                        Text("아직 안 본 항목은 지난 값 그대로 기록됩니다. 지금까지 적은 값은 그대로 남습니다.")
                    }
            }
            // 넓은 화면에서 라벨과 값이 양 끝으로 벌어지지 않게 (161번).
            .readableWidth(background: .canvas)
            .navigationTitle("주간 점검")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // **캡처로 채우기** (222번) — 증권사 보유 화면 캡처를 여러 장 골라 값을 미리 채운다. 사진 보관함 권한을
                // 묻지 않는 시스템 선택 창, 읽기는 기기 안(`CaptureReader`). 적을 종목이 없으면 감춘다.
                if !hasNoHoldings {
                    ToolbarItem(placement: .topBarLeading) {
                        // 제목은 글자로 건넨다 — 꼬리 닫힘(label)은 Sendable 이라 화면 상태를 읽으면 Swift 6 이 경고한다.
                        PhotosPicker(isReadingCaptures ? "읽는 중…" : "캡처로 채우기", selection: $capturePicks,
                                     maxSelectionCount: 20, selectionBehavior: .ordered, matching: .images)
                            .disabled(isReadingCaptures)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // **취소다** (103번). 치는 대로 저장되므로 열 때 값으로 되돌린다.
                    Button("나중에") { requestLater() }
                        .foregroundStyle(Color.muted)
                        // **적은 것이 있으면 한 번 묻는다** (199번 C1). `나중에` 는 103번에서 정한 대로 "취소" 다 —
                        // 열 때 값으로 돌아간다. 확인 창은 **이 단추에** 단다 — 화면에는 이미 "크게 바뀐 항목"
                        // 확인 창이 달려 있어, 같은 사슬에 하나 더 걸면 하나만 뜨는 일이 있다(빌드 127 에서 안 떴다).
                        .confirmationDialog(laterTitle, isPresented: $isConfirmingLater, titleVisibility: .visible) {
                            Button("되돌리고 나가기", role: .destructive) { leave() }
                            // 역할을 `.cancel` 로 두면 iOS 가 단추를 감추고 바깥 누르기로만 닫는다(빌드 127 에서
                            // "계속 적기 단추가 없다", 사용자). 이름 있는 단추로 늘 보이게 한다.
                            Button("계속 적기") {}
                        } message: {
                            Text("치는 대로 저장돼 있지만, 나가면 이 화면을 열 때 값으로 돌아갑니다. 지금 값으로 남기려면 끝까지 가서 `완료` 를 누르세요.")
                        }
                }
            }
            // **도구막대는 키보드 툴바가 아니라 화면 안의 띠다** (144 빌드 76). SwiftUI 의
            // `placement: .keyboard` 툴바는 늦게 만드는 목록에서 포커스가 줄 사이를
            // 오갈 때 붙었다 떨어졌다 했다 — `만`·`억`·`변동 없음` 이 보였다 안 보였다.
            // 아래 안전 영역에 두면 키보드가 올라온 만큼 위로 밀려 늘 키보드 바로 위에 있다.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if focusedID != nil { accessoryBar }
            }
            .onChange(of: capturePicks) { _, items in
                guard !items.isEmpty else { return }
                Task { await readCaptures(items) }
            }
            .reportsProgress("캡처 읽는 중", when: isReadingCaptures)
            .sheet(item: $captureDraft) { fill in
                CaptureFillSheet(draft: fill, accounts: fillableAccounts, queued: ledger.queuedIDs ?? [],
                                 onApply: applyCapture)
            }
            // **점검 안에서 종목 추가** (282번 · K5) — 자산 탭과 같은 폼이다. 내려간 뒤 살아남은 종목을 목록에 들인다.
            .sheet(item: $addingHolding, onDismiss: { adoptAdded() }) { holding in
                HoldingEditView(holding: holding, isNew: true).saveFailureBand()
            }
            .onAppear {
                if Self.isCaptureDemo { showCaptureDemo() }
                if Self.isAddDemo { showAddDemo() }
                // 화면이 다시 만들어져 종목 폼이 내려갔으면(12 §10) 넣던 종목을 놓치지 않는다 (282번 · K5).
                if ledger.queuedIDs != nil, addingHolding == nil, ledger.adding != nil { adoptAdded() }
                if ledger.queuedIDs == nil {
                    var ids = Set(queue.map(\.id))
                    // 자산 탭에서 `이번 주 점검에서 고치기` 로 들어왔다 (145번). 그 줄이
                    // 월 1회라 이미 빠졌어도 큐에 넣는다 — 내 구성원의 것일 때만.
                    let wanted = AppRoute.shared.reviewFocusID
                    AppRoute.shared.reviewFocusID = nil
                    if let wanted, editableMembers.flatMap(\.sortedAccounts).flatMap(\.sortedHoldings)
                        .contains(where: { $0.id == wanted }) {
                        ids.insert(wanted)
                    }
                    ledger.queuedIDs = ids
                    ledger.isClosing = false
                    let items = queue
                    for holding in items {
                        ledger.originals[holding.id] = (holding.valueMinor, holding.lastEnteredValueMinor, holding.lastEnteredAt)
                    }
                    // **이번 주 커서가 다녀간 줄은 지난 것으로 센다** (144-C). 같은 주에
                    // 다시 열면(90번) 진행 바가 거기서부터 차 있고, 커서는 아직 손이
                    // 안 간 첫 줄로 간다. 다 다녀갔으면 맨 위 — 다시 보는 자리다.
                    visited = VisitedStore.load(anchor: ReviewWeek.anchor(for: .now)).intersection(ids)
                    ledger.visitedAtOpen = visited
                    let target = (wanted.flatMap { ids.contains($0) ? $0 : nil })
                        ?? items.first { !visited.contains($0.id) }?.id
                        ?? items.first?.id
                    if target == items.first?.id {
                        focusedID = target
                    } else {
                        // 아래쪽 줄은 아직 안 만들어져 있어 바로 포커스를 못 받는다 (107번).
                        // 스크롤해 만든 뒤에 준다 — 이것이 "가끔 커서가 안 오던" 이유다.
                        focus(target)
                    }
                }
            }
            // **완료 화면은 같은 창 안에서 밀어 넣는다** (144-B). 예전에는 점검 화면
            // 위에 한 번 더 덮어서, 닫기를 누르면 둘이 차례로 내려갔다. 이제 닫기
            // 한 번에 이 창(점검)이 통째로 내려간다 — 현황판으로 (103번).
            .navigationDestination(item: $completed) { session in
                ReviewCompleteView(session: session, onClose: { dismiss() })
            }
            // **오타를 한 번 되묻는다** (docs/08-feedback.md 81번, B2). 지난주보다
            // 30% 넘게 움직인 항목이 있으면 저장 전에 이름을 들어 보여 준다.
            // 막지는 않는다 — 진짜로 그렇게 움직였을 수 있다.
            .confirmationDialog(largeChangeTitle, isPresented: $isConfirmingLargeChanges,
                                titleVisibility: .visible) {
                Button("그대로 저장") { finish() }
                Button("되돌리기") { revertSuspicious() }
                Button("다시 보기") {
                    focus(suspiciousHoldings.first?.id)
                }
            } message: {
                Text(largeChangeMessage)
            }
        }
    }

    // MARK: - 크게 바뀐 항목 (B2)

    /// 지난주 대비 30% 넘게, 그리고 10만원 넘게 움직인 것. 작은 종목의 자연스러운
    /// 출렁임까지 붙잡지 않으려고 금액 바닥을 둔다.
    private func isLargeChange(_ holding: Holding) -> Bool {
        let last = holding.lastEnteredValueMinor
        guard last != 0 else { return false }
        let delta = abs(holding.valueMinor - last)
        return delta >= 100_000 && Decimal(delta) / Decimal(abs(last)) >= Decimal(string: "0.3")!
    }

    /// **이 기기가 적은 줄만** 묻는다 (199번 A1). 다른 식구가 제 폰에서 적은 큰 변화는 그 폰이 묻는다 —
    /// 여기서 `되돌리기` 를 누르면 남의 진짜 값을 지웠다.
    private var suspiciousHoldings: [Holding] { queue.filter { isMine($0) && isLargeChange($0) } }

    private var largeChangeTitle: String {
        "크게 바뀐 항목 \(suspiciousHoldings.count)건 — 맞나요?"
    }

    private var largeChangeMessage: String {
        let names = suspiciousHoldings.prefix(3).map { holding -> String in
            let name = holding.name.isEmpty ? "이름 없음" : holding.name
            return "\(name) \(deltaText(holding))"
        }
        let more = suspiciousHoldings.count > 3 ? " 외 \(suspiciousHoldings.count - 3)건" : ""
        return names.joined(separator: "\n") + more + "\n지난주보다 30% 넘게 움직였습니다. 0 을 하나 더 쳤는지 한 번만 보세요."
    }

    /// 크게 바뀐 항목을 지난주 값으로 되돌리고 그 첫 줄로 간다 (103번).
    private func revertSuspicious() {
        let items = suspiciousHoldings
        // 커서가 있던 줄이 친 글자로 다시 써 넣지 않게 — `leave()` 와 같은 까닭 (빌드 127 체크리스트 2).
        draft = nil
        for holding in items {
            write(holding, holding.lastEnteredValueMinor)
            ledger.blocked.insert(holding.id)
        }
        focus(items.first?.id)
    }

    /// **확인 창이 닫힌 뒤에 준다** (107번). 창이 내려가는 중에 포커스를 주면
    /// 창이 가져가 버려 커서가 안 옮겨졌다.
    private func focus(_ id: UUID?) {
        guard let id else { return }
        Task { @MainActor in
            // 1) 창이 내려갈 때까지, 2) 그 줄이 화면에 오도록 스크롤(늦게 만드는
            // 목록이라 화면 밖 줄은 아직 없어서 포커스를 못 받는다), 3) 그 뒤 포커스.
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.easeOut(duration: 0.2)) { scrollProxy?.scrollTo(id, anchor: .center) }
            try? await Task.sleep(for: .milliseconds(400))
            ledger.blocked.remove(id)
            focusedID = id
        }
    }

    /// 열 때 값으로 되돌린다 — `나중에` (103번). 방문 기록도 열 때 것으로.
    /// **이 기기가 적은 줄만** (199번 A1) — 다른 식구가 그사이 적은 값은 둔다.
    private func revertAll() {
        VisitedStore.save(ledger.visitedAtOpen, anchor: ReviewWeek.anchor(for: .now))
        for holding in queue where isMine(holding) {
            guard let original = ledger.originals[holding.id] else { continue }
            holding.valueMinor = original.value
            holding.lastEnteredValueMinor = original.baseline
            holding.lastEnteredAt = original.at
        }
    }

    /// 되돌리고 닫는다. **커서가 있는 줄의 글자를 먼저 버린다** — 빌드 127 에서 `되돌리고 나가기` 를 눌러도
    /// 고친 값이 남았다(사용자). 되돌린 뒤 창이 닫히며 커서가 떠날 때, 그 줄의 입력칸이 들고 있던 글자로
    /// 세터를 한 번 더 불러 친 값을 다시 써 넣었다. 닫는 동안은 세터가 아무것도 안 받는다(`isClosing`).
    private func leave() {
        ledger.isClosing = true
        draft = nil
        revertAll()
        dismiss()
    }

    /// 이 기기가 적은 값이 아직 그대로인가 (199번 A1).
    private func isMine(_ holding: Holding) -> Bool { ledger.written[holding.id] == holding.valueMinor }

    /// 점검 화면에서 값을 쓰는 **유일한 문** (199번 A1) — 무엇을 썼는지 남겨야 `나중에` 가 제 것만 되돌린다.
    private func write(_ holding: Holding, _ value: Int) {
        // 이번 주 처음 손대는 순간 직전 값을 기준값으로 (91번). 이미 옮겼으면 아무 일도 안 한다.
        holding.rollBaselineIfNewWeek()
        holding.valueMinor = value
        ledger.written[holding.id] = value
    }

    /// 열 때와 달라진, 이 기기가 적은 줄 수.
    private var changedByMe: Int {
        queue.filter { holding in
            isMine(holding) && ledger.originals[holding.id]?.value != holding.valueMinor
        }.count
    }

    private var laterTitle: String { "적은 \(changedByMe)건을 되돌리고 나갈까요?" }

    /// `나중에` — 적은 것이 없으면 바로 나가고, 있으면 묻는다 (199번 C1).
    private func requestLater() {
        if changedByMe == 0 {
            leave()
        } else {
            isConfirmingLater = true
        }
    }

    /// 완료 버튼이 부르는 곳. 크게 바뀐 것이 있으면 되묻고, 없으면 바로 끝낸다.
    private func requestFinish() {
        if suspiciousHoldings.isEmpty {
            finish()
        } else {
            focusedID = nil
            isConfirmingLargeChanges = true
        }
    }

    // MARK: - 캡처로 채우기 (222번)

    /// 고른 그림을 차례로 읽어 계좌별로 묶고 확인 시트를 연다. 그림은 읽고 나면 버린다 — 고른 표지도 비운다.
    private func readCaptures(_ items: [PhotosPickerItem]) async {
        isReadingCaptures = true
        // 장마다 **글자 줄**을 모은다 — 한 계좌가 여러 장이면 줄을 이어 붙여 한 번에 다시 읽는다(226번, `CaptureBatch.group`)
        var pages: [[CaptureParser.Line]] = []
        var numbers: [Int] = []
        var failed = 0
        for (offset, item) in items.enumerated() {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { failed += 1; continue }
                let lines = try await CaptureReader.recognize(data)
                pages.append(lines)
                numbers.append(offset)
            } catch {
                failed += 1
            }
        }
        capturePicks = []
        isReadingCaptures = false
        guard !pages.isEmpty || failed > 0 else { return }
        let infos = fillableAccounts.map(\.captureInfo)
        let groups = CaptureBatch.group(pages, accounts: infos).map { group in
            CaptureFillGroup(pages: group.pages.map { numbers[$0] }, result: group.result,
                             accountID: CaptureBatch.suggestAccount(for: group.result, among: infos))
        }
        captureDraft = CaptureFillDraft(groups: groups, failed: failed)
    }

    /// **점검에 채운다** — 값은 `write` 로(`나중에` 가 되돌린다), 고른 계좌 · 짝은 모델에 기억한다(가족 공유).
    /// 검산이 맞은 계좌의 줄은 다녀간 줄로 세고, 총액이 없거나 `그래도 채우기` 로 채운 줄은 커서가 들르게 둔다.
    private func applyCapture(_ fill: CaptureFillDraft) {
        let queued = ledger.queuedIDs ?? []
        let allAccounts = members.flatMap(\.sortedAccounts)
        // 커서 줄이 친 글자로 다시 써 넣지 않게 — `revertSuspicious` 와 같은 까닭.
        draft = nil
        var created = 0
        for group in fill.groups {
            guard let account = fillableAccounts.first(where: { $0.id == group.accountID }) else { continue }
            // 계좌 표시를 기억한다 — 같은 표시가 다른 계좌에 있었으면 그쪽은 지운다(사람이 바꿔 고름).
            let key = CaptureBatch.accountKey(group.result.accountLine)
            if !key.isEmpty, account.captureKey != key {
                for other in allAccounts where other.id != account.id && other.captureKey == key { other.captureKey = "" }
                account.captureKey = key
            }
            let pairs = group.pairs(in: account)
            let holdings = account.sortedHoldings
            // 근사 통과(227번)까지 — 채울 수 있나 · 다녀간 줄로 세나
            let canFill = group.canFill(in: account, queued: queued)
            let passes = group.passes(in: account, queued: queued)
            for (index, item) in group.result.items.enumerated() {
                guard let id = pairs[index], let holding = holdings.first(where: { $0.id == id }) else { continue }
                // 증권사 이름이 앱 이름과 다르면 기억한다 — 다음 캡처부터 이 이름으로 먼저 맞춘다.
                if !CaptureBatch.isSameName(item.name, holding.name), holding.captureName != item.name {
                    holding.captureName = item.name
                }
                guard canFill, let value = item.valueMinor, queued.contains(id) else { continue }
                if value != holding.valueMinor { write(holding, value) }
                if passes {
                    ledger.captureMarks[id] = .checked
                    visited.insert(id)
                } else {
                    ledger.captureMarks[id] = .unchecked
                }
            }
            if canFill {
                for holding in holdings where queued.contains(holding.id) && !pairs.contains(holding.id)
                    && ledger.captureMarks[holding.id] == nil {
                    ledger.captureMarks[holding.id] = .missing
                }
            }
            // **짝 없는 줄을 새 종목으로** (285번 · K8 절반). 시트에서 사람이 고른 줄만 — 이름은 캡처 그대로, 분류는 이름으로
            // 고른다(편집 폼의 미리 채우기와 같은 규칙). 값은 이 계좌를 채울 수 있을 때만 넣고, 검산이 맞지 않았으면
            // 다녀간 줄로 세지 않아 커서가 들른다. `나중에` 로 나가도 종목은 남는다 — 점검 안 `종목 추가`(282번)와 같다.
            for index in group.creatingIndices(in: account) {
                let item = group.result.items[index]
                let holding = Holding.makeNew(in: account, context: context)
                holding.name = item.name.trimmingCharacters(in: .whitespaces)
                holding.applyNameClass()
                let value = canFill ? (item.valueMinor ?? 0) : 0
                holding.valueMinor = value
                let id = holding.id
                ledger.queuedIDs?.insert(id)
                ledger.originals[id] = (holding.valueMinor, holding.lastEnteredValueMinor, holding.lastEnteredAt)
                if passes, item.valueMinor != nil {
                    ledger.captureMarks[id] = .checked
                    visited.insert(id)
                    ledger.visitedAtOpen.insert(id)
                } else {
                    ledger.captureMarks[id] = value == 0 ? .missing : .unchecked
                }
                let subject = [account.owner?.name ?? "", account.name.isEmpty ? account.kind.label : account.name, holding.name]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                ChangeLogger.structureChanged(subject, "캡처에서 새 종목으로 추가했습니다", in: context)
                created += 1
            }
        }
        if created > 0 { Autosave.shared.save(context) }
        VisitedStore.save(visited, anchor: ReviewWeek.anchor(for: .now))
        focus(queue.first { !visited.contains($0.id) }?.id)
    }

    /// CI 스크린샷 — 읽기(Vision 정밀 인식)는 맥 러너에서 안 돌아(docs/25), 체험 자료로 읽은 결과를 지어 시트를 연다.
    /// `-captureFillApply` 면 시트 없이 바로 채워 줄 띠지를 보인다.
    private static let isCaptureDemo = ProcessInfo.processInfo.arguments.contains("-captureFillDemo")

    /// 한 번만 — 전체 화면 창 안에서 `onAppear` 가 두 번 불리면 시트 값을 두 번 바꿔 띄우던 것이 사라졌다(CI 스크린샷 39, 11-21).
    private static var didRunCaptureDemo = false

    private func showCaptureDemo() {
        guard !Self.didRunCaptureDemo else { return }
        Self.didRunCaptureDemo = true
        Task { @MainActor in
            // 점검 창이 다 올라온 뒤에 — 600ms 에는 창이 아직 올라오는 중이라 시트가 안 떴다(CI 스크린샷 39, 11-21)
            try? await Task.sleep(for: .milliseconds(1800))
            runCaptureDemo()
        }
    }

    /// 체험 자료의 두 계좌로 읽은 결과를 짓는다 — 하나는 검산이 맞고, 하나는 한 종목이 빠지고 총액이 어긋난다.
    /// (닫힘 안에 지역 함수를 두면 관리 객체가 경계를 넘는다고 Swift 6 이 막아 따로 뺐다.)
    private func runCaptureDemo() {
        let accounts = fillableAccounts.filter { account in account.sortedHoldings.filter { isQueued($0) }.count >= 2 }
        guard accounts.count >= 2 else { return }
        var first = demoItems(accounts[0], dropLast: false)
        let second = demoItems(accounts[1], dropLast: true)
        // `-captureFillNew` — 앱에 없는 종목 한 줄을 더해 `새 종목으로 만들기` 를 고른 모습을 찍는다 (285번).
        let addsNew = ProcessInfo.processInfo.arguments.contains("-captureFillNew")
        if addsNew { first.append(CaptureParser.Item(name: "미국 배당 ETF", valueMinor: 1_230_000)) }
        let firstSum = first.compactMap(\.valueMinor).reduce(0, +)
        let secondSum = second.compactMap(\.valueMinor).reduce(0, +)
        var demo = CaptureFillDraft(groups: [
            CaptureFillGroup(pages: [0], result: .init(accountLine: "가나증권 012345678901", totalMinor: firstSum,
                                                        items: first), accountID: accounts[0].id),
            CaptureFillGroup(pages: [1, 2], result: .init(accountLine: "다라증권 098765432109",
                                                           totalMinor: secondSum + 90_000, items: second),
                             accountID: accounts[1].id),
        ], failed: 0)
        if addsNew { demo.groups[0].creating = [first.count - 1] }
        if ProcessInfo.processInfo.arguments.contains("-captureFillApply") {
            demo.groups[1].fillUnchecked = true
            applyCapture(demo)
        } else {
            captureDraft = demo
        }
    }

    private func demoItems(_ account: Account, dropLast: Bool) -> [CaptureParser.Item] {
        var holdings = account.sortedHoldings.filter { isQueued($0) }
        if dropLast { holdings.removeLast() }
        var items: [CaptureParser.Item] = []
        for (index, holding) in holdings.enumerated() {
            let step = holding.valueMinor / 100 * (index.isMultiple(of: 2) ? 1 : -1)
            items.append(CaptureParser.Item(name: holding.name, valueMinor: holding.valueMinor + step))
        }
        return items
    }

    // MARK: - 조각

    private var progressBar: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.rule)
                    Rectangle().fill(Color.ink)
                        .frame(width: proxy.size.width * fraction)
                }
            }
            .frame(height: 2)
        }
        .background(Color.canvas)
    }

    /// 화면에 보이는 진행 — 지금 커서가 있는 줄까지 센다.
    private var shownVisited: Set<UUID> {
        guard let focusedID else { return visited }
        return visited.union([focusedID])
    }

    private var fraction: CGFloat {
        guard !queue.isEmpty else { return 0 }
        return CGFloat(shownVisited.count) / CGFloat(queue.count)
    }

    private func memberHeader(_ member: Member, count: Int) -> some View {
        HStack {
            Text(member.name.isEmpty ? "이름 없음" : member.name)
                .font(.scaled(11, weight: .bold))
                .foregroundStyle(Color.ink)
            Spacer()
            Text("\(visitedCount(member)) / \(count)")
                .font(.figure(11))
                .foregroundStyle(Color.muted)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color.surface)
        .overlay(Rectangle().fill(Color.rule).frame(height: 1), alignment: .bottom)
    }

    private func accountLabel(_ account: Account, items: [Holding]) -> some View {
        HStack(spacing: 6) {
            Text(account.name.isEmpty ? account.kind.label : account.name)
                .font(.scaled(11, weight: .medium))
                .foregroundStyle(Color.muted)
            if !account.institution.isEmpty {
                Text(account.institution)
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
            }
            if account.kind.isLiability {
                StatusBadge(text: "부채", foreground: .loss, background: Color.lossSoft)
            }
            Spacer(minLength: 8)
            // **계좌째 변동 없음** (236번 — 17 F 의 J2, 12-04 사용자가 고름). 예금 · 보험 · 장이 쉰 계좌를 한 번에 넘긴다.
            // 이 계좌에 아직 안 본 줄이 둘 이상일 때만 — 하나면 줄의 `변동 없음` 과 같다.
            if items.filter({ !shownVisited.contains($0.id) }).count >= 2 {
                Button("이 계좌 변동 없음") { keepAccountUnchanged(items) }
                    .font(.scaled(11, weight: .medium))
                    .foregroundStyle(Color.brand)
                    .buttonStyle(.borderless)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 5)
    }

    /// 이 계좌의 줄을 **값은 그대로 두고 다녀간 것으로** 세고, 다음 계좌의 아직 안 본 첫 줄로 간다 (236번).
    /// 이미 적은 값은 건드리지 않는다 — 변동 없음은 "값을 안 바꾸고 끝내면" 그렇게 기록된다(`finish()`).
    /// 지금 줄에 친 글자는 치는 대로 이미 저장돼 있으니 따로 쓸 것이 없다.
    private func keepAccountUnchanged(_ items: [Holding]) {
        let ids = Set(items.map(\.id))
        draft = nil
        visited.formUnion(ids)
        VisitedStore.save(visited, anchor: ReviewWeek.anchor(for: .now))
        let after = queue.drop { !ids.contains($0.id) }.drop { ids.contains($0.id) }
        let next = after.first { !visited.contains($0.id) } ?? queue.first { !visited.contains($0.id) }
        if let next {
            focus(next.id)
        } else {
            focusedID = nil
        }
    }

    /// 이 종목이 **자기 계좌 안에서** 목표에서 얼마나 벗어났나
    /// (docs/08-feedback.md 15번).
    private func driftSlice(_ holding: Holding) -> Allocation.Slice? {
        holding.driftSlice(tolerance: Plan.primary(plans)?.driftTolerance ?? Allocation.Tolerance())
    }

    private func visitedCount(_ member: Member) -> Int {
        queue(for: member).filter { shownVisited.contains($0.id) }.count
    }

    /// 줄의 띠지 — 상태 · 비중 · 캡처 (199번 C5 에서 떼어 냄, 222번).
    @ViewBuilder
    private func rowBadges(_ holding: Holding) -> some View {
        switch ledger.captureMarks[holding.id] {
        case .checked: StatusBadge(text: "캡처", foreground: .brand, background: .brandSoft)
        case .unchecked: StatusBadge(text: "캡처 · 확인", foreground: .caution, background: .goldSoft)
        case .missing: StatusBadge(text: "캡처에 없음")
        case nil: EmptyView()
        }
        if holding.status != .accumulating {
            StatusBadge(text: holding.status.label,
                        foreground: holding.status.badgeForeground,
                        background: holding.status.badgeBackground)
        }
        // 금액을 고치는 순간 다시 계산된다 — "지금 이걸 적고 나니
        // 비중이 틀어졌다" 를 그 자리에서 본다 (docs/08-feedback.md 14번).
        // 숫자가 먼저다 — `15/20% 주의` 라야 얼마나 벗어났는지 읽힌다.
        if let slice = driftSlice(holding) {
            WeightLabel(slice: slice)
        }
    }

    private func row(_ holding: Holding) -> some View {
        let isActive = focusedID == holding.id
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                // **큰 글씨에서는 띠지를 둘째 줄로** (199번 C5, 144번에서 미룬 것). 한 줄에 이름 · 띠지 ·
                // 비중을 다 놓으면 이름 칸이 밀려 "해/외/ET/F" 처럼 한 글자씩 꺾였다.
                if typeSize >= .xLarge {
                    Text(holding.name.isEmpty ? "이름 없음" : holding.name)
                        .font(.scaled(13.5, weight: isActive ? .medium : .regular))
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 5) { rowBadges(holding) }
                } else {
                    // **한 줄에 다 들어가면 한 줄, 아니면 띠지를 둘째 줄로** (CI 스크린샷 40, 11-21). `캡처` 띠지가 `동결` ·
                    // 비중 · `부족` 옆에 하나 더 붙자 이름 칸이 밀려 `내/대/형/주` 처럼 한 글자씩 꺾였다 — 199번 C5 와 같은 병.
                    // 이름은 한 줄로 두고(`fixedSize`) 띠지까지 들어가는지 먼저 재 본다.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) {
                            Text(holding.name.isEmpty ? "이름 없음" : holding.name)
                                .font(.scaled(13.5, weight: isActive ? .medium : .regular))
                                .foregroundStyle(Color.ink)
                                .fixedSize()
                            rowBadges(holding)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(holding.name.isEmpty ? "이름 없음" : holding.name)
                                .font(.scaled(13.5, weight: isActive ? .medium : .regular))
                                .foregroundStyle(Color.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 5) { rowBadges(holding) }
                        }
                    }
                }
                // 같은 주에 다시 열었으면 기준은 지난주가 아니라 **이번 주에 먼저
                // 적은 값**이다 (90번). 끝낼 때 기준값이 그 값으로 바뀌어 있다.
                Text("\(baselineLabel(holding)) \(Won.grouped(holding.lastEnteredValueMinor))")
                    .font(.scaled(11))
                    // 매주 견주는 기준값이라 한 단계 진하게 (199번 C7) — `faint` 는 흰 바탕에서 2.6:1 이었다.
                    .foregroundStyle(Color.muted)
                // **왜 샀나 — 지금 적고 있는 줄에서만** (186번). 숫자를 적는
                // 그 순간이 "이 이유가 아직 맞나" 를 묻게 되는 자리다.
                // 모든 줄에 붙이면 줄마다 한 칸씩 높아져 3분 안에 끝내기가
                // 어려워진다 — `읽는 값`(80번)과 같은 이유로 활성 행만.
                // **10주째 그대로면 월 1회로 바꿀까요** (237번) — 지금 줄에서만, 값을 아직 안 고쳤을 때만.
                if isActive, madeMonthly.contains(holding.id)
                    || (monthlyHintID == holding.id && holding.valueMinor == focusOriginal) {
                    monthlyHint(holding)
                }
                if isActive, let reason = holding.latestNoteLine {
                    Text(reason)
                        .font(.scaled(11))
                        .foregroundStyle(Color.muted)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                // 활성 행은 빈칸 + 지난 값 자리표시 (144-A).
                TextField(isActive ? placeholderText : "0", text: valueText(holding))
                    .keyboardType(.numberPad)
                    .focused($focusedID, equals: holding.id)
                    .multilineTextAlignment(.trailing)
                    .font(.figure(isActive ? 19 : 16, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(Color.ink)
                    .frame(width: Font.scaledLength(155))
                    // VoiceOver 가 금액만 읽었다 — 어느 종목 칸인지 (199번 C5).
                    .accessibilityLabel(holding.name.isEmpty ? "이름 없음" : holding.name)
                // **읽는 값** (80번, B1). 활성 행에서만 — 열다섯 자리 중 0 하나가
                // 더 붙었는지 치는 순간 보인다. 입력 칸이라 가리기를 안 거친다.
                if isActive && holding.valueMinor >= 10_000 {
                    Text(KoreanAmountFormatter.abbreviated(Money(minorUnits: holding.valueMinor, currency: .krw), suffix: "원"))
                        .font(.figure(11, weight: .medium))
                        .foregroundStyle(Color.brand)
                }
                HStack(spacing: 4) {
                    if isLargeChange(holding) {
                        StatusBadge(text: "30%↑", foreground: .loss, background: Color.lossSoft)
                    }
                    Text(deltaText(holding))
                        .font(.scaled(11))
                        .foregroundStyle(deltaColor(holding))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .background(isActive ? Color.rowActive : Color.canvas)
        .overlay(alignment: .leading) {
            if isActive { Rectangle().fill(Color.ink).frame(width: 2) }
        }
        .overlay(Rectangle().fill(Color.rule).frame(height: 1), alignment: .bottom)
        .contentShape(Rectangle())
        .onTapGesture { focusedID = holding.id }
    }

    /// 매주 묻는 종목인데 최근 10주 기록이 모두 같고 지금 값도 그대로면 그 id (237번).
    private func monthlyHintTarget(_ id: UUID) -> UUID? {
        guard let holding = queue.first(where: { $0.id == id }), holding.cadence == .weekly,
              !MonthlyHintStore.dismissed.contains(id) else { return nil }
        let values = HoldingRecord.history(of: id, in: context, limit: StableHolding.weeks).map(\.valueMinor)
        return StableHolding.suggestsMonthly(values, current: holding.valueMinor) ? id : nil
    }

    @ViewBuilder
    private func monthlyHint(_ holding: Holding) -> some View {
        if madeMonthly.contains(holding.id) {
            Text("월 1회로 바꿨습니다 — 다음 달부터 그 달에 한 번만 묻습니다")
                .font(.scaled(11))
                .foregroundStyle(Color.brand)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(StableHolding.weeks)주째 그대로입니다 — 월 1회로 바꿀까요?")
                    .font(.scaled(11))
                    .foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 16) {
                    Button("월 1회로") {
                        holding.cadence = .monthly
                        madeMonthly.insert(holding.id)
                    }
                    .font(.scaled(12, weight: .medium))
                    .foregroundStyle(Color.brand)
                    Button("그대로 두기") {
                        MonthlyHintStore.dismiss(holding.id)
                        monthlyHintID = nil
                    }
                    .font(.scaled(12))
                    .foregroundStyle(Color.muted)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    /// 적을 종목이 아예 없다 — 구성원만 넣고 들어온 처음 쓰는 사람 (194번 U6).
    private var hasNoHoldings: Bool {
        editableMembers.allSatisfy { member in member.sortedAccounts.allSatisfy { $0.sortedHoldings.isEmpty } }
    }

    @ViewBuilder
    private var footer: some View {
        if hasNoHoldings {
            // 여기서 끝내면 궤적 첫 점이 0원이 되고, 다음 주에도 "첫 기록입니다" 가 다시 나왔다.
            VStack(spacing: 12) {
                Text("아직 적을 종목이 없습니다.\n자산 탭에서 계좌와 종목을 먼저 추가하세요.")
                    .font(.scaled(12.5))
                    .foregroundStyle(Color.muted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                Button {
                    AppRoute.shared.selectedTab = RootView.Tab.assets
                    dismiss()
                } label: {
                    Text("자산 탭으로")
                        .font(.scaled(14, weight: .medium))
                        .foregroundStyle(Color.onInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Color.ink, in: RoundedRectangle(cornerRadius: 3))
                }
            }
            .padding(20)
        } else {
            addHoldingRow
                .id(Self.addAnchor)
            finishFooter
        }
    }

    // MARK: - 점검 안에서 종목 추가 (282번 · K5)

    /// CI 스크린샷이 계좌를 펼친 모습을 찍을 때 (`-showReviewAdd`).
    private static let isAddDemo = ProcessInfo.processInfo.arguments.contains("-showReviewAdd")
    /// 목록 끝 `종목 추가` 줄의 자리 — 펼칠 때 여기로 내려온다.
    private static let addAnchor = "review.addHolding"

    /// **목록 끝의 `종목 추가` 한 줄.** 그 주에 새로 산 종목을 넣으려면 점검을 `나중에` 로 나가(적던 값이 열 때 값으로
    /// 돌아간다) 자산 탭에서 넣고 돌아와야 했다. 누르면 계좌가 펼쳐지고, 고르면 자산 탭과 **같은 폼**이 이 자리에서 열린다.
    /// 새 계좌는 여기서 안 만든다 — 계좌는 종류 · 주인 · 한도를 함께 정하는 일이라 자산 탭에 둔다.
    @ViewBuilder
    private var addHoldingRow: some View {
        let choices = addableAccounts
        if !choices.isEmpty {
            VStack(spacing: 0) {
                Button {
                    toggleAccountChoices()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle")
                            .font(.scaled(14))
                        Text("종목 추가")
                            .font(.scaled(13.5, weight: .medium))
                        Spacer(minLength: 8)
                        Image(systemName: isChoosingAccount ? "chevron.up" : "chevron.down")
                            .font(.scaled(11, weight: .medium))
                            .foregroundStyle(Color.muted)
                    }
                    .foregroundStyle(Color.brand)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("새 종목을 넣을 계좌를 고릅니다")

                if isChoosingAccount {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("어느 계좌에 넣을까요?")
                            .font(.scaled(11, weight: .medium))
                            .foregroundStyle(Color.muted)
                            .padding(.horizontal, Card.inset)
                            .padding(.top, 13)
                            .padding(.bottom, 7)
                        ForEach(choices) { account in
                            Rectangle().fill(Color.rule).frame(height: 1)
                                .padding(.leading, Card.inset)
                            Button {
                                startAdding(to: account)
                            } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(account.ownedTitle)
                                            .font(.scaled(13.5))
                                            .foregroundStyle(Color.ink)
                                        if !account.institution.isEmpty {
                                            Text(account.institution)
                                                .font(.scaled(11))
                                                .foregroundStyle(Color.muted)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    Image(systemName: "plus")
                                        .font(.scaled(11, weight: .medium))
                                        .foregroundStyle(Color.muted)
                                }
                                .padding(.horizontal, Card.inset)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        Rectangle().fill(Color.rule).frame(height: 1)
                            .padding(.leading, Card.inset)
                        Text("여기 없는 계좌는 자산 탭에서 먼저 만듭니다.")
                            .font(.scaled(11))
                            .foregroundStyle(Color.muted)
                            .padding(.horizontal, Card.inset)
                            .padding(.vertical, 11)
                    }
                    .cardSurface()
                    .padding(.bottom, 14)
                }
            }
            .overlay(Rectangle().fill(Color.rule).frame(height: 1), alignment: .bottom)
        }
    }

    /// 계좌 줄을 펼치고 접는다. 펼칠 때는 키보드를 내리고 그 줄이 보이게 내려온다 — 맨 끝 줄이라 펼친 것이 화면 아래로 나간다.
    private func toggleAccountChoices() {
        let opening = !isChoosingAccount
        if opening { focusedID = nil }
        withAnimation(.easeOut(duration: 0.2)) { isChoosingAccount = opening }
        guard opening else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(.easeOut(duration: 0.2)) { scrollProxy?.scrollTo(Self.addAnchor, anchor: .top) }
        }
    }

    /// 고른 계좌에 빈 종목을 만들고 폼을 연다 — 자산 탭의 `종목 추가` 와 같은 것을 만든다(`Holding.makeNew`).
    /// 큐에는 아직 안 넣는다: 폼에서 `취소` 하면 지워지고, `완료` 로 닫힌 뒤에 `adoptAdded` 가 들인다.
    private func startAdding(to account: Account) {
        guard !account.isGone, addingHolding == nil else { return }
        isChoosingAccount = false
        let holding = Holding.makeNew(in: account, context: context)
        ledger.adding = holding
        addingHolding = holding
    }

    /// **폼이 내려간 뒤** — 살아남은 새 종목을 이번 점검의 줄로 들인다. `취소` 했거나(지워짐) 이름도 값도 없이
    /// 닫았으면(폼이 지운다 — 199번 C9) 아무것도 안 생긴다. 뒤쪽 판정을 여기서도 하는 것은, 폼이 지우는 것보다
    /// 이 함수가 먼저 불릴 수 있어서다.
    private func adoptAdded() {
        guard let holding = ledger.adding else { return }
        ledger.adding = nil
        guard !holding.isGone,
              !(holding.name.trimmingCharacters(in: .whitespaces).isEmpty && holding.valueMinor == 0) else { return }
        let id = holding.id
        // 주기가 무엇이든 **이번 점검에서는** 보인다 — 방금 여기서 넣은 줄이다. 다음 주부터는 주기를 따른다.
        ledger.queuedIDs?.insert(id)
        // `나중에` 가 돌아갈 곳은 폼을 닫은 순간의 값이다 — 새 종목은 남고, 그 뒤 이 화면에서 고친 것만 돌아간다.
        ledger.originals[id] = (holding.valueMinor, holding.lastEnteredValueMinor, holding.lastEnteredAt)
        // 폼에서 이미 적었으니 다녀간 줄이다 — 진행 막대와 `남은 n건` 이 이 줄을 다시 세지 않는다.
        visited.insert(id)
        ledger.visitedAtOpen.insert(id)
        VisitedStore.save(visited, anchor: ReviewWeek.anchor(for: .now))
        Task { @MainActor in
            // 시트가 다 내려간 뒤에 그 줄로 — 어느 계좌 아래에 들어갔는지 보인다. 커서는 주지 않는다(값은 이미 적었다).
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.easeOut(duration: 0.2)) { scrollProxy?.scrollTo(id, anchor: .center) }
        }
    }

    /// CI 스크린샷용 — 열리고 잠시 뒤 계좌 줄을 펼친다. 펼치며 커서가 첫 줄을 떠나 "다녀간 줄" 로 적히는데,
    /// 시뮬레이터에 남으면 뒤에 찍는 점검 화면의 진행이 달라진다 — 열 때 것으로 되돌려 둔다.
    private func showAddDemo() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !isChoosingAccount else { return }
            toggleAccountChoices()
            try? await Task.sleep(for: .milliseconds(300))
            visited = ledger.visitedAtOpen
            VisitedStore.save(visited, anchor: ReviewWeek.anchor(for: .now))
        }
    }

    private var finishFooter: some View {
        VStack(spacing: 12) {
            Text("값을 바꾸지 않고 넘기면 변동 없음으로 기록됩니다.\n고정 항목은 목록에서 빠지고, 월 1회 항목은 그 달에 값을 적고 나면 빠집니다.")
                .font(.scaled(11))
                .foregroundStyle(Color.faint)
                .multilineTextAlignment(.center)
                .lineSpacing(4)

            Button {
                requestFinish()
            } label: {
                Text("점검 완료")
                    .font(.scaled(14, weight: .medium))
                    .foregroundStyle(Color.onInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Color.ink, in: RoundedRectangle(cornerRadius: 3))
            }
        }
        .padding(20)
    }

    /// 큰 글씨에서는 도구막대가 넘친다 (144 CI 큰 글씨 스크린샷 — `다음` 이 잘렸다).
    /// 위 화살표와 `n / N` 을 뺀다: 진행은 구성원 머리에도 있고, 위로는 줄을 누르면 된다.
    @Environment(\.dynamicTypeSize) private var typeSize
    private var isCompactAccessory: Bool { typeSize >= .xxLarge }

    private var accessoryBar: some View {
        VStack(spacing: 6) {
            // 한도까지만 올렸다는 한 줄 (159번). 스스로 사라진다.
            if limitNote {
                Text("한도까지만 올렸습니다")
                    .font(.scaled(11, weight: .medium))
                    .foregroundStyle(Color.loss)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            restBar
            accessory
        }
        .task(id: limitNote) {
            guard limitNote else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            limitNote = false
        }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Color.surface)
            .overlay(Rectangle().fill(Color.rule).frame(height: 1), alignment: .top)
            .tint(Color.ink)
    }

    /// **아직 커서가 안 간 줄** — 지금 줄은 뺀다 (219번 A).
    private var remainingCount: Int {
        queue.filter { !shownVisited.contains($0.id) }.count
    }

    /// **남은 것을 한 번에 변동 없음으로** (219번 A, 11-19 사용자). 변동 없음은 이미 "값을 안 바꾸고 끝내면"
    /// 그렇게 기록된다(`finish()`) — 그런데 끝내는 단추가 목록 맨 아래 · 마지막 줄에만 있어 30줄을 내려가야
    /// 했다. 같은 끝내기를 어느 줄에서나 부른다. 한 줄 남았을 때는 `변동 없음` 단추가 그 일을 한다.
    @ViewBuilder
    private var restBar: some View {
        let count = remainingCount
        if count >= 2 {
            HStack {
                Spacer(minLength: 0)
                Button("남은 \(count)건 모두 변동 없음") {
                    restCount = count
                    restReturnID = focusedID
                    isConfirmingRest = true
                }
                .font(.scaled(12, weight: .medium))
                .foregroundStyle(Color.brand)
                .lineLimit(1)
            }
        }
    }

    /// 이 창이 내려간 뒤에 끝낸다 — 크게 바뀐 항목이 있으면 그 확인 창이 이어서 떠야 한다.
    private func finishRest() {
        // 지금 줄에 친 값은 치는 대로 이미 저장돼 있다(`valueText`) — 따로 쓸 것이 없다.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            requestFinish()
        }
    }

    private var accessory: some View {
        HStack(spacing: isCompactAccessory ? 10 : 14) {
            if !isCompactAccessory {
                Button { move(-1) } label: { Image(systemName: "chevron.up").font(.scaled(15, weight: .medium)) }
                    .disabled(currentIndex == 0)
                    .accessibilityLabel("이전 종목")
            }
            Button { move(1) } label: { Image(systemName: "chevron.down").font(.scaled(15, weight: .medium)) }
                .disabled(currentIndex >= queue.count - 1)
                .accessibilityLabel("다음 종목")

            // **누르는 자리를 넓힌다** (199번 C6). 글자만 한 크기라 둘이 붙어 있었다 — 잘못 누르면 만 배.
            Button { multiplyFocused(by: 10_000) } label: {
                Text("만").font(.scaled(13)).frame(minWidth: 40, minHeight: 32).contentShape(Rectangle())
            }
            Button { multiplyFocused(by: 100_000_000) } label: {
                Text("억").font(.scaled(13)).frame(minWidth: 40, minHeight: 32).contentShape(Rectangle())
            }
            // 증권사 앱에서 복사해 온 숫자를 한 번에 (144-D).
            Button { pasteIntoFocused() } label: { Image(systemName: "doc.on.clipboard").font(.scaled(15, weight: .medium)) }
                .accessibilityLabel("붙여넣기")

            Spacer(minLength: 0)

            if !isCompactAccessory {
                // 한 줄로 못 박는다 — 좁아지면 `1 / 14` 가 세 줄로 꺾였다 (빌드 76 사진).
                // **본 줄 수다, 커서 자리가 아니다** (11-20 사용자: "남아있는 개수라든가 그런 것들이 맞지 않게
                // 움직이는 거 같다"). 예전에는 커서가 몇 번째 줄인지를 적어, 줄을 직접 누르거나 위로 돌아가면
                // `8 / 11` 인데 `남은 7건` 처럼 합이 안 맞았다. 이제 머리글 · 진행 막대 · `남은 n건` 과 같은 것을 센다 —
                // 늘 `이 숫자 + 남은 n = 전체`.
                Text("\(shownVisited.count) / \(queue.count)")
                    .font(.figure(11))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 0)
            }

            // **이름대로 — 이 줄을 커서가 올 때 값으로 두고 넘어간다** (199번 C2). 예전에는 `다음` 과 같아서
            // 잘못 친 숫자가 그대로 남았고, 마지막 줄에서는 아무 일도 안 했다.
            Button("변동 없음") { keepUnchanged() }
                .font(.scaled(13))
            Button(currentIndex >= queue.count - 1 ? "완료" : "다음") {
                if currentIndex >= queue.count - 1 { requestFinish() } else { move(1) }
            }
            .font(.scaled(13, weight: .semibold))
        }
    }

    // MARK: - 동작

    private var currentIndex: Int {
        guard let focusedID, let index = queue.firstIndex(where: { $0.id == focusedID }) else { return 0 }
        return index
    }

    private func keepUnchanged() {
        if let focusedID, let holding = queue.first(where: { $0.id == focusedID }) {
            draft = nil
            if holding.valueMinor != focusOriginal { write(holding, focusOriginal) }
        }
        if currentIndex >= queue.count - 1 { requestFinish() } else { move(1) }
    }

    private func move(_ delta: Int) {
        let next = currentIndex + delta
        guard queue.indices.contains(next) else { return }
        focusedID = queue[next].id
    }

    /// 활성 행의 자리표시 — 포커스 받은 순간의 값 (144-A).
    private var placeholderText: String {
        focusOriginal == 0 ? "0" : Won.grouped(focusOriginal)
    }

    /// 활성 행은 **친 글자**를, 나머지 행은 값을 보인다 (144-A).
    private func valueText(_ holding: Holding) -> Binding<String> {
        Binding(
            get: {
                if focusedID == holding.id {
                    return draft?.id == holding.id ? (draft?.text ?? "") : ""
                }
                return holding.valueMinor == 0 ? "" : Won.grouped(holding.valueMinor)
            },
            set: { newText in
                // 활성 행만 받는다. 포커스가 옮겨 갈 때 앞 줄 세터가 제 값으로 한 번
                // 더 불리는데, 그것은 값이 아니라 표시다.
                guard focusedID == holding.id, !ledger.isClosing, !ledger.blocked.contains(holding.id) else { return }
                let digits = String(newText.filter(\.isNumber).prefix(15))
                if digits.isEmpty {
                    // 친 것을 다 지웠다 — 포커스 받은 순간의 값으로 (변동 없음).
                    // 아직 아무것도 안 친 줄에 오는 빈 세터는 그냥 둔다.
                    guard draft?.id == holding.id else { return }
                    draft = Draft(id: holding.id, text: "")
                    if holding.valueMinor != focusOriginal { write(holding, focusOriginal) }
                    return
                }
                let next = Int(digits) ?? 0
                draft = Draft(id: holding.id, text: Won.grouped(next))
                // **값이 실제로 바뀔 때만.** 같은 값으로 불렸을 때 기준값을 옮기면
                // 증감이 사라진다 (CI 에서 잡음).
                guard next != holding.valueMinor else { return }
                write(holding, next)
            }
        )
    }

    /// 클립보드의 숫자를 활성 행에 넣고 다음 줄로 (144-D). 소수점 뒤는 버린다 —
    /// 원화에 소수는 없고, `1,234.56` 을 통째로 읽으면 자리가 두 칸 는다.
    private func pasteIntoFocused() {
        guard let focusedID, let holding = queue.first(where: { $0.id == focusedID }),
              let text = UIPasteboard.general.string else { return }
        let whole = text.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let digits = String(whole.filter(\.isNumber).prefix(15))
        guard let next = Int(digits), next > 0 else { return }
        draft = Draft(id: holding.id, text: Won.grouped(next))
        if next != holding.valueMinor { write(holding, next) }
        move(1)
    }

    /// 키보드 위 `만` · `억` (93번, B3). 12 → 만 → 120,000.
    private func multiplyFocused(by factor: Int) {
        guard let focusedID, let holding = queue.first(where: { $0.id == focusedID }) else { return }
        guard holding.valueMinor > 0 else { return }
        // **곱하기 전에 묻는다** (159번). 예전에는 가드보다 먼저 곱해서,
        // 값이 큰 칸에서 `억` 을 누르면 `Int` 를 넘어 그 자리에서 죽었다.
        // 156번에서 `MoneyField` 만 고치고 여기를 빠뜨렸다 — 같은 버튼인데.
        let (next, hitLimit) = SafeMath.multiplyClamping(holding.valueMinor, by: factor,
                                                         limit: MoneyLimits.maxMinorUnits)
        guard next != holding.valueMinor else { return }
        write(holding, next)
        draft = Draft(id: holding.id, text: Won.grouped(next))
        if hitLimit { limitNote = true }
    }

    /// **"직전"** (199번 C7). 예전에는 늘 "지난주" 였는데, 월 1회 종목이나 몇 주 건너뛴 종목에는 틀린
    /// 말이었다. 기준값은 이번 주 처음 손대기 직전의 값이다 (91번).
    private func baselineLabel(_ holding: Holding) -> String { "직전" }

    private func deltaText(_ holding: Holding) -> String {
        let delta = holding.valueMinor - holding.lastEnteredValueMinor
        guard holding.lastEnteredValueMinor != 0 else { return "첫 기록" }
        guard delta != 0 else { return "변동 없음" }
        let percent = Decimal(abs(delta)) / Decimal(holding.lastEnteredValueMinor)
        let sign = delta > 0 ? "+" : "-"
        return "\(sign)\(Won.grouped(abs(delta))) · \(PercentFormatter.oneDecimal(percent))%"
    }

    /// 부채는 늘어나는 것이 나쁜 일이다. 같은 +112,500 이라도 자산이면 초록,
    /// 마이너스통장이면 빨강이어야 한다.
    private func deltaColor(_ holding: Holding) -> Color {
        // "첫 기록" · "변동 없음" 도 읽혀야 한다 — `faint` 에서 한 단계 진하게 (199번 C7).
        guard holding.lastEnteredValueMinor != 0 else { return .muted }
        let delta = holding.valueMinor - holding.lastEnteredValueMinor
        guard delta != 0 else { return .muted }
        let isLiability = holding.account?.kind.isLiability ?? false
        let isGood = isLiability ? delta < 0 : delta > 0
        return isGood ? .gain : .loss
    }

    /// **주마다 기록은 하나다 — 뒤에 끝낸 사람이 갱신한다** (docs/09 4단계 정책).
    ///
    /// 넷이 각자 제 몫을 적는다. 첫 사람이 끝내면 그 주의 세션·스냅샷이 생기고,
    /// 다음 사람이 끝내면 **같은 것을 갱신**한다 — 새로 만들면 궤적에 한 주에
    /// 점이 둘 생겨 선이 꺾인다. 안 적은 구성원의 종목은 마지막 값 그대로다
    /// (종목이 현재값을 들고 있으니 따로 할 일이 없다). `totalCount` 는 가족
    /// 전체의 종목 수, `enteredCount` 는 이번 주에 누군가 적은 수다.
    private func finish() {
        let anchor = ReviewWeek.anchor(for: .now)
        let allHoldings = members
            .flatMap { $0.sortedAccounts }
            .flatMap { $0.sortedHoldings }
        let rollup = Valuation.rollUp(allHoldings.compactMap { $0.position() }, base: .krw)

        let previous = sessions
            .filter { $0.isComplete && $0.weekAnchor < anchor }
            .max { $0.weekAnchor < $1.weekAnchor }

        // 적었다는 시각만 찍는다. 기준값은 이번 주 처음 손댄 순간 이미 옮겨졌고
        // (91번), 안 건드린 종목은 기준값 == 현재값이라 "변동 없음" 이 맞다.
        for holding in queue {
            holding.rollBaselineIfNewWeek()
            holding.lastEnteredAt = .now
        }
        let askedEveryWeek = allHoldings.filter { $0.isDue() || $0.wasEntered(thisWeekOf: .now) }
        let enteredThisWeek = askedEveryWeek.filter { $0.wasEntered(thisWeekOf: .now) }.count
        // **누구 몫이 적혔나** (C8). 그 구성원의 매주 묻는 종목이 이번 주 안에
        // 전부 적혔으면 적은 것으로 센다. 묻는 종목이 하나도 없는 구성원은
        // 적을 것이 없으므로 센다 — 그 사람 때문에 연속이 끊기면 안 된다.
        var enteredMembers: Set<UUID> = []
        for member in members {
            // **내가 못 고치는 구성원은 그 사람의 종목으로 본다** (288번). 이번 점검이 물은 목록(`queue`)에는 내가 고칠 수
            // 있는 구성원의 종목만 있어서, 제 몫만 고치는 참가자가 끝내면 다른 구성원은 물은 것이 빈 목록이라
            // 아무것도 안 적었는데도 `이번 주 적음` 이 됐다. 그 사람의 매주 묻는 종목이 실제로 적혔을 때만 센다.
            let asked = environment.mayEdit(member)
                ? queue(for: member)
                : member.sortedAccounts.flatMap(\.sortedHoldings).filter { !$0.isGone && $0.isDue() }
            if asked.allSatisfy({ ($0.lastEnteredAt ?? .distantPast) >= anchor }) {
                enteredMembers.insert(member.id)
            }
        }

        let existing = sessions.first { ReviewWeek.isSameWeek($0.weekAnchor, anchor) }
        let session = existing ?? ReviewSession(context: context, weekAnchor: anchor, totalCount: 0)
        session.totalCount = askedEveryWeek.count
        session.enteredCount = enteredThisWeek
        session.isTotalOnly = false
        session.completedAt = session.completedAt ?? .now
        session.totalValueMinor = rollup.netWorth.minorUnits
        if existing == nil {
            session.previousTotalValueMinor = previous?.totalValueMinor ?? 0
        }
        // 이어서 끝낸 사람의 몫을 **더한다** — 앞사람이 적은 것을 지우지 않는다.
        session.setEnteredMembers(session.enteredMemberIDSet.union(enteredMembers))

        let snapshot = snapshots.first { ReviewWeek.isSameWeek($0.weekAnchor, anchor) }
            ?? Snapshot(context: context, weekAnchor: anchor, netWorthMinor: 0,
                        investableMinor: 0, liabilitiesMinor: 0)
        snapshot.netWorthMinor = rollup.netWorth.minorUnits
        snapshot.investableMinor = rollup.investable.minorUnits
        snapshot.liabilitiesMinor = rollup.liabilities.minorUnits

        // 구성원별 분해를 함께 남긴다. 이게 없으면 나중에 이 점검을 다시 열었을 때
        // 총액은 그때 값인데 구성원별은 현재 값이라 합이 안 맞는다. 갱신이면
        // 옛 줄을 지우고 새로 적는다.
        for line in snapshot.sortedLines { context.delete(line) }
        for (position, member) in members.enumerated() {
            let line = SnapshotLine(context: context,
                memberID: member.id,
                memberName: member.name,
                valueMinor: (rollup.byMember[member.id] ?? .zero(.krw)).minorUnits,
                sortIndex: position
            )
            line.snapshot = snapshot
        }

        // **무엇이 언제 바뀌었나** 를 남긴다 (docs/08-feedback.md 29번).
        // 주간 점검은 이 앱에서 가장 자주 일어나는 변경이라 첫 줄에 온다.
        let previousTotal = Money(minorUnits: session.previousTotalValueMinor, currency: .krw)
        // 이력은 가리기를 거치지 않는다 — 가린 채 끝내면 "••••" 가 영영 남는다 (111번).
        let summary = session.previousTotalValueMinor > 0
            ? "\(KoreanAmountFormatter.compact(previousTotal)) → \(KoreanAmountFormatter.compact(rollup.netWorth))"
            : "\(KoreanAmountFormatter.compact(rollup.netWorth))"
        ChangeLogger.record(.weeklyEntry,
                            subject: "주간 점검 · 종목 \(queue.count)건" + (existing == nil ? "" : " (이어서)"),
                            summary: summary, in: context)

        // **선을 넘겼나** (88번). 지난 점검과 이번 점검 사이를 본다.
        let streakAfter = ReviewWeek.streak(
            completedAnchors: sessions.filter(\.isComplete).map(\.weekAnchor) + [anchor], asOf: .now)
        Celebrations.check(previousTotal: session.previousTotalValueMinor,
                           newTotal: rollup.netWorth.minorUnits,
                           firstTotal: snapshots.first.map(\.netWorthMinor),
                           targetMinor: Plan.primary(plans)?.targetAmountMinor ?? 0,
                           streak: streakAfter, in: context)

        // **종목마다 그 주의 값을 남긴다** (A3). 종목별 궤적·되돌리기의 재료.
        HoldingRecord.record(members: members, weekAnchor: anchor, in: context)

        // **그 주의 진단 판정을 남긴다** (A9). 진단은 늘 현재 값으로만 계산하므로
        // 여기 남기지 않으면 "몇 주째 조치인가" 를 영영 알 수 없다.
        if let plan = Plan.primary(plans) {
            let projection = plan.projection(from: rollup.netWorth, cashEvents: cashEvents,
                                             incomes: incomes, members: members)
            let result = Diagnostics.run(plan.diagnosticsInput(
                rollup: rollup, accounts: accounts, projection: projection, members: members))
            session.setDiagnosis(result)
        }

        // **끝낸 주는 모든 줄이 다녀간 줄이다** (219번 A, 빌드 143). 예전에는 커서가 떠난 줄만 남아,
        // 같은 주에 `다시 열기` 하면 커서가 안 간 줄로 가고 `남은 n건` 이 그 수만큼 나왔다 — 기록은 다 됐는데
        // 덜 끝난 것처럼 보였다. 다 다녀갔으면 맨 위에서 연다(144-C — 다시 보는 자리).
        visited.formUnion(queue.map(\.id))
        VisitedStore.save(visited, anchor: anchor)
        focusedID = nil
        completed = session
    }
}

/// **점검 한 번의 장부** (199번 A1 후속). 화면이 다시 만들어져도 남도록 화면 밖에 둔다 — 창이 닫힐 때
/// `RootView` 가 비운다. 큐만 화면이 그린다(관찰), 나머지는 단추가 누를 때만 읽는다.
@Observable
@MainActor
final class ReviewLedger {
    /// **열 때 정한 큐** (105번). 월 1회 종목은 값을 적는 순간 "이 달에 적음" 이 되어 `isDue()` 가
    /// 거짓이 되는데, 큐를 매번 다시 계산하면 그 줄이 손에서 사라진다. 열 때 한 번 정하고 그대로 둔다.
    var queuedIDs: Set<UUID>?
    /// 열 때의 값 — `나중에` 가 되돌리는 곳 (103번). 값은 치는 대로 저장되므로 따로 들고 있어야 한다.
    @ObservationIgnored var originals: [UUID: (value: Int, baseline: Int, at: Date?)] = [:]
    /// **이 기기가 이번 점검에서 쓴 값** (199번 A1). `나중에` · `되돌리기` 는 지금 값이 이것과 같은 줄만
    /// 되돌린다 — 다르면 그 뒤에 다른 식구가 제 폰에서 고친 것이다.
    @ObservationIgnored var written: [UUID: Int] = [:]
    /// 열 때의 방문 기록 — `나중에` 는 값과 함께 이것도 되돌린다.
    @ObservationIgnored var visitedAtOpen: Set<UUID> = []
    /// `나중에` 로 닫는 중 — 입력칸 세터가 늦게 글자를 되쓰지 않게 (빌드 127 체크리스트 2).
    /// `reset()` 에서 안 지운다: 창이 닫힌다고 알린 뒤에야 입력칸이 떠나며 세터를 부른다. 다음에 열 때 지운다.
    @ObservationIgnored var isClosing = false
    /// 크게 바뀐 항목 `되돌리기` 로 되돌린 줄 — 커서가 다시 올 때까지 늦은 세터를 안 받는다.
    @ObservationIgnored var blocked: Set<UUID> = []
    /// **캡처로 채운 줄의 띠지** (222번). 화면이 다시 그려야 하므로 지켜본다.
    var captureMarks: [UUID: CaptureMark] = [:]
    /// **점검 안에서 넣고 있는 새 종목** (282번 · K5). 폼이 내려간 뒤 살아 있으면 큐에 들인다.
    @ObservationIgnored var adding: Holding?

    func reset() {
        queuedIDs = nil
        originals = [:]
        written = [:]
        visitedAtOpen = []
        blocked = []
        captureMarks = [:]
        adding = nil
    }
}
