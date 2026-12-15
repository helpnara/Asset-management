import Core
import CoreData
import SwiftUI

struct MemberEditView: View {
    @ObservedObject var member: Member
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    /// 방금 만든 것인가 — 취소하면 지운다 (104번).
    var isNew = false
    @State private var snapshot: EditSnapshot?
    /// `취소` 를 눌렀다 — 손잡이의 남은 초안을 쓰지 않는다 (192번 C).
    @State private var isCancelled = false

    /// 열었을 때의 이름. 닫을 때 견줘서 **추가인지 이름 변경인지** 가린다
    /// (docs/08-feedback.md 29번). 만들자마자 기록하면 취소한 것까지 남는다.
    @State private var nameOnOpen: String?

    /// **월 적립을 사람마다 나눠 넣는가** (241번). 계획 탭의 `구성원별로 나눠 넣기` 가 꺼져 있으면 궤적 · 저축률 ·
    /// 구성원 몫 모두 계획의 `매월 적립` 한 칸을 쓰고 아래 두 칸은 읽지 않는다(`Plan.effectiveMonthlyContribution`).
    /// 예전에는 꺼져 있어도 칸이 그대로 보이고 바닥글이 "궤적에는 합계가 쓰이고" 라고 해, 적은 값이 조용히 버려졌다.
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    private var splitsByMember: Bool { Plan.primary(plans)?.usesMemberContributions ?? false }

    private let birthYears = 1930...Calendar.app.component(.year, from: .now)

    /// 폼이 보여 주는 은퇴 목표 **연도** — 적어 둔 나이를 그대로 더한 값이다.
    ///
    /// `Member.retirementYear` 를 쓰지 않는 것에 이유가 있다. 그쪽은 이미 지난
    /// 해를 올해로 **끌어올려** 돌려준다(과거로 은퇴시킬 수 없으니 궤적에는 그게
    /// 맞다). 그 값을 폼에 그대로 물리면 내려도 올해에서 안 내려가는 스테퍼가
    /// 된다 — 폼은 **적어 둔 것을 그대로** 보여 준다.
    private var enteredRetirementYear: Int {
        member.isGone ? 0 : member.birthYear + member.targetRetirementAge
    }

    /// 은퇴 목표 연도. 저장은 나이로 한다 (151번 A-1).
    private var retirementYear: Binding<Int> {
        Binding(
            get: { enteredRetirementYear },
            // 생년보다 앞선 해로는 못 간다. 스테퍼의 범위가 이미 막지만
            // 생년을 나중에 고치는 경우가 있어 여기서도 접는다.
            set: {
                guard !member.isGone else { return }
                member.targetRetirementAge = max(0, $0 - member.birthYear)
                // **가족 대표면 계획의 은퇴 연도가 따라온다** (168번).
                if isFamilyHead {
                    Plan.primary(context.all(Plan.self))?
                        .adoptRetirementYear(fromHeadOf: context.all(Member.self))
                }
            }
        )
    }

    /// 이 사람이 가족 대표(구성원 순서의 맨 위)인가. 계획 탭의 은퇴 목표가
    /// 이 사람의 것을 따른다.
    private var isFamilyHead: Bool {
        context.all(Member.self).familyHead?.objectID == member.objectID
    }

    /// 올해부터 생년 + 90년까지. 적어 둔 값이 이미 그보다 앞서 있으면
    /// 아래쪽을 거기까지 넓힌다 — 범위 밖 값이 들어간 스테퍼는 조작이 막힌다.
    private var retirementYearRange: ClosedRange<Int> {
        let thisYear = Calendar.app.component(.year, from: .now)
        let lower = min(thisYear, enteredRetirementYear)
        let upper = max(member.birthYear + 90, lower + 1)
        return lower...upper
    }

    /// 구성원 삭제는 이 앱에서 가장 크게 지우는 일이다 — 계좌와 종목이
    /// cascade 로 전부 딸려 간다. 몇 개가 사라지는지 세어서 적는다.
    private var memberDeleteWarning: String {
        let accounts = member.sortedAccounts.count
        let holdings = member.sortedAccounts.reduce(0) { $0 + $1.sortedHoldings.count }
        guard accounts > 0 else { return "되돌릴 수 없습니다." }
        return "계좌 \(accounts)개와 종목 \(holdings)개, 적어 온 평가액이 모두 함께 사라집니다. 되돌릴 수 없습니다."
    }

    var body: some View {
        // 지운 객체를 시트가 내려가며 한 번 더 그리다 죽지 않게 (189번).
        if member.isGone {
            Color.clear
        } else {
            editor
        }
    }

    @ViewBuilder private var editor: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("이름 (나 · 배우자 · 아이 …)", text: $member.name)
                    // 힌트에 `2022년생` 이 있었는데 바로 아래가 생년월이라 겹쳤다 (151번).
                    TextField("설명 (본인 · 첫째 …)", text: $member.roleNote)
                }

                Section {
                    // 해 · 달 칸 하나 (216번) — 칩을 누르면 열두 달(제목을 누르면 열두 해), 달을 누르는 순간 닫힌다.
                    // 예전에는 해 · 달이 따로 돌림판이었다.
                    YearMonthField(title: "태어난 해 · 달", year: $member.birthYear, month: $member.birthMonth,
                                   years: birthYears)
                    // **시점은 연도로 받는다** (151번 A-1). 계획 탭 · 은퇴 후 소득 ·
                    // 마일스톤이 전부 연도 스테퍼인데 여기만 나이였다. 바로 위가
                    // `1990년` 인데 아래가 `65세` 라 읽는 사람이 둘을 섞었다.
                    //
                    // 저장하는 값은 그대로 **나이**다 (`targetRetirementAge`) —
                    // 연도에서 생년을 빼서 적는다. 스키마를 건드리지 않으려는 것도
                    // 있지만, 생년을 고치면 은퇴 연도가 따라 움직이는 것이 옳다.
                    // 모델에 바로 묶지 않는다 — 대표면 한 칸마다 계획과 궤적이 다시
                    // 굴렀다. 손을 멈춘 뒤 한 번 쓴다 (192번 C).
                    DeferredStepper(value: retirementYear, range: retirementYearRange,
                                    isLive: { !isCancelled && !member.isGone }) { year in
                        // Text("...\(정수)...") 는 로케일 포맷을 먹여 "2,055년" 이 된다.
                        Text(verbatim: "은퇴 목표 \(year)년 (\(max(0, year - member.birthYear))세)")
                    }
                } header: {
                    Text("나이")
                } footer: {
                    Text(isFamilyHead
                         ? "이 사람은 가족 대표입니다. 여기 적은 은퇴 목표가 계획 탭의 은퇴 목표(가족 전체의 궤적)가 됩니다."
                         : "가족 전체의 궤적은 계획 탭의 은퇴 연도(가족 대표의 것)를 쓰고, 이 사람의 궤적과 1페이지 카드는 여기 적은 연도를 씁니다.")
                }

                Section {
                    // `세적` 은 세무 용어라 낯설다 (151번 A-2). 뜻은 그대로 두고
                    // 말만 바꾼다 — 이 칸이 하는 일은 PFIC 경고 하나뿐이고,
                    // 그것을 가르는 것은 국적이 아니라 **납세 의무**다.
                    Picker("세금 신고하는 나라", selection: $member.taxResidency) {
                        ForEach(TaxResidency.allCases) { Text($0.label).tag($0) }
                    }
                } header: {
                    Text("세금")
                } footer: {
                    if member.taxResidency.isSubjectToPFIC {
                        Text("국적이 아니라 세금 신고 의무가 있는 나라입니다. 미국이 들어가면 한국 상장 ETF는 PFIC로 분류되어 세금이 불리합니다 — 해당 종목에 경고를 표시합니다.")
                    } else {
                        Text("국적이 아니라 세금 신고 의무가 있는 나라입니다. 미국이 들어가면 한국 상장 ETF에 PFIC 경고가 붙습니다.")
                    }
                }

                if splitsByMember {
                    Section {
                        MoneyField(title: "월 적립 (본인 부담)",
                                   minorUnits: $member.monthlyContributionMinor)
                        MoneyField(title: "회사 매칭", minorUnits: $member.employerMatchMinor)
                    } header: {
                        Text("월 적립")
                    } footer: {
                        Text("궤적에는 합계가 쓰이고, 저축률 진단에는 본인 부담만 씁니다. 회사가 넣어 주는 돈을 내 저축으로 세면 저축률이 실제보다 높게 나옵니다.")
                    }
                } else {
                    Section {
                        Text("지금은 계획 탭의 매월 적립 한 칸(가족 합계)을 씁니다.")
                            .font(.scaled(13))
                            .foregroundStyle(Color.muted)
                    } header: {
                        Text("월 적립")
                    } footer: {
                        Text("사람마다 나눠 적으려면 계획 탭에서 구성원별로 나눠 넣기를 켜세요. 켜면 여기에 본인 부담과 회사 매칭을 적습니다.")
                    }
                }

                Section {
                    MoneyField(title: "월급 (세후)", minorUnits: $member.monthlySalaryMinor)
                    MoneyField(title: "기타 수입", minorUnits: $member.otherIncomeMinor)
                } header: {
                    Text("월 소득")
                } footer: {
                    Text("가족 전체의 합계가 소득 대비 투자 비중 진단(권장 10% 이상)과 궤적에 쓰입니다. 진단 기준 화면에는 이 합계와 누가 얼마인지가 보입니다 — 고치는 곳은 여기 하나입니다.")
                }

                Section {
                    MultilineField(placeholder: "자세한 내용", text: $member.note)
                } header: {
                    Text("메모")
                } footer: {
                    Text("한도·재검토 시점처럼 그 사람에게만 걸리는 것을 적습니다. 1페이지 구성원 카드에 `※` 로 나갑니다.")
                }

                Section {
                    // **색은 색으로 고른다** (151번, 2026-09-17 사용자). 예전에는
                    // `첫째 색 · 둘째 색` 이라는 이름을 붙여 고르게 했는데, 그 이름이
                    // 뜻하는 것이 없어 무엇을 고르는지 알 수 없었다.
                    HStack(spacing: 14) {
                        ForEach(0..<Color.memberPalette.count, id: \.self) { index in
                            Button {
                                member.colorIndex = index
                            } label: {
                                Circle()
                                    .fill(Color.member(index))
                                    .frame(width: Font.scaledLength(28),
                                           height: Font.scaledLength(28))
                                    .overlay {
                                        Circle()
                                            .strokeBorder(Color.ink,
                                                          lineWidth: member.colorIndex == index ? 2.5 : 0)
                                            .padding(-4)
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(index + 1)번째 색")
                            .accessibilityAddTraits(member.colorIndex == index ? [.isSelected] : [])
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("표시 색")
                } footer: {
                    Text("궤적 · 회고 · 1페이지에서 이 사람을 가리키는 색입니다.")
                }
                if !isNew {
                    Section {
                        DeleteButton("\(member.name.isEmpty ? "이 구성원" : member.name) 을(를) 삭제할까요?",
                                     consequence: memberDeleteWarning) {
                            ChangeLogger.structureChanged(
                                member.name.isEmpty ? "이름 없음" : member.name,
                                "구성원을 삭제했습니다", in: context
                            )
                            nameOnOpen = nil          // 지운 것을 또 기록하지 않는다
                            context.delete(member)
                            dismiss()
                        }
                    }
                }
            }
            // 넓은 화면에서 라벨과 값이 양 끝으로 벌어지지 않게 (161번).
            .readableWidth()
            .navigationTitle("구성원")
            .navigationBarTitleDisplayMode(.inline)
            // 금액 칸의 `만 · 억 · 완료` 띠 (152번 3-1).
            .moneyKeyboardBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { cancel() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("완료") { dismiss() }.fontWeight(.semibold)
                }
            }
            .onAppear {
                if nameOnOpen == nil { nameOnOpen = member.name }
                if snapshot == nil { snapshot = EditSnapshot(of: member) }
            }
            .onDisappear { dropIfEmptyNew(); logChange() }
            // 대표의 생년이 바뀌면 은퇴 연도(생년 + 나이)도 바뀐다 — 계획이 따라온다 (168번).
            .onChange(of: member.birthYear) { _, _ in
                guard isFamilyHead else { return }
                Plan.primary(context.all(Plan.self))?
                    .adoptRetirementYear(fromHeadOf: context.all(Member.self))
            }
        }
    }

    /// 열 때 값으로 되돌리고 닫는다. 새로 만든 것이면 지운다 (104번).
    private func cancel() {
        MoneyKeyboard.shared.discardActive()
        isCancelled = true
        nameOnOpen = nil
        if isNew {
            context.delete(member)
        } else {
            snapshot?.restore(to: member)
            // 대표의 은퇴 목표를 되돌렸으면 계획도 되돌린다 (192번 C). 고치는 동안
            // 계획이 따라왔으므로, 되돌리지 않으면 계획만 바뀐 채 남는다.
            if isFamilyHead {
                Plan.primary(context.all(Plan.self))?
                    .adoptRetirementYear(fromHeadOf: context.all(Member.self))
            }
        }
        dismiss()
    }

    /// **새로 만들다 그냥 닫으면 빈 것을 남기지 않는다** (199번 C9). `+` 를 누르는 순간 만들어 두므로
    /// 쓸어내려 닫으면 이름 없는 빈 항목이 남아 목록 · 점검 큐에 끼었다.
    private func dropIfEmptyNew() {
        guard isNew, !member.isGone,
              member.name.trimmingCharacters(in: .whitespaces).isEmpty,
              member.sortedAccounts.isEmpty else { return }
        context.delete(member)
    }

    private func logChange() {
        // 지웠으면 남길 변경이 없다 (189번). 저장된 뒤 읽으면 값이 비어 엉뚱한 이력이 남는다.
        guard !member.isGone, let before = nameOnOpen else { return }
        let after = member.name
        if before.isEmpty, !after.isEmpty {
            ChangeLogger.structureChanged(after, "구성원을 추가했습니다", in: context)
        } else if !before.isEmpty, before != after, !after.isEmpty {
            ChangeLogger.structureChanged(after, "이름을 \(before) 에서 바꿨습니다", in: context)
        }
    }
}

struct AccountEditView: View {
    /// `취소` 를 눌렀다 — 퍼센트 손잡이가 250ms 뒤에 늦게 쓰지 않게 (199번 A2).
    @State private var isCancelled = false
    @ObservedObject var account: Account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    /// 방금 만든 것인가 — 취소하면 지운다 (104번).
    var isNew = false
    /// 새 계좌에서 이름으로 미리 고른 종류와 처음 종류 (274번).
    @State private var autoKind: AccountKind?
    @State private var baseKind: AccountKind?
    @State private var snapshot: EditSnapshot?
    @Environment(\.self) private var environment
    @Fetched(sort: \Member.sortIndex) private var members: [Member]

    /// 열었을 때의 이름. 쓰임은 `MemberEditView` 와 같다.
    @State private var nameOnOpen: String?

    var body: some View {
        // 지운 객체를 시트가 내려가며 한 번 더 그리다 죽지 않게 (189번).
        if account.isGone {
            Color.clear
        } else {
            editor
        }
    }

    @ViewBuilder private var editor: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("계좌 이름", text: $account.name)
                    TextField("기관 (○○증권 · ○○은행 …)", text: $account.institution)
                    Picker("종류", selection: $account.kind) {
                        ForEach(AccountKind.allCases) { Text($0.label).tag($0) }
                    }
                    // **이름이 다른 종류를 말하면 한 줄과 `바꾸기`** (274번). 새 계좌는 이름을 적는 대로 미리 고른다.
                    if let mismatch = NameClassifier.accountMismatch(name: account.name, kind: account.kind),
                       let suggested = AccountKind.allCases.first(where: { $0.label == mismatch.suggested }) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("이름으로 보면 \(mismatch.suggested) 계좌 같습니다. 일부러 그렇게 정했으면 그대로 두세요.")
                                .font(.scaled(12.5))
                                .foregroundStyle(Color.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 6)
                            Button("바꾸기") { account.kind = suggested }
                                .buttonStyle(.borderless)
                                .font(.scaled(13, weight: .semibold))
                        }
                    }
                } footer: {
                    // 겹칠 때는 **왜 완료를 못 누르는지**를 입력칸 바로 아래 적는다.
                    // 다 적은 뒤 경고창으로 튕겨내지 않는다 (30번).
                    if isDuplicate {
                        Text("이미 같은 이름·기관의 계좌가 있습니다. 이름이나 기관을 다르게 적어 주세요.")
                            .foregroundStyle(Color.loss)
                    } else {
                        Text(accountFooter)
                    }
                }

                // **다른 구성원에게 옮기기** (94번, B5). 지우고 다시 만들면 이력이
                // 끊긴다. 내가 고칠 수 있는 구성원 사이에서만.
                if members.filter({ environment.mayEdit($0) }).count > 1 {
                    Section {
                        Picker("소유자", selection: ownerBinding) {
                            ForEach(members.filter { environment.mayEdit($0) }) { member in
                                Text(member.name.isEmpty ? "이름 없음" : member.name).tag(member.id)
                            }
                        }
                    } header: {
                        Text("소속")
                    } footer: {
                        Text("계좌와 그 안의 종목이 통째로 옮겨집니다. 적어 온 값은 그대로입니다.")
                    }
                }

                // 한도가 있는 계좌에만 나타난다. 일반 위탁 계좌에 한도 칸을 두면
                // 채워야 할 것이 있는 것처럼 읽힌다.
                if account.kind.hasContributionLimit {
                    Section {
                        // **`올해 납입액` 칸은 여기서 뺐다** (239번). 267번에 `진단 기준 → 세제혜택 계좌` 의 `올해 넣은 돈` 으로
                        // 다시 받는다 — 한도 · 남은 금액 · 채우는 순서가 한자리에 있는 곳. 한 칸은 한 곳에서만 적는다.
                        MoneyField(title: "연간 한도", minorUnits: $account.annualLimitMinor)
                    } header: {
                        Text("연간 한도")
                    } footer: {
                        Text("자산 진단의 한도 합계에 씁니다. 올해 넣은 돈은 자산 진단 → 진단 기준 바꾸기 → 세제혜택 계좌에 적습니다 — 한도에 닿으면 이 계좌에 `한도 채움` 띠지가 붙습니다. 자산 진단이 10월부터 연말까지 채우는 순서대로 챙기라고 알려 드립니다. 이 앱은 세법을 따라가지 않습니다 — 한도가 바뀌면 직접 고치세요.")
                    }
                }

                // **세 든 집** — 전월세보증금 계좌에만. 월세 적정성 진단의 입력이다
                // (docs/05-roadmap.md 마지막 묶음 2).
                if account.kind == .leaseDeposit {
                    Section {
                        MoneyField(title: "집 매매가", minorUnits: $account.purchasePriceMinor)
                        MoneyField(title: "월세 (전세면 0)", minorUnits: $account.monthlyRentMinor)
                    } header: {
                        Text("세 든 집")
                    } footer: {
                        Text("연 월세가 매매가의 5% 이내면 적정으로 봅니다. 자산 진단의 '월세 적정성' 이 이 두 값으로 판단합니다. 매매가는 비슷한 집의 최근 실거래가를 적으면 됩니다.")
                    }
                }

                // **만기** — 모델에는 2차부터 있었는데 적을 자리가 없었다
                // (docs/08-feedback.md 28번). 1페이지 푸터와 할 일이 이걸 읽는다.
                Section {
                    Toggle("만기가 있다", isOn: hasMaturity)
                    if account.maturesOn != nil {
                        DateField("만기일", date: maturityDate)
                    }
                } header: {
                    Text("만기")
                } footer: {
                    Text(maturityFooter)
                }

                Section {
                    Toggle("따로 정한 수익률이 있다", isOn: hasOwnReturn)
                    if account.expectedReturnBP != nil {
                        PercentStepper(title: "연 기대수익률", basisPoints: ownReturnBP,
                                       range: 0...2_000, step: 25,
                                       isLive: { !isCancelled && !account.isGone })
                    } else {
                        LabeledContent("연 기대수익률") {
                            Text("계획의 \(account.kind.returnProfile.label) 값을 따름")
                                .font(.scaled(12))
                                .foregroundStyle(Color.muted)
                        }
                    }
                } header: {
                    Text("기대수익률")
                } footer: {
                    Text(returnFooter)
                }

                if !isNew {
                    Section {
                        DeleteButton("\(account.name.isEmpty ? account.kind.label : account.name) 을(를) 삭제할까요?",
                                     consequence: accountDeleteWarning) {
                            ChangeLogger.structureChanged(
                                logSubject,
                                "계좌를 삭제했습니다 (종목 \(account.sortedHoldings.count)개 포함)",
                                in: context
                            )
                            nameOnOpen = nil
                            context.delete(account)
                            dismiss()
                        }
                    }
                }
            }
            // 넓은 화면에서 라벨과 값이 양 끝으로 벌어지지 않게 (161번).
            .readableWidth()
            .navigationTitle("계좌")
            .navigationBarTitleDisplayMode(.inline)
            // 금액 칸의 `만 · 억 · 완료` 띠 (152번 3-1).
            .moneyKeyboardBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { cancel() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("완료") { dismiss() }
                        .fontWeight(.semibold)
                        .disabled(isDuplicate)
                }
            }
            // 잠근 완료 버튼을 쓸어내려 빠져나가면 잠근 의미가 없다.
            .interactiveDismissDisabled(isDuplicate)
            .onAppear {
                if nameOnOpen == nil { nameOnOpen = account.name }
                if snapshot == nil { snapshot = EditSnapshot(of: account) }
                if isNew, autoKind == nil { baseKind = account.kind; autoKind = account.kind }
            }
            .onChange(of: account.name) { _, _ in prefillKindFromName() }
            .onDisappear { dropIfEmptyNew(); logChange() }
        }
    }

    private var logSubject: String {
        let owner = account.owner?.name ?? ""
        let name = account.name.isEmpty ? account.kind.label : account.name
        return owner.isEmpty ? name : "\(owner) · \(name)"
    }

    /// **새 계좌는 이름을 적는 대로 종류를 미리 고른다** (274번) — `주택청약…` → 예적금 · 현금, `IRP` → IRP.
    /// 사람이 종류를 직접 고르면(지금 종류 ≠ 미리 고른 종류) 멈춘다. 단서가 사라지면 처음 종류로 돌린다.
    private func prefillKindFromName() {
        guard isNew, !account.isGone, let auto = autoKind, account.kind == auto, let base = baseKind else { return }
        let next = NameClassifier.accountKind(forAccount: account.name)?.0 ?? base
        guard next != account.kind else { return }
        account.kind = next
        autoKind = next
    }

    /// 새로 만들다 그냥 닫으면 빈 것을 남기지 않는다 (199번 C9).
    private func dropIfEmptyNew() {
        guard isNew, !account.isGone,
              account.name.trimmingCharacters(in: .whitespaces).isEmpty,
              account.sortedHoldings.isEmpty else { return }
        context.delete(account)
    }

    private func logChange() {
        // 지웠으면 남길 변경이 없다 (189번). 저장된 뒤 읽으면 값이 비어 엉뚱한 이력이 남는다.
        guard !account.isGone, let before = nameOnOpen else { return }
        let after = account.name
        if before.isEmpty, !after.isEmpty {
            ChangeLogger.structureChanged(logSubject, "계좌를 추가했습니다", in: context)
        } else if !before.isEmpty, before != after, !after.isEmpty {
            ChangeLogger.structureChanged(logSubject, "이름을 \(before) 에서 바꿨습니다", in: context)
        }
    }

    /// 같은 사람 밑에 이름·기관이 같은 계좌가 이미 있나 (30번, 정책 B).
    ///
    /// 한 사람의 계좌 목록에 `일반적립` 이 둘 있으면 어느 줄이 어느 계좌인지
    /// 알 수 없다. **기관이 다르면 막지 않는다** — 같은 성격의 적립을 증권사
    /// 두 곳에 나눠 두는 것은 자연스럽고, 기관은 이미 따로 적는 칸이다.
    private var isDuplicate: Bool { account.hasDuplicateSibling }

    /// **무엇이 함께 사라지는지 세어서 적는다.** "정말 삭제할까요?" 만으로는
    /// 계좌 하나를 지우는 줄 알고 종목 열 개를 잃는다.
    private var accountDeleteWarning: String {
        let count = account.sortedHoldings.count
        guard count > 0 else { return "되돌릴 수 없습니다." }
        return "이 계좌에 담긴 종목 \(count)개와 적어 온 평가액이 함께 사라집니다. 되돌릴 수 없습니다."
    }

    // 올해 납입액 칸은 239번에서 이 화면에서 뺐다 — 267번부터 진단 기준(`DiagnosticsCriteriaView.contributionRows`)에서 적는다.
    // 저장 칸(`annualContributionMinor` · `annualContributionYear`)은 CloudKit 에 올라가 있어 남기고 백업에도 싣는다.

    private func cancel() {
        MoneyKeyboard.shared.discardActive()
        isCancelled = true
        nameOnOpen = nil
        if isNew { context.delete(account) } else { snapshot?.restore(to: account) }
        dismiss()
    }

    private var ownerBinding: Binding<UUID> {
        Binding(
            get: { account.owner?.id ?? account.ownerID ?? UUID() },
            set: { id in
                guard let member = members.first(where: { $0.id == id }), member != account.owner else { return }
                let before = account.owner?.name ?? ""
                account.owner = member
                account.ownerID = member.id
                account.sortIndex = member.sortedAccounts.count
                ChangeLogger.structureChanged(
                    [member.name, account.weightLabel].filter { !$0.isEmpty }.joined(separator: " · "),
                    "계좌를 \(before.isEmpty ? "이름 없음" : before) 에서 옮겼습니다", in: context)
            }
        )
    }

    private var accountFooter: String {
        // 계좌 이름이 다른 종류를 말하면 — 위 칸 안의 한 줄과 `바꾸기` 가 맡는다 (274번).
        let base: String
        if account.kind.isLiability {
            base = "부채 계좌입니다. 총자산에서 뺍니다."
        } else if !account.kind.countsAsInvestable {
            base = "자산에는 넣지만 '투자자산 합계'와 국가 비중에서는 뺍니다. 전월세보증금·부동산·받을 돈이 여기 해당합니다."
        } else {
            base = "투자자산으로 셉니다."
        }
        // 금 · 리츠를 계좌 종류에서 찾다 못 찾는다 (272번, 엄마의 금 계좌).
        return base + " 금 · 원자재 · 리츠는 계좌 종류가 아니라 종목의 자산군에서 고릅니다."
    }

    /// 켜면 1년 뒤로 잡아 준다. 만기는 대개 몇 년 뒤라 오늘로 두면 매번 크게
    /// 돌려야 한다.
    private var hasMaturity: Binding<Bool> {
        Binding(
            get: { account.maturesOn != nil },
            set: { on in
                account.maturesOn = on
                    ? (Calendar.app.date(byAdding: .year, value: 1, to: .now) ?? .now)
                    : nil
            }
        )
    }

    private var maturityDate: Binding<Date> {
        Binding(
            get: { account.maturesOn ?? .now },
            set: { account.maturesOn = $0 }
        )
    }

    private var maturityFooter: String {
        guard let date = account.maturesOn else {
            return "ISA·예적금처럼 기한이 있는 계좌에 적습니다. 1페이지 푸터의 `임박한 만기` 와 할 일 목록이 이 날짜를 읽습니다."
        }
        let days = Calendar.app.dateComponents([.day], from: Calendar.app.startOfDay(for: .now),
                                                   to: Calendar.app.startOfDay(for: date)).day ?? 0
        if days < 0 { return "만기가 \(-days)일 지났습니다. 연장했다면 날짜를 새로 적어 주세요." }
        if days == 0 { return "오늘이 만기입니다." }
        return "\(days)일 남았습니다. 90일 안으로 들어오면 챙길 것 목록에 함께 뜹니다."
    }

    /// 계좌마다 수익률을 따로 적을 수 있어야 한다 — 예금은 상품마다 금리가 다르다.
    /// 비워 두면 계획의 프로필 값을 따른다 (docs/08-feedback.md 11번).
    private var hasOwnReturn: Binding<Bool> {
        Binding(
            get: { account.expectedReturnBP != nil },
            set: { account.expectedReturnBP = $0 ? 200 : nil }
        )
    }

    private var ownReturnBP: Binding<Int> {
        Binding(
            get: { account.expectedReturnBP ?? 0 },
            set: { account.expectedReturnBP = $0 }
        )
    }

    private var returnFooter: String {
        switch account.kind.returnProfile {
        case .investment:
            return "궤적에서 이 계좌의 돈이 자라는 속도입니다. 비워 두면 주식·ETF 는 계획의 연 기대수익률로, 채권·금·예수금은 계획의 자산군별 값으로 굴립니다. 여기 적으면 이 계좌의 모든 종목에 이 값이 걸립니다."
        case .lowYield:
            return "예적금·연금보험은 투자 수익률로 굴리지 않습니다. 금리가 바뀌면 여기서 고치세요."
        // 켜 두면 실제로 그 값이 쓰인다(`Plan` 의 계좌 수익률이 이긴다) — 바닥글이 토글 상태와 어긋나지 않게 (246번).
        case .realEstate:
            return !account.isGone && account.expectedReturnBP != nil
                ? "이 계좌는 위 값으로 굴립니다 — 계획의 부동산 상승률 대신 씁니다."
                : "부동산은 계획의 부동산 상승률을 따릅니다. 이 집만 다르게 보려면 위를 켜세요."
        case .fixed:
            return !account.isGone && account.expectedReturnBP != nil
                ? "켜 두어 위 값으로 굴립니다. 전월세보증금 · 받을 돈은 보통 자라지 않는 돈이라 끄고 둡니다."
                : "전월세보증금·받을 돈은 자라지 않는 돈으로 봅니다. 궤적에서 명목 그대로 남습니다."
        }
    }
}

struct HoldingEditView: View {
    /// `취소` 를 눌렀다 — 퍼센트 손잡이가 250ms 뒤에 늦게 쓰지 않게 (199번 A2).
    @State private var isCancelled = false
    @ObservedObject var holding: Holding
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context
    /// 방금 만든 것인가 — 취소하면 지운다 (104번).
    var isNew = false
    @State private var snapshot: EditSnapshot?
    /// 열 때의 평가액. 닫을 때 다르면 이력에 "값 변경" 으로 남긴다 (111번).
    @State private var valueOnOpen: Int?
    @Environment(\.self) private var environment
    @Fetched(sort: \Member.sortIndex) private var members: [Member]

    /// 열었을 때의 이름. 쓰임은 `MemberEditView` 와 같다.
    @State private var nameOnOpen: String?

    /// 지울 이유 한 줄을 담아 두는 그릇 (186번). **화면 몸체가 안 읽는 그릇**
    /// 이라야 목록이 통째로 다시 안 그려진다 (182번).
    @State private var pendingNoteDelete = PendingDelete<HoldingNote>()
    /// `왜 샀나` 에 적고 있는 글 (270번, 12-13 사용자: "종목에 왜 샀나를 입력해도 저장이 안되는 것 같은데").
    /// `담기` 를 안 누르고 `완료` · 끌어내리기로 닫으면 사라졌다 — 시트가 들고 있다가 닫힐 때 담는다(`취소` 는 버린다).
    @State private var reasonDraft = ""
    /// 새 종목에서 이름으로 미리 채운 분류 (272번). 지금 값이 이것과 같을 때만 다시 채운다 — 사람이 고르면 손대지 않는다.
    @State private var autoClass: AutoClass?

    /// **값은 주간 점검에서만 적는다** (145번). 여기서 고칠 수 있는 것은 둘뿐이다 —
    /// 한 번도 적힌 적 없는 종목의 **첫 값**, 그리고 점검 큐에 오지 않는 `고정` 주기.
    /// 열 때 정한다: 첫 값을 치는 순간 `lastEnteredAt` 이 찍히는데, 그때 칸이
    /// 읽기 전용으로 바뀌면 나머지 자리를 못 친다.
    @State private var valueEditableAtOpen: Bool?
    private var canEditValue: Bool { (valueEditableAtOpen ?? true) || holding.cadence == .fixed }

    /// CI 스크린샷이 `왜 샀나` 구역을 찍으러 내려갈 자리 (186 · 187번).
    /// 시트 맨 위만 찍혀서 정작 새 구역이 안 보이던 것을 고친다 — **원격
    /// 세션에서 화면을 보는 유일한 창이 이 사진들**이다.
    private static let reasonAnchor = "reason"

    var body: some View {
        // 지운 객체를 시트가 내려가며 한 번 더 그리다 죽지 않게 (189번).
        if holding.isGone {
            Color.clear
        } else {
            editor
        }
    }

    @ViewBuilder private var editor: some View {
        NavigationStack {
            ScrollViewReader { scroll in
            Form {
                Section {
                    Toggle("목표 비중이 있다", isOn: Binding(
                        get: { holding.targetWeightBP != nil },
                        set: { holding.targetWeightBP = $0 ? (holding.targetWeightBP ?? 1_000) : nil }
                    ))
                    if holding.targetWeightBP != nil {
                        PercentStepper(title: "목표 비중", basisPoints: Binding(
                            get: { holding.targetWeightBP ?? 0 },
                            set: { holding.targetWeightBP = $0 }
                        ), isLive: { !isCancelled && !holding.isGone })
                    }
                } header: {
                    Text("목표 비중")
                } footer: {
                    Text("이 계좌 안에서의 비중입니다 — 계좌 안 종목을 더해 100%. 자산군 · 지역 목표는 자산 탭 → 가족 총자산에서 정합니다. 정해 두면 매주 점검할 때 어긋난 종목에 배지가 뜹니다.")
                }

                Section {
                    TextField("종목 이름 (VOO · 삼성전자 …)", text: $holding.name)
                    if canEditValue {
                        // 자산 탭에서 고쳐도 이번 주 처음이면 직전 값이 기준값으로 (91번).
                        MoneyField(title: "평가액", minorUnits: Binding(
                            get: { holding.valueMinor },
                            set: {
                                guard $0 != holding.valueMinor else { return }
                                holding.rollBaselineIfNewWeek()
                                holding.valueMinor = $0
                            }
                        ))
                    } else {
                        // **값의 출입구는 주간 점검 하나다** (145번). 여기서는 보기만 하고,
                        // 고치려면 점검을 열어 이 줄에서 적는다.
                        LabeledContent("평가액") {
                            Text(Won.full(holding.value))
                                .font(.figure(15))
                                .foregroundStyle(Color.ink)
                        }
                        Button {
                            openReviewHere()
                        } label: {
                            Label("이번 주 점검에서 고치기", systemImage: "checklist")
                        }
                    }
                } footer: {
                    // 해외 종목을 달러로 적어 넣으면 합계가 조용히 1,400배 틀린다.
                    // 다중 통화(환율 직접 입력)는 M5 이고, 그전까지는 여기서 못을 박는다.
                    //
                    // 문자열 변수를 넘기면 Text 가 마크다운을 해석하지 않아 별표가 그대로 보인다.
                    // 굵게 쓰려면 리터럴이어야 하므로 분기를 문자열이 아니라 뷰로 나눈다.
                    if !canEditValue {
                        Text("평가액은 주간 점검에서만 적습니다. 값의 출입구가 하나여야 지난주 대비 증감과 주별 기록이 어긋나지 않습니다. 지금 고치려면 위 버튼으로 이번 주 점검을 열어 이 줄에서 적으세요.")
                    } else if holding.listingCountryCode == "KR" {
                        Text("시세를 가져오지 않습니다. 매주 직접 적어 넣는 이 숫자가 기준입니다.")
                    } else {
                        Text("시세를 가져오지 않습니다. 해외 종목도 원화로 환산한 금액을 적어 주세요. 이 앱의 모든 금액은 원화입니다.")
                    }
                }

                Section {
                    // **계좌가 자산군을 좁히고, 자산군이 상품 종류를 좁힌다**
                    // (docs/08-feedback.md 50번). 저장된 값이 목록 밖이면 목록에
                    // 남긴다 — 없으면 피커가 빈 칸으로 보인다.
                    Picker("자산군", selection: $holding.assetClass) {
                        ForEach(assetClassChoices) { Text($0.label).tag($0) }
                    }
                    Picker("상품 종류", selection: $holding.instrumentType) {
                        ForEach(instrumentChoices) { Text($0.label).tag($0) }
                    }
                    Picker("상장 국가", selection: $holding.listingCountryCode) {
                        Text("한국").tag("KR")
                        Text("미국").tag("US")
                        Text("기타").tag("XX")
                    }
                    // **투자 국가** (273번) — 돈이 걸린 나라. 지역 비중 · 국가 배분이 이것을 읽는다.
                    // 나라를 묻지 않는 자산군(금 · 현금성 · 암호화폐 · 보험)에는 보이지 않는다.
                    if !NameClassifier.nationless(holding.assetClass) {
                        Picker("투자 국가", selection: Binding(
                            get: { holding.isGone ? "KR" : holding.investmentCountry },
                            set: { if !holding.isGone { holding.investmentCountry = $0 } }
                        )) {
                            Text("한국").tag("KR")
                            Text("미국").tag("US")
                            Text("기타 · 여러 나라").tag("XX")
                        }
                    }
                    // **이름으로 보면** (272번) — 이름의 단서와 분류가 다르면 한 줄과 `바꾸기`.
                    if let fix = nameFix {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(fix.text)
                                .font(.scaled(12.5))
                                .foregroundStyle(Color.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 6)
                            if fix.canApply, environment.canEdit {
                                Button("바꾸기") { applyNameFix(fix) }
                                    .buttonStyle(.borderless)
                                    .font(.scaled(13, weight: .semibold))
                            }
                        }
                    }
                } header: {
                    Text("분류")
                } footer: {
                    Text(([classFooter, NameClassifier.nationless(holding.assetClass) ? "" : "상장 국가는 어느 시장에서 샀나(PFIC · 세금), 투자 국가는 돈이 어느 나라에 걸렸나(지역 비중 · 국가 배분)입니다 — TIGER 미국S&P500 은 상장 한국 · 투자 미국."]
                          .filter { !$0.isEmpty }).joined(separator: " "))
                }
                .onChange(of: holding.assetClass) { _, assetClass in
                    // 자산군을 바꿨는데 상품 종류가 안 맞으면 그 자산군의 기본으로.
                    if !assetClass.allowedInstrumentTypes.contains(holding.instrumentType) {
                        holding.instrumentType = assetClass.defaultInstrumentType
                    }
                    // 주식 · 채권 밖으로 옮기면 혼합형 비중은 뜻이 없다 — 안 보이는 값을 남기지 않는다 (258번).
                    if !MixedFund.canMix(assetClass), holding.equityShareBP != 0 {
                        holding.equityShareBP = 0
                    }
                }

                // **혼합형 펀드 · TDF** (258번, 모델 5판). 주식 · 채권 종목에서만 — 주식 비중을 적으면
                // 그만큼 주식, 나머지를 채권으로 나눠 센다(가족 자산 배분 자산군 · 주식 비중 진단 · 궤적 수익률).
                if MixedFund.canMix(holding.assetClass) {
                    Section {
                        Toggle("주식과 채권이 섞인 펀드", isOn: Binding(
                            get: { holding.equityShareBP > 0 },
                            set: { holding.equityShareBP = $0 ? 6_000 : 0 }
                        ))
                        if holding.equityShareBP > 0 {
                            PercentStepper(title: "주식 비중", basisPoints: Binding(
                                get: { holding.equityShareBP },
                                set: { holding.equityShareBP = $0 }
                            ), range: 500...9_500, step: 500, isLive: { !isCancelled && !holding.isGone })
                        }
                    } header: {
                        Text("혼합형 펀드")
                    } footer: {
                        Text(holding.equityShareBP > 0
                             ? "TDF · 자산배분형처럼 섞인 펀드입니다. 주식 \(holding.equityShareBP / 100)% · 채권 \(100 - holding.equityShareBP / 100)% 로 나눠 셉니다 — 가족 자산 배분의 자산군, 자산 진단의 주식 비중, 궤적의 수익률에. 비중은 운용사 안내(투자설명서 · 월간 운용보고서)의 주식 비중을 적으세요. TDF 는 해마다 주식이 줄어드니 가끔 고쳐 주세요."
                             : "TDF · 자산배분형처럼 주식과 채권이 섞인 펀드면 켜세요. 주식 비중만큼 주식, 나머지를 채권으로 나눠 셉니다.")
                    }
                }

                // **다른 계좌로 옮기기** (94번, B5). 내가 고칠 수 있는 구성원의
                // 계좌 사이에서만. 옮기면 자산군 제한도 그 계좌 기준이 된다.
                if movableAccounts.count > 1 {
                    Section {
                        Picker("계좌", selection: accountBinding) {
                            ForEach(movableAccounts, id: \.id) { account in
                                Text("\(account.owner?.name ?? "") · \(account.weightLabel)").tag(account.id)
                            }
                        }
                    } header: {
                        Text("소속")
                    } footer: {
                        Text("적어 온 값은 그대로 따라갑니다. 지우고 다시 만들면 이력이 끊기니 여기서 옮기세요.")
                    }
                }

                Section {
                    // **고르는 것은 둘** (278번) — 적립중 · 동결. 예전 값(신규 · 정리 완료)이 저장돼 있으면 그 종목에서만 남긴다.
                    Picker("상태", selection: $holding.status) {
                        ForEach(HoldingStatus.choices.contains(holding.status)
                                ? HoldingStatus.choices : HoldingStatus.choices + [holding.status]) {
                            Text($0.label).tag($0)
                        }
                    }
                    Picker("입력 주기", selection: $holding.cadence) {
                        ForEach(EntryCadence.allCases) { Text($0.label).tag($0) }
                    }
                } footer: {
                    Text(holding.status.meaning + " " + cadenceFooter)
                }

                if holding.violatesPFIC {
                    Section {
                        Label {
                            Text("미국 세적 구성원의 계좌에 한국 상장 ETF입니다. PFIC로 분류되어 세금이 징벌적입니다.")
                                .font(.scaled(12))
                        } icon: {
                            Image(systemName: "exclamationmark.triangle")
                        }
                        .foregroundStyle(Color.loss)
                    }
                }

                // 왜 샀나 (186번). 예전 `메모` 한 칸을 대신한다 — 줄이 쌓이고,
                // 가장 최근 줄이 자산 탭과 주간 점검에 한 줄로 나간다.
                HoldingReasonSection(holding: holding, pendingDelete: pendingNoteDelete, draft: $reasonDraft)
                    .id(Self.reasonAnchor)

                // 종목별 지난 값 (A3). 새 종목에는 있을 수 없다.
                if !isNew { HoldingHistorySection(holding: holding) }

                if !isNew {
                    Section {
                        DeleteButton("\(holding.name.isEmpty ? "이 종목" : holding.name) 을(를) 삭제할까요?",
                                     consequence: "적어 온 평가액이 함께 사라집니다. 되돌릴 수 없습니다.") {
                            ChangeLogger.structureChanged(logSubject, "종목을 삭제했습니다", in: context)
                            nameOnOpen = nil
                            context.delete(holding)
                            dismiss()
                        }
                    }
                }
            }
            // 넓은 화면에서 라벨과 값이 양 끝으로 벌어지지 않게 (161번).
            .readableWidth()
            // 이유 한 줄 지우기. **창은 화면이 든다** — 줄마다 들려 주면
            // 떴다 사라지고 그냥 지워진다 (181번).
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-startHoldingReason") else { return }
                try? await Task.sleep(for: .milliseconds(700))
                scroll.scrollTo(Self.reasonAnchor, anchor: .top)
            }
            .confirmsDelete(pendingNoteDelete,
                            title: "이 줄을 지울까요?",
                            message: { _ in "적어 둔 이유 한 줄이 사라집니다. 되돌릴 수 없습니다." }) { note in
                context.delete(note)
            }
            .navigationTitle("종목")
            .navigationBarTitleDisplayMode(.inline)
            // 금액 칸의 `만 · 억 · 완료` 띠 (152번 3-1).
            .moneyKeyboardBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { cancel() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("완료") { dismiss() }.fontWeight(.semibold)
                }
            }
            .onAppear {
                if nameOnOpen == nil { nameOnOpen = holding.name }
                if isNew, autoClass == nil {
                    autoClass = AutoClass(of: holding)
                    prefillFromName()
                }
                if snapshot == nil { snapshot = EditSnapshot(of: holding) }
                if valueOnOpen == nil { valueOnOpen = holding.valueMinor }
                if valueEditableAtOpen == nil { valueEditableAtOpen = isNew || holding.lastEnteredAt == nil }
            }
            .onChange(of: holding.name) { _, _ in prefillFromName() }
            .onDisappear { dropIfEmptyNew(); commitReasonDraft(); logChange() }
            }
        }
    }

    /// 이 시트를 닫고 점검을 이 줄에서 연다 (145번). 점검은 뿌리 화면의 전체 화면
    /// 덮개라, 시트가 내려간 뒤에 열어야 한다 — 겹쳐 올리면 iOS 가 거부한다.
    private func openReviewHere() {
        let id = holding.id
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            AppRoute.shared.reviewFocusID = id
            AppRoute.shared.showReview = true
        }
    }

    private var logSubject: String {
        let owner = holding.account?.owner?.name ?? ""
        let account = holding.account.map { $0.name.isEmpty ? $0.kind.label : $0.name } ?? ""
        let name = holding.name.isEmpty ? "이름 없음" : holding.name
        return [owner, account, name].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: - 이름으로 보는 분류 (272번)

    /// 분류 세 칸 — 새 종목에서 "아직 사람이 안 고른 값" 을 알아보는 데 쓴다.
    struct AutoClass: Equatable {
        var assetClass: AssetClass
        var instrumentType: InstrumentType
        var country: String
        var investmentCountry: String
        @MainActor init(of holding: Holding) {
            assetClass = holding.assetClass
            instrumentType = holding.instrumentType
            country = holding.listingCountryCode
            investmentCountry = holding.investmentCountry
        }
        init(assetClass: AssetClass, instrumentType: InstrumentType, country: String, investmentCountry: String) {
            self.assetClass = assetClass
            self.instrumentType = instrumentType
            self.country = country
            self.investmentCountry = investmentCountry
        }
    }

    /// **새 종목은 이름을 적는 대로 분류를 미리 채운다.** 사람이 한 칸이라도 고르면(지금 값 ≠ 미리 채운 값) 멈춘다.
    /// 단서가 없으면 계좌 이름 · 기관(금 계좌)을, 그것도 없으면 계좌의 기본값을 쓴다.
    private func prefillFromName() {
        guard isNew, !holding.isGone, let auto = autoClass, AutoClass(of: holding) == auto else { return }
        let kind = holding.account?.kind ?? .other
        let allowed = kind.allowedAssetClasses
        let hint = NameClassifier.hint(forHolding: holding.name)
        var assetClass = kind.defaultAssetClass
        if let suggested = hint?.assetClass {
            if allowed.contains(suggested) { assetClass = suggested }
        } else if kind.countsAsInvestable,
                  case let (suggested, _)? = NameClassifier.assetClass(forAccount: holding.account?.name ?? "",
                                                                       institution: holding.account?.institution ?? ""),
                  allowed.contains(suggested) {
            assetClass = suggested
        }
        var type = assetClass.defaultInstrumentType
        if let suggested = hint?.instrumentType, assetClass.allowedInstrumentTypes.contains(suggested) { type = suggested }
        let country = hint?.countryCode ?? auto.country
        // 투자 국가는 이름의 나라 낱말, 없으면 상장 국가를 따른다 (273번).
        let next = AutoClass(assetClass: assetClass, instrumentType: type, country: country,
                             investmentCountry: hint?.investmentCountryCode ?? country)
        guard next != auto else { return }
        holding.assetClass = next.assetClass
        holding.instrumentType = next.instrumentType
        holding.listingCountryCode = next.country
        holding.investmentCountry = next.investmentCountry
        // 저장한 뒤의 실제 값으로 기억한다 — 투자 국가가 상장 국가와 같으면 빈 칸으로 저장돼도 읽는 값은 같다.
        autoClass = AutoClass(of: holding)
    }

    /// 분류 칸 아래 한 줄 — 무엇이 다른지와 바꿀 값.
    struct NameFix {
        var text: String
        var assetClass: AssetClass?
        var instrumentType: InstrumentType?
        var country: String?
        var investmentCountry: String?
        var canApply: Bool { assetClass != nil || instrumentType != nil || country != nil || investmentCountry != nil }
    }

    private var nameFix: NameFix? {
        let found = holding.nameMismatches
        guard !found.isEmpty else { return nil }
        var fix = NameFix(text: "")
        var parts: [String] = []
        var notes: [String] = []
        let allowed = holding.account?.kind.allowedAssetClasses ?? AssetClass.allCases
        for m in found {
            switch m.field {
            case .assetClass:
                parts.append("자산군 \(m.suggested)")
                if let value = AssetClass.allCases.first(where: { $0.label == m.suggested }), allowed.contains(value) {
                    fix.assetClass = value
                }
            case .instrumentType:
                parts.append("상품 종류 \(m.suggested)")
                fix.instrumentType = InstrumentType.allCases.first { $0.label == m.suggested }
            case .country:
                parts.append("상장 국가 \(m.suggested)")
                fix.country = ["한국": "KR", "미국": "US", "기타": "XX"][m.suggested]
            case .investmentCountry:
                parts.append("투자 국가 \(m.suggested)")
                fix.investmentCountry = ["한국": "KR", "미국": "US", "기타": "XX"][m.suggested]
            case .accountKind:
                notes.append("계좌 종류도 \(m.suggested) 쪽이 맞아 보입니다 — 계좌 편집에서 바꿉니다.")
            case .equityShare:
                notes.append("TDF · 혼합형이면 아래 '주식과 채권이 섞인 펀드' 를 켜고 주식 비중을 적으세요.")
            }
        }
        var text = parts.isEmpty ? "" : "이름으로 보면 \(parts.joined(separator: " · ")) 같습니다."
        if !notes.isEmpty { text += (text.isEmpty ? "" : " ") + notes.joined(separator: " ") }
        text += " 일부러 그렇게 적었으면 그대로 두세요."
        fix.text = text
        return fix
    }

    private func applyNameFix(_ fix: NameFix) {
        guard !holding.isGone else { return }
        if let value = fix.assetClass { holding.assetClass = value }
        if let value = fix.instrumentType, holding.assetClass.allowedInstrumentTypes.contains(value) {
            holding.instrumentType = value
        }
        // 상장 국가를 먼저 — 투자 국가의 빈 칸이 "상장 국가와 같음" 이라 순서가 바뀌면 값이 따라 움직인다.
        let investment = fix.investmentCountry ?? holding.investmentCountry
        if let value = fix.country { holding.listingCountryCode = value }
        holding.investmentCountry = investment
    }

    /// 닫힐 때 적던 이유를 한 줄로 담는다 (270번). `취소` · 지운 종목 · 빈 새 종목(위에서 지움)은 담지 않는다.
    /// 빈 글은 `add` 가 거른다.
    private func commitReasonDraft() {
        guard !isCancelled, !holding.isGone, environment.canEdit else { return }
        HoldingNote.add(reasonDraft, to: holding, in: context)
        reasonDraft = ""
    }

    /// 새로 만들다 그냥 닫으면 빈 것을 남기지 않는다 (199번 C9) — 이름도 값도 없을 때만.
    private func dropIfEmptyNew() {
        guard isNew, !holding.isGone,
              holding.name.trimmingCharacters(in: .whitespaces).isEmpty,
              holding.valueMinor == 0 else { return }
        context.delete(holding)
    }

    private func logChange() {
        // 지웠으면 남길 변경이 없다 (189번). 저장된 뒤 읽으면 값이 비어 엉뚱한 이력이 남는다.
        guard !holding.isGone, let before = nameOnOpen else { return }
        let after = holding.name
        // **값 변경도 남긴다** (111번). 주간 점검 밖에서 고친 평가액이 이력에 없어
        // 엄마 폰에서 고친 것이 아빠 폰에 안 보였다. 취소하면 값이 되돌아와 안 남는다.
        if !before.isEmpty, let opened = valueOnOpen, opened != holding.valueMinor {
            ChangeLogger.record(.valueEdit, subject: logSubject,
                                summary: "\(KoreanAmountFormatter.compact(Money(minorUnits: opened, currency: .krw))) → \(KoreanAmountFormatter.compact(holding.value))",
                                in: context)
        }
        if before.isEmpty, !after.isEmpty {
            ChangeLogger.structureChanged(logSubject, "종목을 추가했습니다", in: context)
        } else if !before.isEmpty, before != after, !after.isEmpty {
            ChangeLogger.structureChanged(logSubject, "이름을 \(before) 에서 바꿨습니다", in: context)
        }
    }

    /// 분류 칸 아래 — 계좌에 맞는 것만 보인다는 말과, 헷갈리는 자산군의 한 줄 (257번: 현금 · 예적금 · 금 · 리츠).
    /// 리츠 설명은 투자 계좌에서만 — 부동산 계좌의 부동산은 집이다.
    private var classFooter: String {
        var parts: [String] = []
        if let kind = holding.account?.kind, kind.allowedAssetClasses.count < AssetClass.allCases.count {
            parts.append("\(kind.label) 계좌에 맞는 것만 보입니다.")
        }
        let investable = holding.account?.kind.countsAsInvestable ?? true
        if let hint = holding.assetClass.hint, holding.assetClass != .realEstate || investable {
            parts.append(hint)
        }
        return parts.joined(separator: " ")
    }

    /// 계좌 종류에 맞는 자산군. 저장된 값이 목록 밖이면 앞에 남긴다.
    private var assetClassChoices: [AssetClass] {
        let allowed = holding.account?.kind.allowedAssetClasses ?? AssetClass.allCases
        return allowed.contains(holding.assetClass) ? allowed : [holding.assetClass] + allowed
    }

    /// 자산군에 맞는 상품 종류. 위와 같은 규칙.
    private var instrumentChoices: [InstrumentType] {
        let allowed = holding.assetClass.allowedInstrumentTypes
        return allowed.contains(holding.instrumentType) ? allowed : [holding.instrumentType] + allowed
    }

    private func cancel() {
        MoneyKeyboard.shared.discardActive()
        isCancelled = true
        nameOnOpen = nil
        if isNew { context.delete(holding) } else { snapshot?.restore(to: holding) }
        dismiss()
    }

    private var movableAccounts: [Account] {
        members.filter { environment.mayEdit($0) }.flatMap { $0.sortedAccounts.filter { !$0.isArchived } }
    }

    private var accountBinding: Binding<UUID> {
        Binding(
            get: { holding.account?.id ?? holding.accountID ?? UUID() },
            set: { id in
                guard let account = movableAccounts.first(where: { $0.id == id }), account != holding.account else { return }
                let before = holding.account?.weightLabel ?? ""
                holding.account = account
                holding.accountID = account.id
                holding.sortIndex = account.sortedHoldings.count
                if !account.kind.allowedAssetClasses.contains(holding.assetClass) {
                    holding.assetClass = account.kind.defaultAssetClass
                }
                ChangeLogger.structureChanged(logSubject, "종목을 \(before.isEmpty ? "이름 없음" : before) 에서 옮겼습니다", in: context)
            }
        )
    }

    private var cadenceFooter: String {
        switch holding.cadence {
        case .weekly: return "매주 점검에서 물어봅니다."
        case .monthly: return "월 1회만 물어봅니다. 연금보험 해지환급금처럼 자주 안 바뀌는 항목에 씁니다."
        case .fixed: return "주간 점검에서 건너뜁니다. 전월세보증금처럼 값이 고정된 항목에 씁니다."
        }
    }
}
