import Core
import CoreData
import SwiftUI

struct PlanView: View {
    // 금액 가리기는 UserDefaults 를 직접 읽는다. 여기서 @AppStorage 로 한 번
    // 더 붙잡아야 토글한 순간 이 화면이 다시 그려진다.
    @AppStorage(AmountPrivacy.key) private var hideAmounts = false

    @Environment(\.managedObjectContext) private var context
    // 계획의 가정은 **가구 전체**에 걸린다. 한 사람이 기대수익률을 바꾸면
    // 모두의 궤적이 바뀌므로 관리자만 고친다 (docs/09-family-sharing.md).
    @Environment(\.canManageHousehold) private var canManageHousehold
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched private var holdings: [Holding]
    @Fetched(sort: \CashEvent.date) private var cashEvents: [CashEvent]
    @Fetched(sort: \IncomeStream.sortIndex) private var incomes: [IncomeStream]
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @State private var editingEvent: CashEvent?
    /// 고르고 아직 확인하지 않은 `최초 계획 수립일` (292번).
    @State private var pendingStartedOn: Date?
    /// 방금 만든 것의 id — 편집 시트의 `취소` 가 지운다 (104번).
    @State private var newIDs: Set<UUID> = []
    /// 지우기를 기다리는 것 (181번). 확인 창은 화면에 한 장씩이다.
    @State private var pendingIncomeDelete = PendingDelete<IncomeStream>()
    @State private var pendingEventDelete = PendingDelete<CashEvent>()
    @State private var editingIncome: IncomeStream?
    /// 계획 탭에서 여는 **가족 대표의 구성원 폼** (168번). 은퇴 목표는 거기서 고친다.
    @State private var editingHead: Member?
    @State private var isOrderingMembers = false
    /// 마지막으로 끝난 계산 (153번). 화면은 이 값을 그리기만 한다.
    @State private var projected: ProjectionResult?
    /// 굴리는 중인가. 숫자를 지우지 않고 흐리게 둔 채 `반영 중` 을 곁들인다 —
    /// 빈칸이 되면 "고장났나" 로 읽힌다.
    @State private var isProjecting = false
    /// 몇 번째 계산인가. 취소된 계산이 `반영 중` 을 내릴 때, 그 사이 다음 계산이 시작됐는지 이것으로 안다 (281번).
    @State private var projectionRun = 0
    /// 마지막으로 끝난 계산의 조건. 같으면 다시 굴리지 않는다 (281번).
    @State private var projectedInput: ProjectionInput?
    /// 수정 시각 · 변경 이력 도장을 **손을 멈춘 뒤 한 번**만 찍는다 (163번).
    /// 예전에는 손잡이를 한 칸 누를 때마다 이력을 조회하고 썼다.
    @State private var stamp: Task<Void, Never>?
    /// 이번 묶음이 시작될 때의 지문. 끝에서 이것과 견줘 무엇을 고쳤는지 적는다.
    @State private var stampFrom: String?

    var body: some View {
        // 탐색 틀(`NavigationStack`)과 제목은 `PlanTabView` 가 쥔다 (281번). 여기는 그 안의 `계획` 쪽 본문이다.
        Group {
            if let plan = Plan.primary(plans) {
                form(plan)
            } else {
                MissingPlanView()
            }
        }
        // 카드가 머리의 제목 · 현황판의 카드와 같은 자리에서 시작하게 (294번).
        .tabListMargins()
        // 넓은 화면에서 라벨과 금액이 화면 양 끝으로 벌어지지 않게 (161번).
        .readableWidth()
        // **대표의 은퇴 목표가 계획의 은퇴 연도다** (168번). 대표가 바뀌거나
        // 대표의 생년 · 은퇴 나이가 바뀌면(구성원 폼 · 다른 기기) 계획이
        // 따라온다. 참가자 기기는 계획을 못 고치므로 관리자만.
        .task(id: headStamp) {
            guard canManageHousehold, let plan = Plan.primary(plans) else { return }
            plan.adoptRetirementYear(fromHeadOf: members)
        }
        .confirmsDelete(pendingIncomeDelete, title: "이 수입을 삭제할까요?",
                        message: { _ in "은퇴 후 궤적에서 이 수입이 빠집니다. 되돌릴 수 없습니다." }) {
            context.delete($0)
        }
        .confirmsDelete(pendingEventDelete, title: "이 목돈 이벤트를 삭제할까요?",
                        message: { _ in "궤적에서 이 목돈이 빠집니다. 되돌릴 수 없습니다." }) {
            context.delete($0)
        }
        .sheet(item: $editingHead) { MemberEditView(member: $0) }
        .sheet(isPresented: $isOrderingMembers) { MemberOrderView(members: members) }
        // 계획의 어떤 값이든 달라지면 수정 시각을 찍는다. 화면을 열기만
        // 해서는 안 찍힌다 — 지문이 실제로 달라져야 한다.
        .onChange(of: Plan.primary(plans)?.editFingerprint) { previous, _ in
            guard let previous, let plan = Plan.primary(plans) else { return }   // 첫 진입은 변경이 아니다
            // **이 기기에서 고친 것만 도장을 찍는다** (165번 ③). 다른 기기의
            // 변경이 iCloud 로 들어와도 지문은 바뀌는데, 그건 이 기기가 고친
            // 것이 아니다 — 그런데도 `마지막 수정` 을 찍고 이력에 "고쳤습니다"
            // 를 남기고 있었다. 이력의 "누가" 가 틀리고, 되올리기가 한 번 더
            // 생긴다. 방금 손으로 고친 값은 아직 저장 전이라 `hasChanges` 가
            // 참이고, 밖에서 들어온 값은 저장소에서 온 것이라 거짓이다.
            guard plan.hasChanges else { return }
            // **손을 멈춘 뒤 한 번** (163번). 묶음의 처음 지문만 기억해 두면
            // 끝에서 무엇을 고쳤는지 전부 나온다. 이력은 어차피 3분 창으로
            // 합쳐지므로 결과는 같고, 누를 때마다 하던 조회와 쓰기만 사라진다.
            if stampFrom == nil { stampFrom = previous }
            stamp?.cancel()
            stamp = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1_500))
                guard !Task.isCancelled, let from = stampFrom else { return }
                stampFrom = nil
                plan.touch()
                // 무엇을 고쳤는지도 남긴다 (docs/08-feedback.md 29번).
                // **값은 안 남긴다** — 이력이 금액 목록이 되면 안 된다.
                ChangeLogger.planChanged(labels: Plan.changedLabels(from: from, to: plan.editFingerprint),
                                         in: context)
                // **지나온 계획선을 다시 그리는 고침은 얼마에서 얼마로까지 남긴다** (292번). 금액이 아니라 비율 · 날짜라
                // 이력이 금액 목록이 되지 않는다. 계획이 언제 어떻게 움직였는지 돌아볼 수 있어야 한다.
                let moved = Plan.planLineChanges(from: from, to: plan.editFingerprint)
                if !moved.isEmpty {
                    ChangeLogger.record(.other, subject: "계획",
                                        summary: "지나온 계획선을 다시 그림 — " + moved.joined(separator: " · "),
                                        in: context)
                }
            }
        }
        // 금액 칸의 `만 · 억 · 완료` 띠 (152번 3-1).
        .moneyKeyboardBar()
        // 계산 중임을 스크롤과 무관하게 보인다 (166번). 맨 위 요약의
        // `반영 중` 은 수익률 구역까지 내려가면 안 보였다.
        .reportsProgress("반영 중", when: isProjecting)
        .sheet(item: $editingEvent, onDismiss: { newIDs.removeAll() }) {
            CashEventEditView(event: $0, isNew: !$0.isGone && newIDs.contains($0.id)).saveFailureBand()
        }
        .sheet(item: $editingIncome, onDismiss: { newIDs.removeAll() }) {
            IncomeStreamEditView(stream: $0, isNew: !$0.isGone && newIDs.contains($0.id)).saveFailureBand()
        }
    }

    /// `2026.09.07 오후 2:31` 처럼. 날짜만으로는 "오늘 고쳤나" 를 못 본다.
    /// 날짜 모양은 `DateText` (192번 H).
    private static func updatedText(_ date: Date) -> String {
        DateText.full(date) + " " + date.formatted(date: .omitted, time: .shortened)
    }

    private func form(_ plan: Plan) -> some View {
        let bind = plan.bindings
        // 계산에 들어가는 값들을 **값 타입 하나로** 뽑는다 (153번). 이게 달라질
        // 때만 다시 굴린다. `ProjectionInput` 은 `Hashable` 이라 `.task(id:)` 의
        // 열쇠로 그대로 쓸 수 있고, `Sendable` 이라 주 스레드 밖으로 건네도 된다 —
        // 관리 객체를 넘기지 않는다는 규칙(CLAUDE.md)을 그대로 지킨다.
        let input = plan.projectionInput(from: currentBalance, cashEvents: cashEvents,
                                         incomes: incomes, members: members)
        return Form {
            if !canManageHousehold {
                Section { ReadOnlyNote(text: "계획의 가정은 관리자만 고칠 수 있습니다.") }
            }

            // **보러 온 것을 맨 위에** (152번 2-6). 예전에는 수립일 · 마지막 수정이
            // 맨 위였다 — 열자마자 보이는 것이 메타 정보였다. 요약은 잠그지 않는다:
            // 참가자가 이 화면에서 가장 보고 싶은 것이다.
            Section {
                summary(plan)
            } header: {
                FormHeader("이대로 가면")
            }

            // **내가 정한 것** (281번) — 더보기에 있던 운용 원칙 · 인생 이벤트 · 챙길 것. 숫자 바로 아래에 둔다.
            DecidedSection()

            Section {
                // **은퇴 목표는 가족 대표의 구성원 폼에서 고친다** (168번, 사용자 결정).
                // 여기 손잡이를 두면 고치는 자리가 둘이 된다. 이 줄은 대표의 폼으로
                // 바로 가는 문이고, 그 아래는 대표를 바꾸는 문이다.
                if let head = members.familyHead {
                    if canManageHousehold {
                        Button {
                            editingHead = head
                        } label: {
                            HStack {
                                Text("은퇴 목표")
                                    .foregroundStyle(Color.ink)
                                Spacer()
                                Text(verbatim: "\(plan.retirementYear)년\(headAgeSuffix(inYear: plan.retirementYear))")
                                    .font(.figure(15, weight: .medium))
                                    .foregroundStyle(Color.bodyText)
                                Image(systemName: "chevron.right")
                                    .font(.scaled(11, weight: .semibold))
                                    .foregroundStyle(Color.faint)
                            }
                        }
                        .buttonStyle(.plain)
                        if members.count > 1 {
                            Button {
                                isOrderingMembers = true
                            } label: {
                                HStack {
                                    Text("대표 바꾸기")
                                        .foregroundStyle(Color.ink)
                                    Spacer()
                                    HStack(spacing: 6) {
                                        Text(head.name.isEmpty ? "이름 없음" : head.name)
                                            .foregroundStyle(Color.muted)
                                        HeadBadge()
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.scaled(11, weight: .semibold))
                                        .foregroundStyle(Color.faint)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        readOnlyRow("은퇴 목표", "\(plan.retirementYear)년\(headAgeSuffix(inYear: plan.retirementYear))")
                    }
                } else if canManageHousehold {
                    // 구성원이 아직 없으면 계획에 직접 적는다 — 따라올 대표가 없다.
                    // 한 칸마다 궤적을 다시 굴리지 않게 손을 멈춘 뒤 한 번 쓴다 (192번 C).
                    DeferredStepper(value: Binding(get: { plan.retirementYear },
                                                   set: { plan.setRetirementYear($0, headOf: members) }),
                                    range: min(currentYear, plan.retirementYear)...max(currentYear + 60, plan.retirementYear + 1)) { year in
                        Text(verbatim: "은퇴 목표 \(year)년")
                    }
                } else {
                    readOnlyRow("은퇴 목표", "\(plan.retirementYear)년")
                }
                LabeledContent("남은 기간", value: "\(plan.yearsToRetirement)년")
            } header: {
                FormHeader("기간")
            } footer: {
                // 누구의 은퇴 목표인지, 바꾸면 무엇이 따라 바뀌는지를 그 자리에 적는다 (168번).
                if let head = members.familyHead {
                    Text("은퇴 목표는 가족 대표(\(head.name.isEmpty ? "구성원 순서의 첫 사람" : head.name))의 은퇴 목표 연도 · 나이입니다. 줄을 누르면 대표의 구성원 폼이 열리고, 거기서 고치면 계획 · 자산 · 1페이지가 함께 바뀝니다. 대표는 구성원 순서의 맨 위 사람입니다.")
                }
            }

            Section {
                // **목표 금액은 언제나 계산값이다** (154번, 2026-09-18 사용자).
                // 처음에는 `자동 계산` 스위치를 뒀는데, 손으로 넣은 값과 계산한
                // 값이 섞일 자리를 남겨 두는 것 자체가 군더더기였다 — 값의
                // 출입구를 하나로 두는 145번과 같은 판단이다.
                LabeledContent("은퇴 목표 금액") {
                    Text(plan.autoTargetAmount.map { Won.abbreviated($0, suffix: "원") } ?? "—")
                        .font(.figure(15, weight: .semibold))
                        .foregroundStyle(plan.autoTargetAmount == nil ? Color.muted : Color.ink)
                }
                // 셈법은 **말로** 적는다. 금액을 적으면 가리기를 켠 사람에게
                // 가려야 하고, 가리면 무슨 말인지 알 수 없게 된다 (13번).
                Text(plan.autoTargetExplanation)
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
                    .fixedSize(horizontal: false, vertical: true)
            } footer: {
                if plan.autoTargetAmount == nil {
                    Text("아래 은퇴 이후 에 월 생활비를 넣으면 목표 금액이 계산됩니다. 넣기 전까지는 목표선을 그리지 않습니다.")
                } else {
                    Text("은퇴 뒤 한 해에 쓸 돈을 인출률로 나눈 값입니다. 쓸 돈은 아래 은퇴 이후 에서 넣고, 인출률은 돌아보기 → 자산 진단 → 진단 기준에서 정합니다. 세금을 빼기 전 금액입니다.")
                }
            }

            Section {
                if plan.usesMemberContributions {
                    LabeledContent("매월 적립 합계 (회사 매칭 포함)") {
                        Text(Won.abbreviated(
                            plan.effectiveMonthlyContribution(members: members), suffix: "원"))
                            .font(.figure(15, weight: .semibold))
                            .foregroundStyle(Color.ink)
                    }
                } else if canManageHousehold {
                    MoneyField(title: "매월 적립", minorUnits: bind.monthlyContributionMinor)
                        // CI 가 키보드 컷(12 · 29번)을 찍을 때 이 줄까지 내려온다 (281번).
                        .id(MoneyCapture.anchor)
                } else {
                    readOnlyMoney("매월 적립", plan.monthlyContributionMinor)
                }
                // **실제 넣는 금액** (292번) — 계획 금액은 그대로 두고, 다르게 넣고 있을 때만 따로 적는다.
                NavigationLink(value: PlanTabView.Destination.actualContribution) {
                    LabeledContent("실제 넣는 금액") {
                        Text(actualSummary(plan))
                            .font(.figure(15, weight: .medium))
                            .foregroundStyle(Color.bodyText)
                    }
                }
                percentRow("적립액 연 증가율", bind.contributionGrowthBP, range: 0...1000, step: 50)
                if canManageHousehold {
                    Toggle("구성원별로 나눠 넣기", isOn: bind.usesMemberContributions)
                } else {
                    readOnlyRow("구성원별로 나눠 넣기",
                                plan.usesMemberContributions ? "켬" : "끔")
                }
            } footer: {
                Text((plan.usesMemberContributions
                      ? "아래에서 사람마다 넣습니다. 합계가 궤적에 쓰입니다."
                      : "가구 전체의 월 적립 합계입니다. 사람마다 나누고 싶으면 위 스위치를 켜세요.")
                     + " 계획과 다르게 넣고 있으면 계획 금액을 고치지 말고 실제 넣는 금액에 적으세요 — 계획선은 그대로 두고 넣은 돈 어림만 따라갑니다.")
            }

            if plan.usesMemberContributions { memberContributionSection }

            Section {
                percentRow("연 기대수익률", bind.annualReturnBP, range: 0...1500, step: 25)
                percentRow("은퇴 후 기대수익률", bind.postRetirementReturnBP, range: 0...1500, step: 25)
                percentRow("물가상승률", bind.inflationBP, range: 0...800, step: 25)
            } footer: {
                Text("은퇴 뒤에는 안전자산 비중이 커져 수익률이 내려갑니다. 은퇴 후 기대수익률은 보수적으로 5%가 기본입니다. 입력한 가정에 따른 계산이며 미래 수익을 보장하지 않습니다. 연 기대수익률을 고치면 지나온 계획선도 처음부터 다시 그려져 계획 대비 차이가 달라집니다 — 고친 것은 변경 이력에 남습니다.")
            }

            Section {
                percentRow("채권", bind.bondReturnBP, range: 0...1000, step: 25)
                percentRow("금 · 원자재", bind.commodityReturnBP, range: 0...1000, step: 25)
                percentRow("예적금 · 연금보험 · 예수금", bind.lowYieldReturnBP, range: 0...800, step: 10)
                percentRow("부동산", bind.realEstateReturnBP, range: 0...800, step: 25)
            } header: {
                FormHeader("자산군별 기대수익률")
            } footer: {
                // 기본값이 곧 대부분 사용자의 값이다 (D6, 사용자 결정 09-11). 무엇에
                // 무엇이 걸리는지를 여기서 다 말해야 손댈 사람이 손댄다.
                Text("위 기대수익률은 주식 · ETF 에만 걸립니다. 투자 계좌 안에 있어도 채권·금·예수금은 여기 값으로 따로 굴리고, 전월세보증금과 받을 돈은 자라지 않는 것으로 봅니다. 계좌마다 다르면 자산 탭에서 그 계좌에 직접 적을 수 있습니다 — 그 값이 이깁니다.")
            }

            retirementSection(plan)
            incomeSection(plan)
            cashEventSection

            // 계획은 한 번 세우고 계속 다듬는 것이라 제목이 필요 없다.
            // 언제 세웠고 언제 갱신했는지만 있으면 된다 (docs/08-feedback.md 21번).
            // **맨 아래로 내렸다** (152번 2-6) — 자주 보는 값이 아니다.
            Section {
                if canManageHousehold {
                    // **바로 쓰지 않고 한 번 묻는다** (292번). 이 날짜 뒤의 첫 기록이 계획선의 출발점이라, 옮기면
                    // 지금까지의 계획 대비 차이가 새로 계산된다 — 못 따라간 흔적이 한 번에 지워질 수 있다.
                    DateField("최초 계획 수립일",
                              date: Binding(get: { plan.startedOn ?? .now },
                                            set: { newValue in
                                                // 아직 날짜가 없던 계획은 묻지 않는다 — 옮길 출발점이 없다.
                                                guard let current = plan.startedOn else {
                                                    plan.startedOn = newValue
                                                    return
                                                }
                                                if Calendar.app.isDate(newValue, inSameDayAs: current) {
                                                    pendingStartedOn = nil
                                                    return
                                                }
                                                pendingStartedOn = newValue
                                            }))
                    // 말풍선 달력이 닫히는 중에 알림 창을 띄우면 겹친다 — 창 대신 줄 아래에 한 번 묻는다.
                    if let pending = pendingStartedOn {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(DateText.full(pending)) 로 고칠까요?")
                                .font(.scaled(14, weight: .semibold))
                                .foregroundStyle(Color.ink)
                            Text("이 날짜 뒤의 첫 기록이 계획선의 출발점이 됩니다. 지금까지의 계획 대비 차이가 새로 계산됩니다 — 계획을 처음 세운 날이 맞을 때만 고치세요.")
                                .font(.scaled(12))
                                .foregroundStyle(Color.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 16) {
                                Button("날짜 고치기") {
                                    plan.startedOn = pending
                                    pendingStartedOn = nil
                                }
                                .buttonStyle(.borderless)
                                Button("그대로 둡니다") { pendingStartedOn = nil }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(Color.muted)
                            }
                            .font(.scaled(13, weight: .medium))
                        }
                        .padding(.vertical, 4)
                    }
                } else {
                    readOnlyRow("최초 계획 수립일",
                                DateText.full(plan.startedOn ?? .now))
                }
                LabeledContent("마지막 수정") {
                    Text(plan.updatedAt.map(Self.updatedText) ?? "아직 없음")
                        .font(.scaled(13))
                        .foregroundStyle(plan.updatedAt == nil ? Color.muted : Color.bodyText)
                }
            } header: {
                FormHeader("기록")
            } footer: {
                Text("수정할 때마다 자동으로 기록됩니다. 1페이지에 들어가는 제목·기준 시점·맨 밑 한 줄은 설정 → 내보내기 → 1페이지 문서 설정에서 고칩니다.")
            }
        }
        // CI 갈고리 — `-focusMoneyField` 로 띄우면 `매월 적립` 까지 내려 준다 (281번). 사람이 쓸 때는 아무 일도 없다.
        .revealsMoneyFieldForCapture()
        // **굴리는 것은 화면 그리기 밖에서** (153번). 손잡이를 돌릴 때마다
        // 궤적 전체를 주 스레드에서 다시 계산하느라, 누른 것과 숫자가 바뀌는
        // 사이가 벌어졌다 — 안 되었나 싶어 또 누르게 되던 것이 이 때문이다.
        .task(id: input) { await project(input) }
        // **계산한 목표를 칸에 실제로 써 넣는다** (154번). 궤적 · 진단 · 1페이지 ·
        // 시뮬레이션이 전부 `targetAmountMinor` 를 읽으므로, 계산만 하고 안 쓰면
        // 다른 화면이 옛 숫자를 보여 준다. 값이 같으면 쓰지 않는다 — 안 그러면
        // 화면을 열기만 해도 `마지막 수정` 이 찍힌다.
        //
        // 셈할 것이 없으면(월 생활비 0) **0 으로 비운다.** 옛 손입력 값을 남겨
        // 두면 "목표는 계산값" 이라는 규칙과 화면이 어긋난다.
        .onChange(of: plan.autoTargetKey, initial: true) { _, _ in
            plan.refreshAutoTarget()
        }
    }

    /// 한 번 굴린다. `.task(id:)` 가 값이 또 달라지면 이 작업을 **취소**하므로,
    /// 맨 앞의 기다림이 곧 연타 접기다 — 손잡이를 다섯 칸 돌려도 계산은 한 번이다.
    private func project(_ input: ProjectionInput) async {
        // **조건이 그대로면 들고 있던 결과를 그대로 둔다** (281번). `.task` 는 화면이 다시 나타날 때마다 돈다 —
        // 운용 원칙 · 인생 이벤트 · 챙길 것에 다녀올 때마다(이제 이 화면 위로 올라온다), 탭을 오갈 때마다
        // 같은 계산을 또 하면서 숫자가 흐려졌다 돌아왔다. 계산은 조건만의 함수라 같으면 답도 같다
        // (오늘 날짜도 조건 안에 들어 있어 날이 바뀌면 다시 굴린다).
        if projectedInput == input, projected != nil { return }
        projectionRun += 1
        let run = projectionRun
        isProjecting = true
        // **취소돼도 `반영 중` 을 내린다** (281번). 예전에는 끝까지 간 계산만 내렸다 — 값이 또 바뀌어 취소된 것은
        // 다음 계산이 내려 주니 괜찮았는데, **화면이 덮여서** 취소되면 다음 계산이 없다. 운용 원칙 · 챙길 것이
        // 이 화면 위로 올라오게 되면서(현황판 카드 · 알림으로 바로 들어올 때) 띠가 돌아올 때까지 남았다.
        // 그 사이 다음 계산이 시작됐으면 손대지 않는다 — 그쪽이 내린다.
        defer { if run == projectionRun { isProjecting = false } }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        // 값(`Sendable`)만 건넨다. 관리 객체는 이 경계를 넘지 않는다.
        let result = await Task.detached(priority: .userInitiated) {
            Projection.run(input)
        }.value
        guard !Task.isCancelled else { return }
        projected = result
        projectedInput = input
    }

    /// 구성원별 적립. 합계 하나로도 궤적은 똑같이 그려진다 — 나누는 이유는
    /// "누가 얼마를 넣고 있는가"가 가족이 함께 보는 화면에서 의미를 갖기 때문이다.
    private var memberContributionSection: some View {
        Section {
            ForEach(members) { member in
                let bind = member.bindings
                if canManageHousehold {
                    MoneyField(title: member.name.isEmpty ? "이름 없음" : member.name,
                               minorUnits: bind.monthlyContributionMinor)
                } else {
                    readOnlyMoney(member.name.isEmpty ? "이름 없음" : member.name,
                                  member.monthlyContributionMinor)
                }
                // **회사 매칭은 위 합계에 들어간다** (248번) — 안 보이면 아래 행을 더해도 합계와 안 맞는다.
                if member.employerMatchMinor > 0 {
                    HStack {
                        Text("  회사 매칭")
                            .foregroundStyle(Color.muted)
                        Spacer()
                        Text("+" + Won.abbreviated(Money(minorUnits: member.employerMatchMinor, currency: .krw), suffix: "원"))
                            .font(.figure(13))
                            .foregroundStyle(Color.muted)
                    }
                    .font(.scaled(12.5))
                }
            }
            if members.isEmpty {
                Text("자산 탭에서 구성원을 먼저 추가하세요.")
                    .font(.scaled(12))
                    .foregroundStyle(Color.muted)
            }
        } header: {
            FormHeader("구성원별 월 적립")
        } footer: {
            Text("사람마다 본인 부담을 적습니다. 회사 매칭은 자산 탭 → 구성원 줄의 편집 → 월 적립에서 적고, 위 합계에 함께 들어갑니다. 궤적에는 매칭까지 더한 합계를, 진단의 저축률에는 본인 부담만 씁니다. 아이 계좌에 넣는 돈도 가구 적립입니다 — 빼놓으면 저축률이 실제보다 낮게 나옵니다.")
        }
    }

    /// 은퇴 이후. 이걸 넣어야 궤적이 은퇴에서 멈추지 않고 이어진다.
    private func retirementSection(_ plan: Plan) -> some View {
        let bind = plan.bindings
        return Section {
            if canManageHousehold {
                MoneyField(title: "은퇴 후 월 생활비", minorUnits: bind.monthlySpendingMinor)
                // **해마다 한 번 크게 쓰는 돈** (154번). 월 생활비에 녹여 넣으라고
                // 하면 12로 나누다 틀린다. 목표 금액 자동 계산이 이 둘을 쓴다.
                MoneyField(title: "연 취미 · 여행", minorUnits: bind.annualHobbyMinor)
                MoneyField(title: "연 병원비", minorUnits: bind.annualMedicalMinor)
                // 모델에 직접 묶지 않는다 (169번 후속) — 궤적을 다시 굴리는 손잡이라 한 칸마다 멈칫거렸다.
                DeferredStepper(value: bind.horizonYear,
                                range: (plan.retirementYear + 1)...(plan.retirementYear + 50)) { shown in
                    Text(verbatim: "\(shown)년까지 본다")
                }
            } else {
                readOnlyMoney("은퇴 후 월 생활비", plan.monthlySpendingMinor)
                readOnlyMoney("연 취미 · 여행", plan.annualHobbyMinor)
                readOnlyMoney("연 병원비", plan.annualMedicalMinor)
                readOnlyRow("보는 기간", "\(plan.horizonYear)년까지")
            }
        } header: {
            FormHeader("은퇴 이후")
        } footer: {
            // **셋이 한 몸으로 움직인다** (154번 3, 2026-09-18 사용자). 목표
            // 금액도 이 셋으로 정하고, 궤적에서 꺼내 쓰는 것도 이 셋이다 —
            // 한 앱 안에서 두 숫자가 다른 말을 하지 않게.
            Text("여기 넣은 돈으로 은퇴 목표 금액이 정해지고, 궤적의 인출 구간도 이만큼씩 꺼내 씁니다. 셋 다 0이면 은퇴 시점에서 궤적이 끝납니다. 오늘 돈 기준으로 적으세요 — 물가는 앱이 태웁니다.\n\n연 취미 · 여행과 연 병원비는 해마다 한 번 나가는 돈입니다. 열두 달로 나눠 매달 꺼내는 것으로 봅니다.\n\n여기 금액과 은퇴 목표 금액은 세금을 빼기 전입니다. 연금저축 · IRP 에서 꺼낼 때 연금소득세가, 은퇴 뒤에는 건강보험료가 더 나갑니다. 인출률을 조금 낮춰 잡으면(4% → 3.5%) 그 몫이 자연스럽게 얹힙니다.")
        }
    }

    private func incomeSection(_ plan: Plan) -> some View {
        Section {
            ForEach(incomes) { stream in
                // 보기 전용이면 버튼으로 두지 않는다 — 눌러도 아무 일이 없는
                // 버튼은 잠긴 화면이 아니라 고장 난 화면으로 읽힌다.
                if canManageHousehold {
                    Button { editingIncome = stream } label: { incomeRow(stream) }
                        // 밀어 지우기 (180 · 181번). 확인 창은 화면에 한 장.
                        .swipeDelete { pendingIncomeDelete.item = stream }
                } else {
                    incomeRow(stream)
                }
            }

            if canManageHousehold {
                Button {
                    let stream = IncomeStream(context: context, startYear: plan.retirementYear, sortIndex: incomes.count)
                    newIDs.insert(stream.id)
                    editingIncome = stream
                } label: {
                    Label("은퇴 후 소득 추가", systemImage: "plus")
                        .font(.scaled(12.5))
                }
            }
        } header: {
            FormHeader("은퇴 후 소득")
        } footer: {
            // **이중 셈 경고** (249번) — 목돈 이벤트(482줄 부근)에는 있었는데 여기 없었다.
            Text("국민연금 · 퇴직연금 · 개인연금 · 임대소득. 생활비에서 이만큼을 빼고 나머지를 자산에서 꺼냅니다. 물가연동 여부가 30년 뒤 결과를 절반으로 가릅니다. 퇴직연금 · IRP · 연금저축 · 연금보험처럼 잔고를 이미 자산 탭에 적은 계좌의 수령액을 여기에도 적으면 두 번 셉니다 — 그 잔고는 궤적이 은퇴 뒤에 꺼내 씁니다. 여기는 국민연금처럼 자산 탭에 잔고가 없는 소득만 적으세요.")
        }
    }

    private func incomeRow(_ stream: IncomeStream) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(stream.label.isEmpty ? "이름 없음" : stream.label)
                    .font(.scaled(13))
                    .foregroundStyle(Color.ink)
                HStack(spacing: 5) {
                    Text(verbatim: stream.endYear > 0
                         ? "\(stream.startYear)~\(stream.endYear)년"
                         : "\(stream.startYear)년부터 종신")
                        .font(.figure(11))
                        .foregroundStyle(Color.faint)
                    if !stream.isInflationLinked {
                        StatusBadge(text: "물가 미연동")
                    }
                }
            }
            Spacer()
            Text(Won.abbreviated(stream.monthlyAmount, suffix: "원"))
                .font(.figure(12.5, weight: .medium))
                .foregroundStyle(Color.ink)
        }
    }

    private var cashEventSection: some View {
        Section {
            ForEach(cashEvents) { event in
                if canManageHousehold {
                    Button { editingEvent = event } label: { cashEventRow(event) }
                        // 밀어 지우기 (180 · 181번). 확인 창은 화면에 한 장.
                        .swipeDelete { pendingEventDelete.item = event }
                } else {
                    cashEventRow(event)
                }
            }

            if canManageHousehold {
                Button {
                    let event = CashEvent(context: context, date: .now, label: "", sortIndex: cashEvents.count)
                    newIDs.insert(event.id)
                    editingEvent = event
                } label: {
                    Label("목돈 이벤트 추가", systemImage: "plus")
                        .font(.scaled(12.5))
                }
            }
        } header: {
            FormHeader("목돈 이벤트")
        } footer: {
            // **밖에서 들어오거나 밖으로 나가는 돈만** (210번, 11-01 사용자: "보증금이 2억원이었는데 1억원이 되면 보증금은 1억원으로
            // 바뀌고 현금이 1억원 생기는거니깐" 따로 적지 않는다). 순자산 · 궤적 · 증감 분해가 모두 순자산에서 출발해서, 자산 탭
            // 안의 이동을 목돈으로도 적으면 두 번 센다. 예전 안내는 바로 그 이동(보증금 전환 · 주택 구입)을 예로 들었다.
            Text("퇴직금 · 상여 · 상속처럼 밖에서 들어오거나, 자산 탭에 없는 곳으로 나가는 큰돈을 적습니다. 적은 금액 그대로 그 날짜에 들어갑니다 — 물가를 따로 태우지 않습니다.\n\n자산 탭에 이미 적은 것끼리 옮기는 돈(보증금 → 현금, 현금 → 집)은 적지 않습니다. 두 계좌 금액만 고치세요 — 목돈으로도 적으면 증감 분해 · 회고 · 궤적에서 두 번 셉니다.\n\n지난 날짜로 적은 목돈도 쓸모가 있습니다. 앞으로의 궤적에서는 빠지지만, 현황판의 증감 분해에서 그 돈이 수익으로 잘못 잡히지 않게 하고 계획선에도 그 날짜에 들어갑니다.")
        }
    }

    private func cashEventRow(_ event: CashEvent) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(event.label.isEmpty ? "이름 없음" : event.label)
                    .font(.scaled(13))
                    .foregroundStyle(Color.ink)
                HStack(spacing: 5) {
                    Text(DateText.full(event.date))
                        .font(.scaled(11))
                        .foregroundStyle(Color.faint)
                    if let note = forwardExclusion(event) {
                        StatusBadge(text: note)
                    }
                }
            }
            Spacer()
            Text((event.isInflow ? "+" : "−")
                 + Won.grouped(abs(event.amountMinor)))
                .font(.figure(12.5, weight: .medium))
                .foregroundStyle(forwardExclusion(event) != nil ? Color.faint
                                 : (event.isInflow ? Color.gain : Color.loss))
        }
    }

    /// **앞으로의 궤적에 안 들어가는 이유** — 없으면 nil (188번).
    ///
    /// 예전에는 `이미 반영됨` 만 표시했고, 지난 날짜와 궤적 끝(지평선) 밖은
    /// 초록 · 빨강으로 멀쩡하게 보이는데 조용히 빠져 있었다. "다룰 수 없는
    /// 값이면 그렇다고 말한다" (159번) 와 같은 결이다. 날짜는 일까지 보인다 —
    /// 달만 보여 주면 "9월인데 왜 지난 일이지" 가 된다.
    private func forwardExclusion(_ event: CashEvent) -> String? {
        if !event.isUpcoming() { return "지난 일" }
        if event.isAlreadyReflected { return "미리 받음" }
        if let end = projected?.points.last?.date, event.date > end { return "궤적 밖" }
        return nil
    }

    @ViewBuilder
    private func summary(_ plan: Plan) -> some View {
        // **다룰 수 없는 값이 들어 있으면 그렇다고 말한다** (159번). 조용히
        // 빈 화면을 보여 주면 "고장났나" 가 되고, 굴리면 앱이 멈춘다.
        if projected?.isOutOfRange == true {
            outOfRangeRow
        } else {
            projectedSummary(plan)
        }
    }

    private var outOfRangeRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("금액이 너무 커서 계산할 수 없습니다")
                .font(.scaled(13, weight: .medium))
                .foregroundStyle(Color.loss)
            Text("한 칸에 넣을 수 있는 금액은 1조 원까지입니다. 아래 칸들을 살펴 잘못 들어간 값을 고쳐 주세요.")
                .font(.scaled(11.5))
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func projectedSummary(_ plan: Plan) -> some View {
        // **은퇴 시점의 값이다, 궤적의 끝이 아니다.** 은퇴 후 생활비를 넣으면
        // 궤적이 지평선(예: 92세)까지 이어지므로 `last` 는 30년 인출한 뒤의
        // 잔고다. 현황판·진단·1페이지·시뮬레이션은 전부 은퇴 시점을 읽는데
        // 이 화면만 끝값을 읽어 "2049년 예상" 이 다른 숫자였다 (51번).
        if let result = projected,
           let end = result.point(inYear: plan.retirementYear) ?? result.last {
            Group {
                LabeledContent {
                    Text(Won.abbreviated(end.nominal, suffix: "원"))
                        .font(.figure(15, weight: .semibold))
                        .foregroundStyle(Color.ink)
                } label: {
                    Text(verbatim: "\(plan.retirementYear)년 예상")
                }
                LabeledContent("오늘 돈 기준") {
                    Text(Won.abbreviated(end.real, suffix: "원"))
                        .font(.figure(13))
                        .foregroundStyle(Color.muted)
                }
                if plan.targetAmountMinor > 0 {
                    LabeledContent("목표 달성률") {
                        // 목표는 오늘 돈 — 오늘 돈으로 견준다 (194번 E3).
                        Text(achievement(end.real, plan.targetAmountMinor))
                            .font(.figure(13, weight: .medium))
                            .foregroundStyle(end.real.minorUnits >= plan.targetAmountMinor
                                             ? Color.gain : Color.loss)
                    }
                }
                depletionRow(plan, result)
            }
            // 새 값이 오기 전까지 **옛 값을 흐리게 남긴다**. 지우면 화면이
            // 깜빡이고, 그 깜빡임이 "고장났나" 로 읽힌다.
            .opacity(isProjecting ? 0.4 : 1)
        } else {
            // 첫 계산. 아직 보여 줄 옛 값이 없다 — 진행은 아래 띠가 보인다 (169번).
            recalculatingRow
        }
    }

    private var recalculatingRow: some View {
        LabeledContent("예상") {
            Text("—")
                .font(.figure(15, weight: .semibold))
                .foregroundStyle(Color.faint)
        }
    }

    /// 이 앱에서 가장 무거운 한 줄이다.
    ///
    /// 그래서 **추정할 수 없으면 만들지 않는다.** 은퇴 후 생활비를 넣지 않으면
    /// 인출 자체를 가정하지 않으므로 이 줄도 나오지 않는다.
    @ViewBuilder
    private func depletionRow(_ plan: Plan, _ result: ProjectionResult) -> some View {
        if plan.monthlyRetirementSpending.minorUnits > 0 {
            if let depletion = result.depletion {
                let year = Calendar.app.component(.year, from: depletion)
                LabeledContent("자산 고갈") {
                    Text(verbatim: "\(year)년 (은퇴 \(year - plan.retirementYear)년 뒤)")
                        .font(.figure(13, weight: .medium))
                        .foregroundStyle(Color.loss)
                }
            } else {
                LabeledContent("자산 고갈") {
                    Text(verbatim: "\(plan.horizonYear)년까지 안 바닥남")
                        .font(.figure(13, weight: .medium))
                        .foregroundStyle(Color.gain)
                }
            }
        }
    }

    private func achievement(_ value: Money, _ target: Int) -> String {
        guard target > 0 else { return "—" }
        let ratio = Decimal(value.minorUnits) / Decimal(target)
        return "\(PercentFormatter.oneDecimal(ratio))%"
    }

    private var currentYear: Int { Calendar.app.component(.year, from: .now) }

    private var currentBalance: Money {
        ValuationCache.shared.familyRollUp(holdings).netWorth
    }

    /// **여기서 잠근다.** 네 곳에서 쓰이므로 부르는 쪽마다 적으면 하나를
    /// 빠뜨리고, 빠뜨린 하나로 참가자가 가구 전체의 가정을 바꿀 수 있다.
    ///
    /// **`.disabled` 로는 부족했다.** 손대지 못하게는 하지만 화면이 그대로라
    /// (스크린샷이 픽셀 단위로 같았다) 잠긴 줄을 알 수가 없다. 그래서 아예
    /// 스테퍼를 안 세우고 값만 적는다 — 다른 화면에서 버튼을 안 세운 것과 같다.
    @ViewBuilder
    private func percentRow(_ title: String, _ value: Binding<Int>,
                            range: ClosedRange<Int>, step: Int) -> some View {
        if canManageHousehold {
            // 누르는 즉시 숫자만, 모델에는 손 멈춘 뒤 (166번).
            PercentStepper(title: title, basisPoints: value, range: range, step: step)
        } else {
            readOnlyRow(title, percentText(value.wrappedValue, step: step))
        }
    }

    private func percentText(_ value: Int, step: Int) -> String {
        step % 100 == 0
            ? "\(PercentFormatter.integer(Decimal(value) / 10_000))%"
            : "\(PercentFormatter.oneDecimal(Decimal(value) / 10_000))%"
    }

    /// 보기 전용일 때 `MoneyField` 자리에 세우는 줄. `원` 까지 같이 적는다 —
    /// 안 그러면 한 화면에 `4,100,000 원` 과 `4,100,000` 이 섞인다.
    /// `실제 넣는 금액` 줄의 값 — 계획대로면 `계획대로`, 다르게 넣는 중이면 그 금액.
    private func actualSummary(_ plan: Plan) -> String {
        let schedule = plan.contributionSchedule(members: members.filter { !$0.isGone })
        guard schedule.deviation(asOf: .now) != nil else { return "계획대로" }
        return Won.abbreviated(schedule.paid(on: .now), suffix: "원")
    }

    private func readOnlyMoney(_ title: String, _ minorUnits: Int) -> some View {
        readOnlyRow(title, Won.grouped(minorUnits) + " 원")
    }

    /// 보기 전용일 때 입력칸 자리에 세우는 줄. 값은 그대로 읽힌다.
    /// 대표가 누구이고 생년 · 은퇴 나이가 무엇인지를 한 줄로. 이것이 바뀔 때만
    /// 계획의 은퇴 연도를 다시 맞춘다.
    private var headStamp: String? {
        members.familyHead.map { "\($0.objectID.uriRepresentation().absoluteString)-\($0.birthYear)-\($0.targetRetirementAge)" }
    }

    /// **연도 옆에 가장(첫 구성원)의 그 해 나이** — ` (52세)` (168번).
    ///
    /// 구성원 폼(151번)과 1페이지 로드맵(27번)에는 있는데 계획 탭에만 없었다.
    /// 연도만 있으면 "그때 내가 몇 살인가" 를 머리로 계산해야 한다. 가장의
    /// 정의는 1페이지와 같다 — `familyHead`. 구성원이 없으면 아무것도 안 붙인다.
    private func headAgeSuffix(inYear year: Int) -> String {
        guard let head = members.familyHead else { return "" }
        let age = year - head.birthYear
        return age >= 0 ? " (\(age)세)" : ""
    }

    private func readOnlyRow(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Text(value)
                .font(.figure(15, weight: .medium))
                .foregroundStyle(Color.bodyText)
        }
    }
}
