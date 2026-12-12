import Core
import CoreData
import SwiftUI

/// 지난 기록 직접 입력.
///
/// 2022년부터 투자해 왔는데 앱은 이번 주부터 시작한다면 궤적의 왼쪽 절반이 없다.
/// 계획선 대비 실적을 보는 앱에서 그건 절반만 보는 것이다.
///
/// CSV 가져오기 대신 이 화면을 둔다. 몇 주치를 한 줄씩 옮기는 일이라면
/// 파일 형식을 맞추는 것보다 손으로 넣는 편이 빠르고, 무엇보다 **틀린 값이
/// 조용히 들어오지 않는다** — 눈으로 보면서 넣기 때문이다.
///
/// 여기 넣는 것은 그 시점의 **총액**이다. 종목별 분해까지 되살릴 수는 없고,
/// 그건 애초에 궤적이 요구하는 것도 아니다.
struct PastRecordsView: View {
    // 금액 가리기는 UserDefaults 를 직접 읽는다. 여기서 @AppStorage 로 한 번
    // 더 붙잡아야 토글한 순간 이 화면이 다시 그려진다.
    @AppStorage(AmountPrivacy.key) private var hideAmounts = false

    @Environment(\.managedObjectContext) private var context
    /// 지우기를 기다리는 기록 (181번).
    @State private var pendingDelete = PendingDelete<Snapshot>()
    // 지난 기록을 고치는 것은 궤적의 과거를 고치는 일이라 관리자만이다.
    @Environment(\.canManageHousehold) private var canManageHousehold
    @Fetched(sort: \Snapshot.weekAnchor, order: .reverse) private var snapshots: [Snapshot]
    @Fetched private var sessions: [ReviewSession]

    @State private var editing: PastRecordDraft?

    var body: some View {
        // 한 번만 꺼낸다 (263번 B4). `@Fetched` 는 읽을 때마다 배열을 새로 만드는데, 줄마다 두 번 읽어
        // 5년치(260주)면 한 번 그릴 때 13만 개를 복사했다.
        let records = snapshots
        List {
            if records.isEmpty {
                Section {
                    Text(canManageHousehold
                         ? "아직 기록이 없습니다. 오른쪽 위 + 로 과거 시점의 총자산을 넣으세요."
                         : "아직 기록이 없습니다.")
                        .font(.scaled(12.5))
                        .foregroundStyle(Color.muted)
                }
            }

            // 새 기록이 위다 — 바로 아래 줄이 직전 기록 (219번 H).
            ForEach(Array(records.enumerated()), id: \.element.id) { index, snapshot in
                let previous = records.indices.contains(index + 1) ? records[index + 1] : nil
                // 보기 전용이면 버튼으로 두지 않는다 — 눌러도 아무 일이 없는
                // 버튼은 잠긴 화면이 아니라 고장 난 화면으로 읽힌다.
                if canManageHousehold {
                    Button { editing = PastRecordDraft(snapshot) } label: { row(snapshot, previous: previous) }
                        // 밀어 지우기 (180 · 181번). 확인 창은 화면에 한 장.
                        .swipeDelete { pendingDelete.item = snapshot }
                } else {
                    row(snapshot, previous: previous)
                }
            }

            Section {
                Text("여기 넣은 값은 궤적의 '실제 기록' 선에 그대로 찍힙니다. 매주 넣을 필요는 없습니다 — 분기에 한 점씩만 있어도 선은 그려집니다.\n금액 아래 숫자는 바로 아래 줄(직전 기록) 대비 증감입니다.")
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
            }
        }
        .confirmsDelete(pendingDelete, title: "지난 기록을 삭제할까요?",
                        message: { _ in "궤적의 '실제 기록' 선에서 그 점이 사라집니다. 되돌릴 수 없습니다." },
                        perform: delete)
        // 넓은 화면에서 라벨과 값이 양 끝으로 벌어지지 않게 (161번).
        .readableWidth()
        .navigationTitle("지난 기록")
        .navigationBarTitleDisplayMode(.inline)
        // 금액 칸의 `만 · 억 · 완료` 띠 (152번 3-1).
        .moneyKeyboardBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if canManageHousehold {
                    Button {
                        editing = PastRecordDraft()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("지난 기록 추가")
                }
            }
        }
        .sheet(item: $editing) { draft in
            PastRecordEditView(draft: draft) { save($0) }
        }
    }

    /// **직전 기록 대비 증감** 을 금액 아래에 (219번 H, 11-19 사용자). 예전에는 날짜 · 총자산 · 부채만
    /// 있어 몇 주 치를 견주려면 숫자를 머릿속으로 빼야 했다. 가장 오래된 줄은 견줄 것이 없어 비운다.
    private func row(_ snapshot: Snapshot, previous: Snapshot?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(DateText.full(snapshot.weekAnchor))
                    .font(.scaled(13))
                    .foregroundStyle(Color.ink)
                if snapshot.liabilitiesMinor != 0 {
                    Text("부채 " + Won.abbreviated(
                        Money(minorUnits: snapshot.liabilitiesMinor, currency: .krw), suffix: "원"))
                        .font(.figure(11))
                        .foregroundStyle(Color.faint)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Won.abbreviated(
                    Money(minorUnits: snapshot.netWorthMinor, currency: .krw), suffix: "원"))
                    .font(.figure(13.5, weight: .medium))
                    .foregroundStyle(Color.ink)
                if let previous {
                    let delta = Money(minorUnits: snapshot.netWorthMinor - previous.netWorthMinor, currency: .krw)
                    Text(delta.isZero ? "변동 없음" : Won.compact(delta, sign: .always))
                        .font(.figure(11))
                        .foregroundStyle(delta.isZero ? Color.faint : delta.isNegative ? Color.loss : Color.gain)
                }
            }
        }
    }

    // MARK: - 저장

    private func save(_ draft: PastRecordDraft) {
        let anchor = ReviewWeek.anchor(for: draft.date)

        // 같은 주에 이미 기록이 있으면 덮어쓴다. 주차가 궤적의 키라서
        // 한 주에 점이 둘이면 선이 꺾여 보인다.
        let snapshot = snapshots.first { ReviewWeek.isSameWeek($0.weekAnchor, anchor) }
            ?? {
                let new = Snapshot(context: context, weekAnchor: anchor, netWorthMinor: 0,
                                   investableMinor: 0, liabilitiesMinor: 0)
                return new
            }()

        // **구성원별 줄을 비례로 맞춘다** (97번, A6). 총액만 고치면 줄의 합이
        // 총액과 어긋나 점검 완료 화면과 구성원 궤적이 다른 말을 한다.
        let lines = snapshot.sortedLines
        let oldTotal = snapshot.netWorthMinor
        if !lines.isEmpty, oldTotal != 0, oldTotal != draft.netWorthMinor {
            var assigned = 0
            for (index, line) in lines.enumerated() {
                let isLast = index == lines.count - 1
                // 정수로만 센다 (ADR-0003). 비중을 먼저 내도 곱셈이 먼저 넘칠 수
                // 있어 `SafeMath.share` 를 쓴다 (159번).
                let shareBP = SafeMath.share(line.valueMinor, times: 10_000, over: oldTotal)
                let scaled = isLast
                    ? draft.netWorthMinor - assigned
                    : SafeMath.share(draft.netWorthMinor, times: shareBP, over: 10_000)
                line.valueMinor = scaled
                assigned += scaled
            }
        }

        snapshot.netWorthMinor = draft.netWorthMinor
        snapshot.investableMinor = draft.investableMinor
        snapshot.liabilitiesMinor = draft.liabilitiesMinor

        // 점검 기록도 함께 남긴다. 없으면 "기록한 주" 수와 궤적의 점 개수가
        // 어긋나고, 다음 주간 점검이 직전 값을 못 찾아 증감이 0으로 나온다.
        let session = sessions.first { ReviewWeek.isSameWeek($0.weekAnchor, anchor) }
            ?? {
                let new = ReviewSession(context: context, weekAnchor: anchor, totalCount: 0)
                return new
            }()

        session.completedAt = session.completedAt ?? draft.date
        // **새로 만든 점검 기록만 "총액만"** (199번 A3). 예전에는 저장할 때마다 붙여서, 주간 점검으로
        // 끝낸 주를 여기서 고치면 "총액만 기록한 주" 가 되어 회고의 총액만 주 수가 늘고, 이번 주라면
        // 종목 값과 맞추기(`ThisWeekReconcile`)도 멈췄다.
        if session.totalCount == 0 && session.enteredCount == 0 { session.isTotalOnly = true }
        session.totalValueMinor = draft.netWorthMinor
        session.previousTotalValueMinor = snapshots
            .filter { $0.weekAnchor < anchor }
            .max { $0.weekAnchor < $1.weekAnchor }?
            .netWorthMinor ?? 0
    }

    private func delete(_ snapshot: Snapshot) {
        let anchor = snapshot.weekAnchor
        context.delete(snapshot)
        for session in sessions where ReviewWeek.isSameWeek(session.weekAnchor, anchor) && session.isTotalOnly {
            context.delete(session)
        }
    }
}

/// 시트로 넘기는 편집용 값. `@Model` 을 시트 상태로 들고 다니지 않는다.
struct PastRecordDraft: Identifiable {
    let id = UUID()
    var date: Date
    var netWorthMinor: Int
    var investableMinor: Int
    var liabilitiesMinor: Int
    let isNew: Bool
    /// 그 주의 구성원별 금액 — 보기만 한다. 총액을 고치면 저장할 때 비례로 따라간다 (97번).
    var memberLines: [(name: String, valueMinor: Int)] = []

    init() {
        // 지난 토요일. 오늘 날짜로 열어 두면 이번 주 점검과 헷갈린다.
        self.date = ReviewWeek.anchor(for: Date.now.addingTimeInterval(-7 * 86_400))
        self.netWorthMinor = 0
        self.investableMinor = 0
        self.liabilitiesMinor = 0
        self.isNew = true
    }

    init(_ snapshot: Snapshot) {
        self.date = snapshot.weekAnchor
        self.netWorthMinor = snapshot.netWorthMinor
        self.investableMinor = snapshot.investableMinor
        self.liabilitiesMinor = snapshot.liabilitiesMinor
        self.isNew = false
        self.memberLines = snapshot.sortedLines.map { ($0.memberName.isEmpty ? "이름 없음" : $0.memberName, $0.valueMinor) }
    }
}

struct PastRecordEditView: View {
    @State var draft: PastRecordDraft
    let onSave: (PastRecordDraft) -> Void
    @Environment(\.dismiss) private var dismiss

    /// 열 때의 총액. 지금 총액과 다르면 구성원별을 비례로 미리 보여 준다.
    private var originalTotal: Int { draft.memberLines.reduce(0) { $0 + $1.valueMinor } }

    private func scaled(_ value: Int) -> Int {
        guard originalTotal != 0, draft.netWorthMinor != originalTotal else { return value }
        let shareBP = SafeMath.share(value, times: 10_000, over: originalTotal)
        return SafeMath.share(draft.netWorthMinor, times: shareBP, over: 10_000)
    }

    private var scaleNote: String {
        originalTotal != 0 && draft.netWorthMinor != originalTotal
            ? "총액을 고쳐서 같은 비율로 따라 바뀐 값입니다. 저장하면 이렇게 남습니다."
            : "주간 점검이 남긴 분해입니다. 총액을 고치면 같은 비율로 따라 바뀝니다."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // 날짜 칸 (216번) — 오늘 뒤는 못 고른다(지난 기록).
                    DateField("시점", date: $draft.date, latest: .now)
                        // **있던 기록의 날짜는 못 옮긴다** (199번 A3). 옮기면 원래 주의 기록은 그대로 남고
                        // 새 주에 하나가 더 생겼다(또는 남의 주를 덮었다). 옮기려면 지우고 새로 넣는다.
                        .disabled(!draft.isNew)
                } footer: {
                    Text(draft.isNew
                         ? "그 주 토요일 기준으로 저장됩니다. 같은 주에 이미 기록이 있으면 덮어씁니다."
                         : "있던 기록의 날짜는 바꿀 수 없습니다. 다른 주로 옮기려면 이 기록을 지우고 새로 넣으세요.")
                }

                Section {
                    MoneyField(title: "순자산", minorUnits: $draft.netWorthMinor)
                } footer: {
                    Text("부채를 뺀 값입니다. 궤적의 '실제 기록' 선이 이 숫자를 잇습니다.")
                }

                Section {
                    MoneyField(title: "투자자산", minorUnits: $draft.investableMinor)
                    MoneyField(title: "부채", minorUnits: $draft.liabilitiesMinor)
                } header: {
                    Text("선택")
                } footer: {
                    Text("몰라도 됩니다. 0으로 두면 그 시점의 비중 분석만 비어 있고 궤적은 그대로 그려집니다.")
                }

                // **구성원별은 보기만** (109번). 주간 점검이 남긴 분해다. 총액을
                // 고치면 저장할 때 같은 비율로 따라 바뀐다 — 여기서 미리 보여 준다.
                if !draft.memberLines.isEmpty {
                    Section {
                        ForEach(Array(draft.memberLines.enumerated()), id: \.offset) { _, line in
                            LabeledContent(line.name) {
                                Text(Won.abbreviated(Money(minorUnits: scaled(line.valueMinor), currency: .krw), suffix: "원"))
                                    .font(.figure(13))
                            }
                        }
                    } header: {
                        Text("구성원별")
                    } footer: {
                        Text(scaleNote)
                    }
                }
            }
            // 넓은 화면에서 라벨과 값이 양 끝으로 벌어지지 않게 (161번).
            .readableWidth()
            .navigationTitle(draft.isNew ? "지난 기록 추가" : "지난 기록")
            .navigationBarTitleDisplayMode(.inline)
            // 금액 칸의 `만 · 억 · 완료` 띠 (152번 3-1).
            .moneyKeyboardBar()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("저장") {
                        // 커서가 있는 칸의 마지막 글자를 먼저 쓴다 (199번 A3). 예전에는 키보드를 둔 채
                        // 누르면 손 떼기 전의 값이 저장됐다 — 마지막에 고친 순자산 · 부채가 빠졌다.
                        MoneyKeyboard.shared.commitActive()
                        onSave(draft)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(draft.netWorthMinor == 0)
                }
            }
        }
    }
}
