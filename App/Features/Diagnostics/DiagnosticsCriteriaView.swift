import Core
import CoreData
import SwiftUI

/// 진단 기준. **전부 사용자가 정한다.**
///
/// 기본값은 널리 쓰이는 수치일 뿐 정답이 아니다. 4% 규칙도, 부동산 35%도,
/// 미국 50%도 마찬가지다. 앱이 정답을 아는 척하면 사용자는 자기 기준을
/// 세우지 못하고, 그러면 규칙이 자기 것이 되지 않는다.
struct DiagnosticsCriteriaView: View {
    @ObservedObject var plan: Plan
    @Environment(\.dismiss) private var dismiss
    /// 미국 목표 줄을 누르면 가족 자산 배분을 이 시트 안에서 민다 (171번).
    /// `NavigationLink` 는 시트 안 `Form` 에서 눌러도 안 열렸다 (빌드 97 8번).
    /// `isPresented` 대신 `item` (docs/24 — iOS 27 SDK 빌드에서 `isPresented` 가 밀어 넣지 못했다).
    @State private var allocationRoute: FamilyAllocationRoute?
    /// 한도 계좌 줄을 누르면 그 계좌 편집을 이 시트 위에 띄운다 (239번). 한도 · 납입액의 원본은 계좌 하나다 —
    /// 여기서 따로 적는 칸을 만들지 않고 찾아가는 길만 낸다(171번 미국 목표와 같은 규칙).
    @State private var editingAccount: Account?
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @Environment(\.self) private var environment

    /// 가족의 한도 계좌(IRP · 연금저축 · ISA) — 구성원 순서 · 계좌 순서대로, 보관한 계좌는 빼고.
    private var limitAccounts: [Account] {
        members.flatMap(\.sortedAccounts).filter { $0.kind.hasContributionLimit && !$0.isArchived }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    MoneyField(title: "은퇴 후 월 생활비", minorUnits: $plan.monthlySpendingMinor)
                    percentRow("인출률", $plan.withdrawalRateBP, range: 200...800, step: 25)
                } header: {
                    Text("은퇴 필요 자금")
                } footer: {
                    if let required = Diagnostics.requiredNestEgg(
                        monthlySpending: plan.monthlySpending,
                        extraAnnual: plan.extraAnnualSpending,
                        withdrawalRate: plan.withdrawalRate) {
                        // 계획 탭의 목표 금액 자동 계산과 **같은 숫자**다 (154번).
                        Text("필요 자금 \(Won.abbreviated(required, suffix: "원")) — 은퇴 뒤 한 해에 쓸 돈(월 생활비 × 12 + 연 취미 · 여행 + 연 병원비)을 인출률로 나눈 값입니다. 4%면 25배, 3.5%면 약 28.6배가 됩니다.")
                    } else {
                        Text("월 생활비를 넣으면 필요 자금을 계산합니다. 지금 쓰는 생활비에서 출퇴근·교육비를 빼고 의료비를 더하면 대략 맞습니다.")
                    }
                }

                Section {
                    // **읽기 전용 합계** (240번, 12-04 사용자: "가족 합계칸은 … 합을 보여주기만 하고 입력방법을 아래에 안내").
                    // 원본은 구성원마다의 `월 소득` 이다 — 정하는 자리를 하나로(171 · 239 와 같은 규칙).
                    HStack {
                        Text("가족 월 소득")
                            .foregroundStyle(Color.ink)
                        Spacer()
                        Text(familyIncome > 0 ? Won.abbreviated(Money(minorUnits: familyIncome, currency: .krw), suffix: "원") : "없음")
                            .font(.figure(13))
                            .foregroundStyle(Color.muted)
                    }
                    percentRow("최소 저축률", $plan.savingsFloorBP, range: 0...5_000, step: 100)
                } header: {
                    Text("선저축")
                } footer: {
                    Text(incomeFooter)
                }

                Section {
                    percentRow("부동산 · 전월세보증금 상한", $plan.illiquidCapBP,
                               range: 0...10_000, step: 100)
                } header: {
                    Text("부동산 비중")
                } footer: {
                    Text("부동산은 팔지 않으면 생활비로 쓸 수 없습니다. 비중이 크면 자산은 많은데 쓸 돈이 없는 노후가 됩니다. 부동산 · 전월세보증금 계좌를 순자산으로 나눕니다 — 받을 돈과 투자 계좌의 리츠는 넣지 않습니다. 기본은 35% 입니다.")
                }

                Section {
                    // 미국 목표는 한 군데다 (A4). 가족 자산 배분에 적혀 있으면 그것을
                    // 읽고 여기서는 안 고친다 — 두 화면이 다른 값을 말하지 않게.
                    if let bp = plan.familyUSTargetBP {
                        // **줄을 누르면 가족 자산 배분이 열린다** (171번). 원본은 거기
                        // 하나다 — 지역 목표는 한국 · 미국 · 그 외가 합쳐 100 이라
                        // 여기서 미국만 고칠 수 없다. 대신 찾아가는 길을 한 번으로.
                        Button {
                            allocationRoute = FamilyAllocationRoute()
                        } label: {
                            HStack {
                                Text("미국 목표 비중")
                                    .foregroundStyle(Color.ink)
                                Spacer()
                                Text("\(PercentFormatter.integer(Decimal(bp) / 10_000))% · 가족 자산 배분")
                                    .font(.figure(13))
                                    .foregroundStyle(Color.muted)
                                Image(systemName: "chevron.right")
                                    .font(.scaled(11, weight: .semibold))
                                    .foregroundStyle(Color.faint)
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        percentRow("미국 목표 비중", $plan.usTargetBP, range: 0...10_000, step: 100)
                    }
                    // 허용 오차는 아래 `목표 비중 허용 오차` 하나를 같이 쓴다 (173번).
                } header: {
                    Text("국가 배분")
                } footer: {
                    // 바닥글은 설명이라 굵은 글씨를 쓰지 않는다 (174번).
                    Text(plan.familyUSTargetBP != nil
                         ? "미국 목표는 가족 자산 배분의 지역 목표입니다 — 한국 · 미국 · 그 외가 합쳐 100% 라 거기서 함께 정합니다. 줄을 누르면 그 화면이 열립니다. 허용 오차는 아래 목표 비중 허용 오차를 같이 씁니다."
                         : "투자자산 기준이고 기본은 미국 50 · 한국 50입니다. 가족 자산 배분에서 지역 목표를 적으면 그 값을 씁니다. 나머지가 전부 한국이라고 보지 않습니다 — 그 외 국가도 따로 셉니다. 허용 오차는 아래 목표 비중 허용 오차를 같이 씁니다.")
                }

                // 계좌 안 종목이 목표에서 얼마나 벗어나면 말해 줄지
                // (docs/08-feedback.md 20번).
                Section {
                    percentRow("목표 비중 허용 오차", $plan.driftToleranceBP,
                               range: 100...2_000, step: 100)
                } header: {
                    Text("목표 비중")
                } footer: {
                    Text("계좌 안 종목이 목표에서 이만큼 벗어나면 초과·부족으로 알립니다. 기본 ±3%p — 목표 20%인 종목은 17~23% 안이면 조용합니다. 좁게 잡을수록 자주 알립니다.")
                }

                // **한 주제는 한 구역** (176번). 예전에는 이 화면에 세제혜택 계좌가
                // 두 구역으로 갈라져 있었다 — 여기 안내 한 줄, 맨 아래 채우는 순서.
                // 그 사이에 `볼 규칙` 일곱 줄이 끼어 맨 아래 것이 외따로 떠 보였고,
                // 세법 고지도 두 번 적혀 있었다. 하나로 합친다.
                Section {
                    // **계좌별 연간 한도** (239번, 12-04 사용자: "순서는 설정이 가능한데 금액 설정을 넣는 부분이 없는 것 같아").
                    // 한도의 원본은 계좌 하나라 여기서는 보이고, 누르면 그 계좌 편집이 뜬다. 납입액은 받지 않는다(같은 239번).
                    if limitAccounts.isEmpty {
                        Text("IRP · 연금저축 · ISA 계좌가 아직 없습니다. 자산 탭에서 계좌를 만들면 여기에 연간 한도가 보입니다.")
                            .font(.scaled(12))
                            .foregroundStyle(Color.muted)
                    } else {
                        ForEach(limitAccounts) { account in
                            limitRow(account)
                            // **올해 넣은 돈** (267번, 12-12 사용자: "한도를 설정하고 올해 넣은 금액을 입력해서 자동으로 한도채움
                            // 여부를 표시"). 265번의 `올해 채움` 스위치를 금액 칸으로 바꿨다 — 같은 저장 칸이라 켜 둔 스위치는
                            // "한도만큼 넣음" 으로 그대로 이어진다. 한도를 넣은 계좌만.
                            if account.annualLimitMinor > 0 {
                                contributionRows(account)
                            }
                        }
                    }
                    // 채우는 순서. 예전에는 상수였고 주석에 "설정에서 고칠 수
                    // 있어야 한다" 고 적혀 있었다 (47번). 진단을 끄면 함께 숨는다.
                    if plan.enabledDiagnoses.contains(.taxAdvantagedOrder) {
                        ForEach(plan.contributionOrder, id: \.self) { kind in
                            HStack {
                                Text(kind.label)
                                Spacer()
                                Text(verbatim: "\((plan.contributionOrder.firstIndex(of: kind) ?? 0) + 1)")
                                    .font(.figure(13))
                                    .foregroundStyle(Color.faint)
                            }
                        }
                        .onMove { offsets, destination in
                            var order = plan.contributionOrder
                            order.move(fromOffsets: offsets, toOffset: destination)
                            plan.contributionOrder = order
                        }
                    }
                } header: {
                    Text("세제혜택 계좌")
                } footer: {
                    Text(plan.enabledDiagnoses.contains(.taxAdvantagedOrder)
                         ? "계좌 줄을 누르면 그 계좌의 연간 한도를 고칩니다. 한도를 넣은 계좌는 `올해 넣은 돈` 을 적어 두면 남은 금액을 보여 드리고, 한도에 닿으면 진단이 연말에 그 계좌는 다시 묻지 않고 자산 탭에 `한도 채움` 띠지가 붙습니다. 다 넣었으면 `다 채움` 한 번이면 됩니다. 적어 둔 금액 기준이라 넣을 때마다 고치거나, 연말에 증권사 앱 금액으로 한 번 맞추세요. 새해가 되면 0 부터 다시 셉니다. 아래는 끌어서 채우는 순서를 바꿉니다 — 진단이 10월부터 연말까지 이 순서로 챙기라고 알립니다(ISA 만 남으면 알리지 않습니다 — 못 채운 한도가 다음 해로 넘어갈 수 있습니다). 이 앱은 세법을 따라가지 않습니다 — 한도가 바뀌면 직접 고치세요."
                         : "이 앱은 세법을 따라가지 않습니다. 한도가 바뀌면 직접 고치세요 — 앱에 숫자를 박아 두면 세법이 바뀐 뒤 조용히 틀린 조언을 하게 됩니다.")
                }
                // **어떤 규칙을 볼지도 사용자가 정한다** (docs/08-feedback.md 47번).
                // 쓰지 않는 규칙이 늘 `조치` 로 떠 있으면 나머지 여섯까지 같이
                // 무시하게 된다 — 그게 진단 화면이 죽는 방식이다.
                Section {
                    ForEach(DiagnosisKind.allCases) { kind in
                        Toggle(kind.title, isOn: binding(for: kind))
                            .font(.scaled(14))
                    }
                } header: {
                    Text("볼 규칙")
                } footer: {
                    Text("끈 규칙은 진단 화면과 현황판 요약에서 빠집니다. 나중에 다시 켜면 그대로 돌아옵니다 — 기준값은 지워지지 않습니다.")
                }

            }
            .environment(\.editMode, .constant(.active))
            // 생활비 · 인출률을 여기서 고쳐도 목표 금액이 바로 따라오게 (247번 — 예전에는 계획 탭만 썼다).
            .onChange(of: plan.autoTargetKey) { _, _ in plan.refreshAutoTarget() }
            .onChange(of: plan.editFingerprint) { previous, _ in
                guard !previous.isEmpty else { return }
                plan.touch()
            }
            // 넓은 화면에서 라벨과 값이 양 끝으로 벌어지지 않게 (161번).
            .readableWidth()
            .navigationTitle("진단 기준")
            .navigationDestination(item: $allocationRoute) { _ in FamilyAllocationView() }
            .sheet(item: $editingAccount) { account in
                AccountEditView(account: account, isNew: false).saveFailureBand()
            }
            .navigationBarTitleDisplayMode(.inline)
            // 금액 칸의 `만 · 억 · 완료` 띠 (152번 3-1).
            .moneyKeyboardBar()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("완료") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }

    /// 가족 월 소득 — 진단 · 궤적이 쓰는 것과 같은 셈(`Plan.familyMonthlyIncomeMinor`).
    private var familyIncome: Int { plan.familyMonthlyIncomeMinor(members) }

    /// 누가 얼마인지와 적는 곳 (240번). 구성원 소득이 하나도 없고 예전에 이 화면 칸에 적은 값이 있으면 그 값을 쓰고 있다고 밝힌다.
    private var incomeFooter: String {
        let howTo = "구성원마다 자산 탭 → 구성원 줄의 편집 → 월 소득에서 적습니다."
        let parts = members.compactMap { member -> String? in
            let income = member.monthlySalaryMinor + member.otherIncomeMinor
            guard income > 0 else { return nil }
            return "\(member.name.isEmpty ? "이름 없음" : member.name) \(Won.abbreviated(Money(minorUnits: income, currency: .krw), suffix: "원"))"
        }
        if !parts.isEmpty {
            return parts.joined(separator: " · ") + ". " + howTo + " 이 합계가 선저축 비율 진단과 궤적에 쓰입니다."
        }
        if plan.monthlyIncomeMinor > 0 {
            return "예전에 이 화면에 적은 값을 쓰고 있습니다. " + howTo + " 한 사람이라도 적으면 그 합계로 바뀝니다."
        }
        return "아직 아무도 적지 않았습니다. " + howTo
    }

    /// 한도 계좌 한 줄 — `아빠 · IRP` · 오른쪽 `한도 300만원`. 고칠 수 있으면 누르면 계좌 편집 (239번).
    /// 납입액은 보이지 않는다 — 진단이 더 읽지 않는다(증권사 앱에서 본다).
    @ViewBuilder
    private func limitRow(_ account: Account) -> some View {
        let limit = account.annualLimitMinor
        let label = [account.owner?.name, account.name.isEmpty ? account.kind.label : account.name]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let content = HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(Color.ink)
            Spacer(minLength: 8)
            Text(limit > 0 ? "한도 \(Won.abbreviated(Money(minorUnits: limit, currency: .krw), suffix: "원"))" : "한도 안 넣음")
                .font(.figure(12.5))
                .foregroundStyle(Color.muted)
            if environment.mayEdit(account.owner) {
                Image(systemName: "chevron.right")
                    .font(.scaled(11, weight: .semibold))
                    .foregroundStyle(Color.faint)
            }
        }
        if environment.mayEdit(account.owner) {
            Button { editingAccount = account } label: { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }

    /// 한도 계좌 아래 `올해 넣은 돈` 칸 · 남은 금액 · `다 채움` (267번). 고칠 수 없는 사람에게는 글자로만.
    @ViewBuilder
    private func contributionRows(_ account: Account) -> some View {
        let limit = account.annualLimitMinor
        let paid = account.contributedMinor(in: Calendar.app.component(.year, from: .now))
        if environment.mayEdit(account.owner) {
            MoneyField(title: "올해 넣은 돈", minorUnits: contributionBinding(account))
                .padding(.leading, 12)
        }
        HStack(alignment: .firstTextBaseline) {
            Text(account.isFilledThisYear
                 ? "다 채움"
                 : paid > 0
                    ? "\(Won.abbreviated(Money(minorUnits: paid, currency: .krw), suffix: "원")) / \(Won.abbreviated(Money(minorUnits: limit, currency: .krw), suffix: "원")) · \(Won.abbreviated(Money(minorUnits: limit - paid, currency: .krw), suffix: "원")) 남음"
                    : "올해 넣은 돈을 아직 안 적었습니다")
                .font(.figure(12))
                .foregroundStyle(account.isFilledThisYear ? Color.gain : Color.muted)
            Spacer(minLength: 8)
            if !account.isFilledThisYear, environment.mayEdit(account.owner) {
                Button("다 채움") {
                    contributionBinding(account).wrappedValue = limit
                }
                .font(.scaled(13, weight: .medium))
                .buttonStyle(.borderless)
            }
        }
        .padding(.leading, 12)
    }

    /// `올해 넣은 돈` (267번). 그해 넣은 돈 칸을 그대로 읽고 쓴다 — 239번에 화면에서 뺀 칸을 다시 쓴다(모델 그대로).
    /// 해가 바뀌면 그 칸이 작년 것이 되어 0 으로 읽힌다(`contributedMinor(in:)`). `다 채움` 은 한도를 적는다.
    private func contributionBinding(_ account: Account) -> Binding<Int> {
        let year = Calendar.app.component(.year, from: .now)
        return Binding(
            get: { account.contributedMinor(in: year) },
            set: { value in
                account.annualContributionMinor = max(value, 0)
                account.annualContributionYear = year
            }
        )
    }

    /// 규칙 하나의 켜짐. 계획의 `enabledDiagnoses` 를 그대로 읽고 쓴다.
    private func binding(for kind: DiagnosisKind) -> Binding<Bool> {
        Binding(
            get: { plan.enabledDiagnoses.contains(kind) },
            set: { on in
                var kinds = plan.enabledDiagnoses
                if on { kinds.insert(kind) } else { kinds.remove(kind) }
                // 전부 끄면 진단 화면이 통째로 비어 고장 난 것처럼 보인다.
                // 마지막 하나는 못 끄게 한다.
                guard !kinds.isEmpty else { return }
                plan.enabledDiagnoses = kinds
            }
        )
    }

    private func percentRow(_ title: String, _ value: Binding<Int>,
                            range: ClosedRange<Int>, step: Int) -> some View {
        // 계획 탭 · 계좌 편집과 같은 부품이다 (166번) — 누르는 즉시 숫자만.
        PercentStepper(title: title, basisPoints: value, range: range, step: step)
    }
}
