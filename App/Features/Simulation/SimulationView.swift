import Core
import CoreData
import SwiftUI

/// What-if — "월 30만원 더 넣으면 얼마나 달라지나"에 답하는 화면.
///
/// 계획 탭이 **가정을 정하는 곳**이라면 여기는 **가정을 흔들어 보는 곳**이다.
///
/// **이 화면은 계획을 쓰지 않는다.** 예전에는 [계획에 반영]·[되돌리기] 버튼이
/// 있었는데, 계획 수립은 계획 탭이 하고 여기는 "지금 자산에서 손잡이를 돌리면
/// 무슨 일이 나는지" 를 보는 곳이라 걷어냈다 (docs/08-feedback.md 3번).
/// 쓰는 경로가 없으니 무심코 돌린 슬라이더가 계획을 덮어쓸 일도 없다.
struct SimulationView: View {
    // 금액 가리기는 UserDefaults 를 직접 읽는다. 여기서 @AppStorage 로 한 번
    // 더 붙잡아야 토글한 순간 이 화면이 다시 그려진다.
    @AppStorage(AmountPrivacy.key) private var hideAmounts = false

    @Environment(\.managedObjectContext) private var context
    /// **손잡이는 누구나 돌린다.** 이 화면은 계획을 바꾸지 않으므로
    /// 보기 전용이어도 막을 이유가 없다 — 막으면 남는 것이 그림 한 장뿐이다.
    /// 다만 이름 붙여 **저장하는 것**은 가족이 함께 보는 목록에 남으므로 잠근다.
    @Environment(\.canEdit) private var canEdit
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched private var holdings: [Holding]
    @Fetched(sort: \CashEvent.date) private var cashEvents: [CashEvent]
    @Fetched(sort: \IncomeStream.sortIndex) private var incomes: [IncomeStream]
    @Fetched(sort: \Member.sortIndex) private var members: [Member]

    @Fetched(sort: \Scenario.createdAt) private var scenarios: [Scenario]
    /// **손잡이는 `PlanTabView` 가 들고 있는다** (281번). 이 화면은 `만약에` 를 고른 동안에만 있어서,
    /// 여기에 `@State` 로 두면 `계획` 을 다녀올 때마다 돌려 보던 값이 사라진다.
    let memory: WhatIfMemory
    private var knobs: Knobs? {
        get { memory.knobs }
        nonmutating set { memory.knobs = newValue }
    }
    @State private var isNamingScenario = false
    @State private var scenarioName = ""

    /// **손잡이 값을 눌러 숫자로 넣는다** (101번, D1). 손잡이로 410만원을 딱
    /// 맞추기 어렵다. 값 글자를 누르면 입력창이 뜬다.
    private struct NumericPrompt: Identifiable {
        enum Kind { case manWon, year, percent }
        let id = UUID()
        let title: String
        let kind: Kind
        let range: ClosedRange<Int>
        let step: Int
        let apply: (Int) -> Void

        var placeholder: String {
            switch kind {
            case .manWon: return "만원 단위 (410)"
            case .year: return "연도 (2049)"
            case .percent: return "% (8.0)"
            }
        }

        /// 입력 글자를 손잡이 단위로. 범위와 눈금에 맞춘다.
        func value(from text: String) -> Int? {
            let cleaned = text.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
            guard let decimal = Decimal(string: cleaned) else { return nil }
            let raw: Decimal
            switch kind {
            case .manWon: raw = decimal * 10_000
            case .year: raw = decimal
            case .percent: raw = decimal * 100
            }
            // **자르기 전에 죽으면 안 된다** (159번). 자릿수를 길게 치면
            // `Int(...)` 가 범위를 넘어 그 자리에서 트랩이었다 — 아래 `min/max`
            // 는 그 뒤에야 불린다.
            let number = (raw as NSDecimalNumber).doubleValue
            let steps = SafeMath.clampedInt((number / Double(step)).rounded())
            let (snapped, overflowed) = steps.multipliedReportingOverflow(by: step)
            guard !overflowed else { return number > 0 ? range.upperBound : range.lowerBound }
            return min(max(snapped, range.lowerBound), range.upperBound)
        }
    }

    @State private var prompt: NumericPrompt?
    @State private var promptText = ""
    /// **마지막 계산 결과도 `PlanTabView` 가 든다** (281번). 여기에 `@State` 로 두면 `계획` 을 다녀올 때마다
    /// 큰 숫자가 `—` 로, 그림이 빈 채로 잠깐 선다 — 탭이 따로였을 때는 화면이 살아 있어 마지막 값이 그대로 보였다.
    private var outcome: SimulationOutcome? {
        get { memory.outcome }
        nonmutating set { memory.outcome = newValue }
    }
    /// 셈법 설명을 펼쳤나 (152번 2-7). 화면을 떠나면 다시 접힌다 —
    /// 한 번 읽고 나면 자리를 차지하지 않는 것이 이 접기의 목적이다.
    @State private var showsExplanation = false
    @State private var isCalculating = false

    /// 다시 계산해야 하는지 판단하는 키. 둘 다 값 타입이라 그대로 비교된다.
    struct RunKey: Hashable, Sendable {
        var baseline: ProjectionInput
        var knobs: Knobs
    }

    /// 사용자가 돌리는 손잡이. 전부 값 타입이라 계산 스레드로 그대로 넘어간다.
    struct Knobs: Hashable, Sendable {
        var monthlyMinor: Int
        var retirementYear: Int
        var returnBP: Int
        /// 은퇴 후 기대수익률. 계획의 값에서 출발한다 (67번).
        var postReturnBP: Int
        /// 물가 상승률. 계획과 같은 변수다 — 생활비·연금·실질가치가 전부 여기 걸린다.
        var inflationBP: Int
        /// 연 변동성. 0이면 밴드가 한 줄로 붙는다.
        var volatilityBP: Int
        /// **시장이 한 번 빠진 데서 다시 굴린다** (284번 · K12). 0 이면 지금 금액 그대로. 손잡이는 없고
        /// `한 번 눌러 보기` 의 단추로만 켠다 — 시나리오에는 담지 않는다(저장 칸이 없다).
        var marketDropBP = 0
    }

    var body: some View {
        // 탐색 틀과 맨 위 단추는 `PlanTabView` 가 쥔다 (281번). 여기는 그 안의 `만약에` 쪽 본문이다 —
        // 예전에는 `시뮬레이션` 이라는 탭이었다.
        Group {
            if let plan = Plan.primary(plans) {
                content(plan)
            } else {
                MissingPlanView()
            }
        }
        .readableWidth()
        // 머리글의 작은 아이콘은 손잡이까지 내려가면 안 보인다 (166번).
        .reportsProgress("반영 중", when: isCalculating)
        .background(Color.ground)
    }

    @ViewBuilder
    private func content(_ plan: Plan) -> some View {
        let baseline = plan.projectionInput(from: currentBalance, cashEvents: cashEvents, incomes: incomes, members: members)
        let current = knobs ?? Knobs(plan, members: members)

        ScrollView {
            VStack(spacing: 14) {
                headline(plan, current)
                // **단추는 맨 위 숫자 바로 아래** (295번). 예전에는 그래프 아래였다 — 탭 첫 화면에 머리가 생기며(294번)
                // 화면이 69pt 쯤 내려가, 6.3인치에서 단추가 탭 줄 뒤로 가려졌다. 누르면 바뀌는 숫자와 단추가
                // 화면 크기와 상관없이 한 화면에 있어야 한다(284번의 뜻) — 그래프는 그 아래에서 따라온다.
                presetCard(plan, current)
                chartCard(plan, knobs: current, changed: current != Knobs(plan, members: members))
                knobCard(plan, current)
                resetRow(plan, current)
                spreadCard
                scenarioCard(current)
                disclaimer
            }
            .padding(14)
        }
        .task(id: RunKey(baseline: baseline, knobs: current)) {
            // 손잡이를 돌릴 때마다 이전 계산은 자동으로 취소된다.
            // 잔고가 바뀌어도(주간 점검 직후) 다시 돈다 — 그래서 baseline 도 키에 넣는다.
            await recalculate(baseline: baseline, knobs: current)
        }
        .onAppear {
            // 처음 열었거나, **떠나 있는 동안 계획이 바뀌었으면** 손잡이를 계획에 맞춘다 (155 · 281번).
            // 이 화면은 `만약에` 를 고른 동안에만 있어서 아래 `onChange` 가 그 사이의 변화를 못 본다.
            let planned = Knobs(plan, members: members)
            if knobs == nil || memory.planned != planned { knobs = planned }
            memory.planned = planned
            // CI 스크린샷이 단추를 켠 모습을 찍게 (284번) — `-whatIfPreset drop`(monthly · retire · return · drop).
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-whatIfPreset"), arguments.indices.contains(index + 1),
               let preset = presets(plan, planned).first(where: { $0.id == arguments[index + 1] }) {
                knobs = preset.toggled
            }
        }
        // **계획이 바뀌면 손잡이를 거기에 맞춘다** (155번).
        //
        // 예전에는 화면을 처음 만들 때 한 번만 가져왔다. 그래서 계획에서 월 적립이나
        // 기대수익률을 고치고 넘어오면 **손잡이는 옛 값을 들고 있었다** — 바꿔 보려고
        // 온 사람이 무엇에서 출발했는지 모르는 채로 돌리게 된다.
        //
        // 계획이 **달라진 그 순간에만** 맞춘다. 계획이 그대로면 아무 일도
        // 없으므로, 돌려 보던 값을 뺏지 않는다. 이 화면이 떠 있는 동안의 변화(다른 기기 ·
        // 주간 점검)는 여기서, 떠나 있던 동안의 변화는 위 `onAppear` 가 잡는다(281번).
        .onChange(of: Knobs(plan, members: members)) { _, planned in
            knobs = planned
            memory.planned = planned
        }
    }

    /// 손잡이가 계획과 다를 때만 뜨는 되돌리기 (155번). 예전에는 앱을 껐다
    /// 켜는 것 말고 계획 값으로 돌아올 길이 없었다.
    @ViewBuilder
    private func resetRow(_ plan: Plan, _ current: Knobs) -> some View {
        let planned = Knobs(plan, members: members)
        if current != planned {
            Button {
                knobs = planned
            } label: {
                Label("계획 값으로 되돌리기", systemImage: "arrow.uturn.backward")
                    .font(.scaled(12.5))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.brand)
        }
    }

    // MARK: - 헤드라인

    @ViewBuilder
    private func headline(_ plan: Plan, _ knobs: Knobs) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "\(knobs.retirementYear)년 예상")
                .font(.scaled(11.5))
                .foregroundStyle(Color.muted)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(outcome.map { Won.abbreviated($0.expected, suffix: "원") } ?? "—")
                    .font(.figure(26, weight: .bold))
                    .foregroundStyle(Color.ink)
            }

            if let outcome, outcome.delta.minorUnits != 0 {
                Text(deltaText(outcome.delta))
                    .font(.figure(12.5, weight: .medium))
                    .foregroundStyle(outcome.delta.minorUnits > 0 ? Color.gain : Color.loss)
            } else if let outcome, outcome.expected.isZero {
                // 자료가 없으면 "0원 · 계획 그대로" 만 보였다 (194번 U9).
                Text("자산 탭에 종목을, 위의 계획에 월 적립을 넣으면 계산됩니다.")
                    .font(.scaled(11.5))
                    .foregroundStyle(Color.faint)
            } else {
                Text("계획 그대로입니다. 아래 손잡이를 돌려 보세요.")
                    .font(.scaled(11.5))
                    .foregroundStyle(Color.faint)
            }

            if let outcome {
                Text("오늘 돈으로 \(Won.abbreviated(outcome.expectedReal, suffix: "원"))")
                    .font(.figure(11.5))
                    .foregroundStyle(Color.muted)
            }
            // 손잡이에는 안 보이는 가정이라 큰 숫자 곁에 적는다 (284번).
            if knobs.marketDropBP != 0 {
                Text("지금 투자자산이 \(PercentFormatter.integer(Decimal(knobs.marketDropBP) / 10_000))% 빠진 데서 굴린 값입니다")
                    .font(.scaled(11.5))
                    .foregroundStyle(Color.loss)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    // MARK: - 한 번 눌러 보기 (284번 · K12)

    /// 손잡이 하나를 계획 값에서 한 걸음 옮기는 단추. 켜져 있으면 다시 눌러 그 손잡이만 계획 값으로 돌린다.
    /// 켜짐은 따로 들지 않는다 — 손잡이가 그 자리에 있으면 켜진 것이다(손으로 돌려 맞춰도 켜진다).
    private struct Preset: Identifiable {
        let id: String
        let title: String
        let isOn: Bool
        /// 눌렀을 때의 손잡이.
        let toggled: Knobs
    }

    private func presets(_ plan: Plan, _ current: Knobs) -> [Preset] {
        let planned = Knobs(plan, members: members)
        var list: [Preset] = []
        func add(_ id: String, _ title: String, _ path: WritableKeyPath<Knobs, Int>, _ target: Int) {
            let base = planned[keyPath: path]
            // 옮길 자리가 계획 값과 같으면(수익률이 이미 0%) 단추를 내지 않는다.
            guard target != base else { return }
            let isOn = current[keyPath: path] == target
            var next = current
            next[keyPath: path] = isOn ? base : target
            list.append(Preset(id: id, title: title, isOn: isOn, toggled: next))
        }
        add("monthly", "월 10만원 더", \.monthlyMinor, planned.monthlyMinor + 100_000)
        // **이름대로 옮길 수 있을 때만 낸다** (288번). 예전에는 끝값에서 잘라 옮겨서, 은퇴 해가 손잡이 끝이면 1년만
        // (끝을 넘어 있으면 거꾸로) 움직였고 수익률이 1% 아래면 1%p 를 못 내렸다 — 이름과 다른 일을 했다.
        let later = planned.retirementYear + 2
        if ((currentYear + 1)...(currentYear + 50)).contains(later) {
            add("retire", "은퇴 2년 늦게", \.retirementYear, later)
        }
        if planned.returnBP >= 100 {
            add("return", "수익률 1%p 낮게", \.returnBP, planned.returnBP - 100)
        }
        add("drop", "시장이 30% 빠지면", \.marketDropBP, Knobs.marketDropPresetBP)
        return list
    }

    private func presetCard(_ plan: Plan, _ current: Knobs) -> some View {
        let items = presets(plan, current)
        return VStack(alignment: .leading, spacing: 10) {
            Text("한 번 눌러 보기")
                .font(.scaled(12.5, weight: .medium))
                .foregroundStyle(Color.bodyText)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Font.scaledLength(132)), spacing: 8)],
                      alignment: .leading, spacing: 8) {
                ForEach(items) { item in
                    Button {
                        knobs = item.toggled
                    } label: {
                        HStack(spacing: 5) {
                            if item.isOn {
                                Image(systemName: "checkmark")
                                    .font(.scaled(10.5, weight: .bold))
                            }
                            Text(item.title)
                                .font(.scaled(12.5, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(item.isOn ? Color.onBrand : Color.brand)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 8)
                        .background(item.isOn ? Color.brand : Color.brandSoft, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item.isOn ? .isSelected : [])
                }
            }
            Text(current.marketDropBP != 0
                 ? "시장 하락은 계획 수익률로 굴리는 투자자산이 지금 한 번 빠진 데서 다시 굴립니다. 채권 · 금 · 예적금 · 부동산은 그대로 두고, 회복은 가정하지 않습니다."
                 : "누르면 그 손잡이만 계획 값에서 한 걸음 옮깁니다. 다시 누르면 돌아옵니다 — 계획은 바뀌지 않습니다.")
                .font(.scaled(11))
                .foregroundStyle(Color.faint)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground)
    }

    private func deltaText(_ delta: Money) -> String {
        let size = Won.abbreviated(
            Money(minorUnits: abs(delta.minorUnits), currency: .krw), suffix: "원")
        return "계획보다 " + size + (delta.minorUnits > 0 ? " 많다" : " 적다")
    }

    // MARK: - 차트

    private func chartCard(_ plan: Plan, knobs: Knobs, changed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SimulationChart(
                series: visibleSeries(changed: changed),
                targetMinor: plan.targetAmountMinor,
                retirementDate: Plan.endDate(retirementYear: knobs.retirementYear,
                                             notBefore: Calendar.app.startOfDay(for: .now)),
                depletion: outcome?.depletionDate
            )
            legend(plan, knobs: knobs, changed: changed)
            if plan.targetAmountMinor > 0 {
                Divider().overlay(Color.rule).padding(.vertical, 2)
                successGauge
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    /// 손잡이를 안 돌렸으면 `계획대로` 와 `이 설정` 이 완전히 겹친다.
    /// 그 위에 점선을 덧그리면 실선이 점선처럼 보여서 차트가 망가지므로
    /// 겹칠 때는 계획선을 빼고 그린다.
    private func visibleSeries(changed: Bool) -> [SimulationChart.Series] {
        let series = outcome?.series ?? []
        return changed ? series : series.filter { $0.kind != .plan }
    }

    private func legend(_ plan: Plan, knobs: Knobs, changed: Bool) -> some View {
        // **네 시나리오를 색으로 가른다** (docs/08-feedback.md 34·35번).
        // 예전에는 밴드 하나에 `물가만큼만 ~ 연 20%` 라고만 적어서, 어느 선이
        // 어느 가정인지 알 수 없었다 — 게다가 그 세 선의 금액이 실제로 같았다.
        // 큰 글자에서 한 줄에 안 들어가면 두 줄로 (138번).
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                legendItems(changed: changed)
                Spacer(minLength: 4)
                legendTrail(plan, knobs: knobs)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 12) { legendItems(changed: changed) }
                HStack(spacing: 8) { legendTrail(plan, knobs: knobs) }
            }
        }
    }

    @ViewBuilder
    private func legendItems(changed: Bool) -> some View {
        ForEach(SimulationChart.ScenarioKind.allCases) { kind in
            if kind != .plan || changed {
                legendItem(color: kind.color, label: kind.label, dashed: !kind.dash.isEmpty)
            }
        }
    }

    @ViewBuilder
    private func legendTrail(_ plan: Plan, knobs: Knobs) -> some View {
        Text(verbatim: "│ 은퇴 \(knobs.retirementYear)")
            .font(.figure(11))
            .foregroundStyle(Color.muted)
        if plan.targetAmountMinor > 0 {
            Text("목표 " + Won.compact(plan.targetAmount))
                .font(.figure(11))
                .foregroundStyle(Color.muted)
        }
    }

    private func legendItem(color: Color, label: String, dashed: Bool) -> some View {
        HStack(spacing: 4) {
            Capsule()
                .fill(color)
                .frame(width: dashed ? 6 : 12, height: 2.5)
            Text(label)
                .font(.scaled(11))
                .foregroundStyle(Color.muted)
        }
    }

    // MARK: - 성공 확률

    @ViewBuilder
    private var successGauge: some View {
        if let outcome, let probability = outcome.successProbability {
            let percent = Int((probability * 100).rounded())
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("은퇴 때 목표를 넘길 확률")
                        .font(.scaled(12.5, weight: .medium))
                        .foregroundStyle(Color.bodyText)
                    Spacer()
                    Text(verbatim: "\(percent)%")
                        .font(.figure(20, weight: .bold))
                        .foregroundStyle(percent >= 70 ? Color.gain
                                         : (percent >= 40 ? Color.ink : Color.loss))
                }
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.rule)
                        Capsule()
                            .fill(percent >= 70 ? Color.gain
                                  : (percent >= 40 ? Color.dad : Color.loss))
                            .frame(width: geometry.size.width * CGFloat(probability))
                    }
                }
                .frame(height: 6)

                // 확률 하나만 크게 띄우면 "70%면 괜찮은 건가?" 로 끝난다.
                // 무엇을 센 숫자인지 같이 적는다. 횟수는 상수로 적지 않고
                // 실제로 굴린 경로 수를 그대로 쓴다 — 둘이 어긋나면 거짓말이 된다.
                Text(hitCountText(probability, of: outcome.paths))
                    .font(.figure(11))
                    .foregroundStyle(Color.faint)

                // 무엇을 어떻게 센 숫자인지 한 문단. "70%면 괜찮은 건가" 에
                // 답하려면 셈법이 보여야 한다 (68번).
                //
                // **접어 둔다** (152번 2-7). 다섯 줄이 늘 펼쳐져 있어 손잡이가
                // 화면 밖으로 밀려났다. 진단 화면의 `왜 이 기준인가` 와 같은 꼴로
                // 두어, 한 번 읽고 나면 다시 자리를 차지하지 않게 한다.
                Button {
                    showsExplanation.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Text("어떻게 계산하나")
                        Image(systemName: showsExplanation ? "chevron.up" : "chevron.down")
                            .font(.scaled(9))
                    }
                    .font(.scaled(11))
                    .foregroundStyle(Color.brand)
                }
                .buttonStyle(.plain)

                if showsExplanation {
                    Text(probabilityExplanation)
                        .font(.scaled(11))
                        .foregroundStyle(Color.muted)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // 은퇴 뒤 30년을 그릴 때만. "목표는 넘겼는데 바닥나는가" 는
                // 다른 물음이라 따로 적는다 (68번).
                if let survival = outcome.survivalProbability {
                    let survivalPercent = Int((survival * 100).rounded())
                    HStack(alignment: .firstTextBaseline) {
                        Text("끝까지 안 바닥날 확률")
                            .font(.scaled(12))
                            .foregroundStyle(Color.muted)
                        Spacer()
                        Text(verbatim: "\(survivalPercent)%")
                            .font(.figure(14, weight: .semibold))
                            .foregroundStyle(survivalPercent >= 90 ? Color.gain
                                             : (survivalPercent >= 60 ? Color.ink : Color.loss))
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private var probabilityExplanation: String {
        "이 설정의 수익률을 가운데 값으로 두고 연 변동성만큼 해마다 흔들어 여러 번 굴린 결과입니다. "
        + "굴린 경로 중 은퇴 시점의 잔고(액면가)가 계획의 목표 금액을 넘긴 비율이며, "
        + "목표와 잔고 모두 물가를 빼지 않은 값이라 계획 탭의 \"목표의 N%\" 와 같은 기준입니다. "
        + "절반쯤은 이 설정 선보다 낫고 절반쯤은 못한 셈이라, 50%는 \"이 설정 그대로면 딱 목표\" 라는 뜻입니다."
    }

    private func hitCountText(_ probability: Double, of paths: Int) -> String {
        let hits = Int((probability * Double(paths)).rounded())
        return Won.grouped(paths) + "번 굴려 "
            + Won.grouped(hits) + "번 은퇴 시점에 목표(액면)를 넘겼습니다"
    }

    // MARK: - 손잡이

    private func knobCard(_ plan: Plan, _ knobs: Knobs) -> some View {
        let binding = Binding(get: { self.knobs ?? knobs }, set: { self.knobs = $0 })
        return VStack(spacing: 16) {
            slider(
                title: "매월 적립",
                value: binding.monthlyMinor,
                range: 0...max(5_000_000, plannedMonthly(plan) * 2),
                step: 100_000,
                baselineValue: plannedMonthly(plan),
                kind: .manWon,
                display: { Won.abbreviated(Money(minorUnits: $0, currency: .krw), suffix: "원") }
            )
            slider(
                title: "은퇴 연도",
                value: binding.retirementYear,
                range: (currentYear + 1)...(currentYear + 50),
                step: 1,
                baselineValue: plan.retirementYear,
                kind: .year,
                display: { "\($0)년" }
            )
            slider(
                title: "연 기대수익률",
                value: binding.returnBP,
                range: 0...1500,
                step: 25,
                baselineValue: plan.annualReturnBP,
                display: { "\(PercentFormatter.oneDecimal(Decimal($0) / 10000))%" }
            )
            slider(
                title: "은퇴 후 수익률",
                value: binding.postReturnBP,
                range: 0...1500,
                step: 25,
                baselineValue: plan.postRetirementReturnBP,
                display: { "\(PercentFormatter.oneDecimal(Decimal($0) / 10000))%" }
            )
            slider(
                title: "물가 상승률",
                value: binding.inflationBP,
                range: 0...800,
                step: 25,
                baselineValue: plan.inflationBP,
                display: { "\(PercentFormatter.oneDecimal(Decimal($0) / 10000))%" }
            )
            slider(
                title: "연 변동성",
                value: binding.volatilityBP,
                range: 0...3000,
                step: 100,
                baselineValue: Knobs.defaultVolatilityBP,
                display: { "\(PercentFormatter.oneDecimal(Decimal($0) / 10000))%" }
            )
        }
        .padding(14)
        .background(cardBackground)
        .alert(prompt?.title ?? "", isPresented: Binding(get: { prompt != nil },
                                                        set: { if !$0 { prompt = nil } })) {
            TextField(prompt?.placeholder ?? "", text: $promptText)
                .keyboardType(.decimalPad)
            Button("적용") {
                if let prompt, let value = prompt.value(from: promptText) { prompt.apply(value) }
                prompt = nil
            }
            Button("취소", role: .cancel) { prompt = nil }
        } message: {
            Text("범위를 벗어나면 가장 가까운 값으로 맞춥니다.")
        }
    }

    private func slider(
        title: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int,
        baselineValue: Int,
        kind: NumericPrompt.Kind = .percent,
        display: @escaping (Int) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.scaled(12))
                    .foregroundStyle(Color.muted)
                Spacer()
                // 값을 누르면 숫자로 넣는다 (101번).
                Button {
                    promptText = ""
                    prompt = NumericPrompt(title: title, kind: kind, range: range, step: step) { value.wrappedValue = $0 }
                } label: {
                    HStack(spacing: 4) {
                        Text(display(value.wrappedValue))
                            .font(.figure(14, weight: .semibold))
                            .foregroundStyle(value.wrappedValue == baselineValue ? Color.ink : Color.brand)
                        Image(systemName: "keyboard")
                            .font(.scaled(9))
                            .foregroundStyle(Color.faint)
                    }
                }
                .buttonStyle(.plain)
            }
            Slider(
                value: Binding(
                    get: { Double(value.wrappedValue) },
                    set: { value.wrappedValue = Int(($0 / Double(step)).rounded()) * step }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            .tint(Color.brand)
        }
    }

    // MARK: - 분포

    @ViewBuilder
    private var spreadCard: some View {
        if let outcome {
            VStack(spacing: 0) {
                // **네 줄이고 색은 차트의 선과 같다.** 표와 그림이 같은 색이라야
                // 어느 숫자가 어느 선인지 눈으로 잇는다 (35번).
                ForEach(SimulationChart.ScenarioKind.allCases) { kind in
                    if kind != SimulationChart.ScenarioKind.allCases.first {
                        Divider().overlay(Color.rule)
                    }
                    spreadRow(
                        rateLabel(kind.label, outcome.rates[kind] ?? 0),
                        outcome.ends[kind] ?? .zero(.krw),
                        kind.color
                    )
                }
                if outcome.hasDrawdown {
                    Divider().overlay(Color.rule)
                    depletionRow(outcome)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(cardBackground)
        }
    }

    /// `계획대로 · 연 8%` — 무엇을 가정한 줄인지 수익률로 못 박는다.
    private func rateLabel(_ name: String, _ basisPoints: Int) -> String {
        "\(name) · 연 \(PercentFormatter.integer(Decimal(basisPoints) / 10_000))%"
    }

    /// 은퇴 후 인출까지 그릴 때만 나온다. 추정할 수 없으면 만들지 않는다.
    private func depletionRow(_ outcome: SimulationOutcome) -> some View {
        HStack {
            Text("자산 고갈")
                .font(.scaled(12))
                .foregroundStyle(Color.muted)
            Spacer()
            if let year = outcome.depletionYear {
                Text(verbatim: "\(year)년")
                    .font(.figure(14, weight: .medium))
                    .foregroundStyle(Color.loss)
            } else {
                Text("끝까지 안 바닥남")
                    .font(.scaled(13, weight: .medium))
                    .foregroundStyle(Color.gain)
            }
        }
        .padding(.vertical, 10)
    }

    private func spreadRow(_ label: String, _ amount: Money, _ color: Color) -> some View {
        HStack {
            Text(label)
                .font(.scaled(12))
                .foregroundStyle(Color.muted)
            Spacer()
            Text(Won.abbreviated(amount, suffix: "원"))
                .font(.figure(14, weight: .medium))
                .foregroundStyle(color)
        }
        .padding(.vertical, 10)
    }

    // MARK: - 시나리오

    /// 손잡이 조합에 이름을 붙여 둔다. 저장은 계획을 바꾸지 않는다 —
    /// 저장해도 계획은 바뀌지 않는다 — 조합에 이름을 붙여 두는 것뿐이다.
    private func scenarioCard(_ knobs: Knobs) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("시나리오")
                    .font(.scaled(12.5, weight: .medium))
                    .foregroundStyle(Color.bodyText)
                Spacer()
                if canEdit {
                    Button {
                        scenarioName = ""
                        isNamingScenario = true
                    } label: {
                        Label("지금 조합 저장", systemImage: "bookmark")
                            .font(.scaled(12))
                    }
                    // 시장 하락은 시나리오에 담을 칸이 없다 — 켠 채로 저장하면 불러올 때 다른 금액이 나온다 (284번).
                    .disabled(outcome == nil || knobs.marketDropBP != 0)
                }
            }
            if canEdit, knobs.marketDropBP != 0 {
                Text("시장 하락을 켠 동안에는 저장하지 않습니다 — 시나리오에는 하락이 담기지 않습니다.")
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
            }

            if scenarios.isEmpty {
                Text(canEdit
                     ? "마음에 든 조합에 이름을 붙여 두면 손잡이를 다시 돌리지 않아도 됩니다."
                     : "저장해 둔 조합이 없습니다. 손잡이는 마음껏 돌려 보셔도 계획은 바뀌지 않습니다.")
                    .font(.scaled(11))
                    .foregroundStyle(Color.faint)
            } else {
                ForEach(scenarios) { scenario in
                    scenarioRow(scenario, current: knobs)
                }
                // **나란히 견주기** (102번, D2). 둘 이상이면 표로 — 지금 설정도 한 줄.
                if scenarios.count >= 2, let plan = Plan.primary(plans) {
                    compareTable(plan, current: knobs)
                }
            }
        }
        .padding(14)
        .background(cardBackground)
        .alert("시나리오 이름", isPresented: $isNamingScenario) {
            TextField("월 500만 · 5년 더", text: $scenarioName)
            Button("취소", role: .cancel) {}
            Button("저장") { save(knobs) }
        } message: {
            Text("지금 손잡이 위치를 그대로 저장합니다. 계획은 바뀌지 않습니다.")
        }
    }

    /// 은퇴 해 말의 액면가를 오늘 돈으로 (194번 E3). 저장된 시나리오에는 액면가만 있다.
    private func todayMoney(_ nominal: Money, retirementYear: Int, plan: Plan) -> Money {
        let calendar = Calendar.app
        let now = Date.now
        let end = Plan.endDate(retirementYear: retirementYear, notBefore: calendar.startOfDay(for: now))
        let months = max(calendar.dateComponents([.month], from: now, to: end).month ?? 0, 0)
        return nominal.scaled(by: Decimal(1) / Projection.deflator(annual: plan.inflation, months: months))
    }

    private struct CompareRow: Identifiable {
        let id: String
        let name: String
        let monthlyMinor: Int
        let retirementYear: Int
        let returnBP: Int
        let projected: Money
        let isCurrent: Bool
    }

    private func compareTable(_ plan: Plan, current: Knobs) -> some View {
        var rows = scenarios.map {
            CompareRow(id: $0.id.uuidString, name: $0.name.isEmpty ? "이름 없음" : $0.name,
                       monthlyMinor: $0.monthlyMinor, retirementYear: $0.retirementYear,
                       returnBP: $0.returnBP, projected: $0.projected, isCurrent: false)
        }
        if let outcome {
            rows.append(CompareRow(id: "current", name: "지금 설정", monthlyMinor: current.monthlyMinor,
                                   retirementYear: current.retirementYear, returnBP: current.returnBP,
                                   projected: outcome.expected, isCurrent: true))
        }
        let column: CGFloat = Font.scaledLength(62)
        // 큰 글자에서 네 열이 폭을 다 먹어 이름이 잘렸다 (138번). 안 들어가면
        // 옆으로 밀어 보게 한다 — 줄이지도 자르지도 않는다.
        let table = VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("나란히").font(.scaled(11)).foregroundStyle(Color.faint)
                Spacer(minLength: 0)
                ForEach(["월 적립", "은퇴", "수익률", "은퇴 때"], id: \.self) { title in
                    Text(title).font(.scaled(11)).foregroundStyle(Color.faint)
                        .frame(width: column, alignment: .trailing)
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 5)
            Rectangle().fill(Color.rule).frame(height: 1)
            ForEach(rows) { row in
                HStack(spacing: 6) {
                    Text(row.name)
                        .font(.scaled(11.5, weight: row.isCurrent ? .semibold : .regular))
                        .foregroundStyle(row.isCurrent ? Color.brand : Color.ink)
                        .lineLimit(1)
                        .frame(minWidth: Font.scaledLength(56), alignment: .leading)
                    Spacer(minLength: 0)
                    cell(Won.compact(Money(minorUnits: row.monthlyMinor, currency: .krw)), column)
                    cell("\(row.retirementYear)", column)
                    cell("\(PercentFormatter.oneDecimal(Decimal(row.returnBP) / 10000))%", column)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(Won.compact(row.projected))
                            .font(.figure(11.5, weight: .semibold))
                            .foregroundStyle(Color.ink)
                        if plan.targetAmountMinor > 0 {
                            // 목표는 오늘 돈 — 은퇴 해 말의 액면가를 오늘 돈으로 바꿔 견준다 (194번 E3).
                            let real = todayMoney(row.projected, retirementYear: row.retirementYear, plan: plan)
                            let ratio = Decimal(real.minorUnits) / Decimal(plan.targetAmountMinor)
                            Text("목표의 \(PercentFormatter.integer(ratio))%")
                                .font(.figure(11))
                                .foregroundStyle(Color.faint)
                        }
                    }
                    .frame(width: column, alignment: .trailing)
                }
                .padding(.vertical, 6)
                Rectangle().fill(Color.rule).frame(height: 1)
            }
            Text("은퇴 때 금액은 저장할 당시의 계산값입니다. 계획을 고친 뒤에는 다시 불러 저장하세요.")
                .font(.scaled(11))
                .foregroundStyle(Color.faint)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
        }
        return ViewThatFits(in: .horizontal) {
            table
            ScrollView(.horizontal, showsIndicators: false) {
                table.fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private func cell(_ text: String, _ width: CGFloat) -> some View {
        Text(text)
            .font(.figure(11))
            .foregroundStyle(Color.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: width, alignment: .trailing)
    }

    private func scenarioRow(_ scenario: Scenario, current: Knobs) -> some View {
        HStack(spacing: 10) {
            Button {
                // 저장된 시나리오는 넷만 들고 있다. 은퇴 후 수익률·물가는
                // 지금 손잡이 위치를 그대로 둔다 (67번).
                self.knobs = Knobs(monthlyMinor: scenario.monthlyMinor,
                                   retirementYear: scenario.retirementYear,
                                   returnBP: scenario.returnBP,
                                   postReturnBP: current.postReturnBP,
                                   inflationBP: current.inflationBP,
                                   volatilityBP: scenario.volatilityBP)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(scenario.name.isEmpty ? "이름 없음" : scenario.name)
                        .font(.scaled(12.5))
                        .foregroundStyle(Color.ink)
                    Text(verbatim: "월 \(Won.abbreviated(Money(minorUnits: scenario.monthlyMinor, currency: .krw), suffix: "원")) · \(scenario.retirementYear)년 · \(PercentFormatter.oneDecimal(Decimal(scenario.returnBP) / 10000))%")
                        .font(.figure(11))
                        .foregroundStyle(Color.faint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Text(Won.compact(scenario.projected))
                .font(.figure(12.5, weight: .medium))
                .foregroundStyle(Color.ink)

            if canEdit {
                DeleteButton(title: "\(scenario.name.isEmpty ? "이 시나리오" : scenario.name) 을(를) 삭제할까요?",
                             consequence: "저장해 둔 가정이 사라집니다. 되돌릴 수 없습니다.") {
                    context.delete(scenario)
                } label: {
                    // **모양은 14pt, 누르는 자리는 44pt** (192번 G). 아이콘 크기만큼만
                    // 눌려서 옆의 불러오기를 누르기 쉬웠다. 아이콘은 오른쪽 끝에
                    // 그대로 두고 자리를 왼쪽 · 위아래로 넓힌다. 위아래로 넓힌 만큼은
                    // 음의 여백으로 되돌려 줄 높이가 바뀌지 않게 한다.
                    Image(systemName: "xmark.circle.fill")
                        .font(.scaled(14))
                        .foregroundStyle(Color.ruleStrong)
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -8)
                .accessibilityLabel("시나리오 삭제")
            }
        }
        .padding(.vertical, 3)
    }

    private func save(_ knobs: Knobs) {
        let scenario = Scenario(context: context,
            name: scenarioName.isEmpty ? "시나리오 \(scenarios.count + 1)" : scenarioName,
            monthlyMinor: knobs.monthlyMinor,
            retirementYear: knobs.retirementYear,
            returnBP: knobs.returnBP,
            volatilityBP: knobs.volatilityBP,
            projectedMinor: outcome?.expected.minorUnits ?? 0
        )
    }

    private var disclaimer: some View {
        // 변동성은 밴드에만 쓰고 계획에는 저장하지 않는다. 이걸 적어 두지 않으면
        // "반영을 눌렀는데 변동성이 안 남는다"는 오해가 생긴다.
        Text("입력한 가정에 따른 계산이며 미래 수익을 보장하지 않습니다. 밴드는 변동성을 넣고 여러 번 굴린 결과이고, 변동성은 계획에 저장되지 않습니다.")
            .font(.scaled(11))
            .foregroundStyle(Color.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.raised)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.rule, lineWidth: 1)
            )
    }

    // MARK: - 계산

    /// `ProjectionInput` · `Knobs` 는 값 타입이라 그대로 넘어간다.
    /// `@Model` 은 여기 들어오지 않는다 (CLAUDE.md 규칙).
    private func recalculate(baseline: ProjectionInput, knobs: Knobs) async {
        // **조건이 그대로면 들고 있던 결과를 그대로 쓴다** (281번). 이 화면은 `만약에` 를 고를 때마다 새로
        // 만들어져서, 이 가드가 없으면 `계획` 을 다녀올 때마다 1,000번을 다시 굴리고 `반영 중` 띠가 번쩍인다.
        let key = RunKey(baseline: baseline, knobs: knobs)
        if memory.outcomeKey == key, outcome != nil { return }

        // 슬라이더를 끄는 동안 매 단계마다 1,000번씩 굴리지는 않는다.
        // 손을 멈추기 전의 계산은 `.task(id:)` 가 취소해 준다.
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }

        isCalculating = true
        defer { isCalculating = false }

        let calendar = Calendar.app
        let adjusted = Self.adjust(baseline, with: knobs, calendar: calendar)
        let volatility = Ratio(basisPoints: knobs.volatilityBP)
        let retirementYear = knobs.retirementYear

        let computed = await Task.detached(priority: .userInitiated) {
            SimulationOutcome.make(baseline: baseline, adjusted: adjusted,
                                   volatility: volatility, retirementYear: retirementYear,
                                   calendar: calendar)
        }.value

        guard !Task.isCancelled else { return }
        outcome = computed
        memory.outcomeKey = key
    }

    /// 은퇴 연도 손잡이는 **은퇴 시점**을 옮긴다. 지평선(`endDate`)은 그만큼 같이
    /// 밀어서 인출 구간의 길이를 유지한다. 은퇴만 5년 미루고 지평선을 그대로 두면
    /// "5년 더 벌고 5년 덜 쓴다"가 되어 손잡이가 두 가지 일을 하게 된다.
    static func adjust(_ input: ProjectionInput, with knobs: Knobs,
                       calendar: Calendar = .app) -> ProjectionInput {
        // **수익률 손잡이는 계획 수익률을 따르는 투자자산에만 걸린다.** 네
        // 시나리오와 같은 한 길(`settingInvestmentReturn`)을 쓴다 — 예전에는
        // 여기서 따로 모든 투자 덩어리를 덮어써서, 계좌에 따로 적은 수익률이
        // 있는 집에서 `계획대로` 와 `이 설정` 이 같은 8% 인데도 달랐다 (63번).
        // 시장이 빠진 데서 출발한다면 먼저 줄인다 (284번) — 그 뒤는 같은 길이다.
        var adjusted = input.droppingInvestments(by: Ratio(basisPoints: knobs.marketDropBP))
            .settingInvestmentReturn(Ratio(basisPoints: knobs.returnBP))
        adjusted.monthlyContribution = Money(minorUnits: knobs.monthlyMinor, currency: .krw)
        adjusted.postRetirementReturn = Ratio(basisPoints: knobs.postReturnBP)
        adjusted.inflation = Ratio(basisPoints: knobs.inflationBP)
        adjusted.retirementDate = Plan.endDate(retirementYear: knobs.retirementYear,
                                               notBefore: input.startDate, calendar: calendar)

        let drawdownMonths = calendar.dateComponents([.month],
                                                     from: input.retirementDate,
                                                     to: input.endDate).month ?? 0
        adjusted.endDate = drawdownMonths > 0
            ? (calendar.date(byAdding: .month, value: drawdownMonths, to: adjusted.retirementDate)
               ?? adjusted.retirementDate)
            : adjusted.retirementDate
        return adjusted
    }

    private var currentYear: Int { Calendar.app.component(.year, from: .now) }

    private var currentBalance: Money {
        ValuationCache.shared.familyRollUp(holdings).netWorth
    }

    /// 손잡이의 기준점. 궤적이 실제로 쓰는 값과 같아야 한다.
    private func plannedMonthly(_ plan: Plan) -> Int {
        plan.effectiveMonthlyContribution(members: members).minorUnits
    }
}

extension SimulationView.Knobs {
    /// 주식 위주 포트폴리오의 대략적인 연 변동성. 밴드의 기본 폭이 된다.
    static let defaultVolatilityBP = 1_500
    /// `시장이 30% 빠지면` 단추가 켜는 값 (284번).
    static let marketDropPresetBP = 3_000

    /// **계획이 실제로 굴리는 값에서 출발한다.** 구성원별로 나눠 넣는 집은
    /// 계획의 한 덩어리 칸이 옛 값이라, 그걸 읽으면 `계획` 선과 `지금 조건`
    /// 선이 처음부터 다른 적립액으로 출발한다 (docs/08-feedback.md 51번).
    init(_ plan: Plan, members: [Member]) {
        self.init(
            monthlyMinor: plan.effectiveMonthlyContribution(members: members).minorUnits,
            retirementYear: plan.retirementYear,
            returnBP: plan.annualReturnBP,
            postReturnBP: plan.postRetirementReturnBP,
            inflationBP: plan.inflationBP,
            volatilityBP: Self.defaultVolatilityBP
        )
    }
}

/// 계산 결과. `Sendable` 값만 담아 계산 스레드에서 그대로 건너온다.
struct SimulationOutcome: Sendable {
    /// 네 시나리오. 차트의 선과 아래 표가 **같은 값**을 나눠 쓴다 —
    /// 따로 계산하면 그림과 숫자가 어긋난다 (docs/08-feedback.md 34번).
    var series: [SimulationChart.Series]
    /// 시나리오별 은퇴 시점 금액.
    var ends: [SimulationChart.ScenarioKind: Money]
    /// 시나리오별 가정 수익률 (basis point).
    var rates: [SimulationChart.ScenarioKind: Int]
    /// 지금 설정의 은퇴 시점 값. 헤드라인의 큰 숫자다.
    var expected: Money
    var expectedReal: Money
    /// 계획 그대로일 때와의 차이. 이 숫자 하나가 What-if 의 답이다.
    var delta: Money
    var successProbability: Double?
    /// 지평선까지 안 바닥날 확률. 인출 구간이 없으면 nil (68번).
    var survivalProbability: Double?
    /// 몇 번 굴렸는지. 화면의 "n번 중 m번" 문구가 이걸 읽는다.
    var paths: Int
    /// 잔고가 0이 되는 해. nil 이면 지평선까지 버틴다. 인출을 가정하지 않으면
    /// 계산하지 않으므로 그때도 nil 이다.
    var depletionYear: Int?
    /// 차트의 x축에 표식을 찍으려면 연도가 아니라 시점이 필요하다.
    var depletionDate: Date?
    /// 인출 구간을 그리고 있는가. 이게 false 면 고갈 줄을 아예 보여주지 않는다.
    var hasDrawdown: Bool

    static func make(
        baseline input: ProjectionInput,
        adjusted: ProjectionInput,
        volatility: Ratio,
        retirementYear: Int,
        calendar: Calendar
    ) -> SimulationOutcome {
        // **네 시나리오를 결정론으로 그린다** (docs/08-feedback.md 22·34번).
        //
        // 확률의 꼬리(하위 10%·상위 10%)로 밴드를 그리던 때가 있었는데, 하위
        // 10%가 무엇을 뜻하는지 아무도 모른다. 대신 수익률을 바꿔 네 번 굴린다 —
        // 각 선을 한 문장으로 말할 수 있다.
        //
        // **`settingInvestmentReturn` 을 써야 한다.** `annualReturn` 만 바꾸면
        // 굴리는 쪽은 덩어리의 수익률을 읽으므로 아무것도 안 바뀌고, 실제로
        // 그래서 세 줄이 전부 같은 금액으로 나왔다 (34번).
        // 보수적은 은퇴 전후 모두 물가만큼만 — 실질 0%. 장미빛은 적립 구간만
        // 20% 이고 은퇴 뒤는 손잡이 값 그대로다 (67번).
        var conservative = adjusted.settingInvestmentReturn(adjusted.inflation)
        conservative.postRetirementReturn = adjusted.inflation
        let inputs: [SimulationChart.ScenarioKind: ProjectionInput] = [
            .conservative: conservative,
            .plan: input,
            .current: adjusted,
            .optimistic: adjusted.settingInvestmentReturn(Ratio(basisPoints: 2_000))
        ]
        let results = inputs.mapValues { Projection.run($0, calendar: calendar) }

        let planYear = calendar.component(.year, from: input.retirementDate)
        func end(_ kind: SimulationChart.ScenarioKind) -> Money {
            let year = kind == .plan ? planYear : retirementYear
            guard let result = results[kind] else { return .zero(.krw) }
            return result.point(inYear: year, calendar: calendar)?.nominal
                ?? result.last?.nominal ?? .zero(.krw)
        }

        // 선은 연 단위로 성기게 뽑는다. 매달 찍으면 선이 두꺼워지기만 한다.
        func line(_ result: ProjectionResult) -> [SimulationChart.LinePoint] {
            result.points.reduce(into: [SimulationChart.LinePoint]()) { points, point in
                let year = calendar.component(.year, from: point.date)
                let entry = SimulationChart.LinePoint(date: point.date,
                                                      minor: point.nominal.minorUnits)
                if let last = points.last, calendar.component(.year, from: last.date) == year {
                    points[points.count - 1] = entry
                } else {
                    points.append(entry)
                }
            }
        }

        let series = SimulationChart.ScenarioKind.allCases.map { kind in
            SimulationChart.Series(kind: kind, points: results[kind].map(line) ?? [])
        }
        var ends: [SimulationChart.ScenarioKind: Money] = [:]
        var rates: [SimulationChart.ScenarioKind: Int] = [:]
        for kind in SimulationChart.ScenarioKind.allCases {
            ends[kind] = end(kind)
            rates[kind] = inputs[kind]?.annualReturn.basisPoints ?? 0
        }

        let monteCarlo = MonteCarlo.run(
            MonteCarloInput(base: adjusted, annualVolatility: volatility),
            calendar: calendar
        )
        let current = results[.current]

        return SimulationOutcome(
            series: series,
            ends: ends,
            rates: rates,
            expected: ends[.current] ?? .zero(.krw),
            // 명목과 같은 시점에서 읽어야 한다. `last` 는 은퇴 30년 뒤라서
            // 고갈되면 0원이 나오고, 화면에는 "2049년 예상 10억 / 오늘 돈으로 0원"
            // 이라는 앞뒤 안 맞는 두 줄이 뜬다 (docs/08-feedback.md 3번).
            expectedReal: current?.point(inYear: retirementYear, calendar: calendar)?.real
                ?? current?.last?.real ?? .zero(.krw),
            delta: (ends[.current] ?? .zero(.krw)) - (ends[.plan] ?? .zero(.krw)),
            successProbability: monteCarlo.successProbability,
            survivalProbability: monteCarlo.survivalProbability,
            paths: monteCarlo.paths,
            depletionYear: current?.depletion.map { calendar.component(.year, from: $0) },
            depletionDate: current?.depletion,
            hasDrawdown: adjusted.endDate > adjusted.retirementDate
        )
    }
}
