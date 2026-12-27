import SwiftUI
import UIKit

/// **계획 탭의 두 얼굴** (docs/08-feedback.md 281번 · 2.0 ①).
///
/// - `계획` — 가정을 **정하는** 곳 (`PlanView`)
/// - `만약에` — 가정을 **흔들어 보는** 곳 (`SimulationView`, 예전의 시뮬레이션 탭). 계획 값은 건드리지 않는다.
///
/// 둘은 같은 숫자의 앞뒤라 한 탭 안에 둔다 — 탭 줄에서 한 자리가 비어 `돌아보기` 가 들어왔다.
enum PlanMode: String, CaseIterable, Identifiable, Sendable {
    case plan = "계획"
    case whatIf = "만약에"

    var id: Self { self }

    /// CI 스크린샷 · 미리보기 녹화가 `만약에` 에서 시작하게 — `-startTab whatif` (옛 이름 `simulation` 도 받는다).
    static var initial: PlanMode {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-startTab"),
              arguments.indices.contains(index + 1) else { return .plan }
        return ["whatif", "simulation"].contains(arguments[index + 1]) ? .whatIf : .plan
    }
}

/// **`만약에` 를 떠나 있는 동안 손잡이를 들고 있는 곳** (281번).
///
/// `만약에` 화면은 고른 동안에만 있다 — 숨은 채 두면 계획을 한 칸 고칠 때마다 확률 계산(1,000번 굴리기)이
/// 뒤에서 돈다. 대신 화면이 사라져도 돌려 보던 값은 남아야 하므로 여기에 둔다. 탭이 따로였을 때
/// 탭을 오가도 손잡이가 그대로였던 것과 같다.
@MainActor
@Observable
final class WhatIfMemory {
    /// 지금 손잡이. 아직 한 번도 안 열었으면 nil.
    var knobs: SimulationView.Knobs?
    /// 손잡이를 맞춘 때의 계획 값. 떠나 있는 동안 계획이 바뀌었는지 이것과 견줘 안다(155번).
    var planned: SimulationView.Knobs?
    /// 마지막 계산 결과와 그때의 조건. 돌아온 순간 큰 숫자와 그림이 비지 않게, 조건이 그대로면 다시 굴리지 않게 든다.
    var outcome: SimulationOutcome?
    var outcomeKey: SimulationView.RunKey?
}

/// **계획 탭** — 맨 위 단추 `계획 | 만약에` 와 그 아래 두 화면 (281번).
///
/// 탐색 틀(`NavigationStack`)은 여기 하나다. `내가 정한 것` 의 세 화면(운용 원칙 · 인생 이벤트 · 챙길 것)이
/// 이 틀 위로 올라온다 — 더보기에 있던 것을 계획 쪽으로 옮겼다.
struct PlanTabView: View {
    @State private var route = AppRoute.shared
    @State private var path: [Destination] = PlanTabView.initialPath
    @State private var whatIf = WhatIfMemory()
    /// 머리의 윗줄에 은퇴 연도를 적는다 (294번).
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]

    /// `2049년 은퇴 · 23년 남음` — 계획의 `기간` 구역에 있는 두 값. 계획이 아직 없으면 앱 이름.
    private var headerEyebrow: String {
        guard let plan = Plan.primary(plans), !plan.isGone, !plan.isUntouched else { return "느린 부자" }
        return "\(plan.retirementYear)년 은퇴 · \(plan.yearsToRetirement)년 남음"
    }

    enum Destination: Hashable {
        case principles
        case milestones
        case todos
        /// 실제 넣는 금액 (292번) — 계획과 다르게 넣을 때만 적는 줄.
        case actualContribution
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                // **계획은 늘 살아 있다** — `만약에` 를 다녀와도 보던 자리 · 치던 값이 그대로다.
                PlanView()
                    .opacity(route.planMode == .plan ? 1 : 0)
                    .allowsHitTesting(route.planMode == .plan)
                    .accessibilityHidden(route.planMode != .plan)
                // **`만약에` 는 고른 동안에만 있다** — 손잡이는 `WhatIfMemory` 가 들고 있는다.
                if route.planMode == .whatIf {
                    SimulationView(memory: whatIf)
                }
            }
            // **다른 탭과 같은 머리** (294번) — 윗줄 · 큰 제목, 그 아래에 `계획 | 만약에`. 예전에는 제목 없이 단추만
            // 맨 위에 있었다(`계획` 이 탭 이름 · 단추와 겹친다는 까닭이었다) — 이 탭만 머리가 없어 따로 만든 화면처럼 보였다.
            .tabHeader(eyebrow: headerEyebrow, title: "계획", trailing: { EmptyView() }, below: { modeBar })
            .background(Color.ground)
            // 감춰도 제목은 준다 — 안쪽 화면의 `뒤로` 를 길게 누르면 이 이름이 나온다.
            .navigationTitle("계획")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .principles: PrincipleListView()
                case .milestones: MilestoneListView()
                case .todos: TodoListView()
                case .actualContribution: ActualContributionView()
                }
            }
            .onChange(of: route.planMode) { _, _ in
                // 금액 칸에 커서를 둔 채 넘어가면 키보드가 `만약에` 위에 남는다. 내리면 칸이 친 값을 쓴다(169번).
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                to: nil, from: nil, for: nil)
            }
            // 현황판의 `계획 다시 보기` · 시작하기의 `계획` · 결산의 계획 줄 (288번) — 올려 둔 화면을 내린다.
            .onChange(of: route.wantsPlanRoot, initial: true) { _, wants in
                guard wants else { return }
                route.wantsPlanRoot = false
                route.planMode = .plan
                if !path.isEmpty { path.removeAll() }
            }
            // 현황판의 `오늘의 운용 원칙` 카드 (148번).
            .onChange(of: route.wantsPrinciples, initial: true) { _, wants in
                guard wants else { return }
                route.wantsPrinciples = false
                open(.principles)
            }
            // 현황판의 `챙길 것` 카드 (172번) · 챙길 것 알림 (280번).
            .onChange(of: route.wantsTodos, initial: true) { _, wants in
                guard wants else { return }
                route.wantsTodos = false
                open(.todos)
            }
            // 현황판 `지금 할 일` 의 `계획보다 … 덜 넣는 중` 줄 (292번).
            .onChange(of: route.wantsActualContribution, initial: true) { _, wants in
                guard wants else { return }
                route.wantsActualContribution = false
                open(.actualContribution)
            }
        }
    }

    /// 밖에서 온 길 — `계획` 쪽으로 돌리고 그 화면 하나만 올린다. `뒤로` 는 늘 계획이다.
    private func open(_ destination: Destination) {
        route.planMode = .plan
        if path != [destination] { path = [destination] }
    }

    /// **맨 위 단추.** 넓은 화면에서는 끝에서 끝까지 늘이지 않는다 — 두 칸짜리 단추가 700pt 면 과하다.
    private var modeBar: some View {
        Picker("보기", selection: $route.planMode) {
            ForEach(PlanMode.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 420)
        .padding(.horizontal, Card.margin)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        // 본문이 이 밑으로 지나간다 — 바탕을 칠해 가린다. 색은 화면 바탕과 같아 줄이 따로 보이지 않는다.
        .background(Color.ground)
    }

    /// CI 스크린샷이 안쪽 화면까지 찍을 수 있도록 실행 인자로 밀어 넣는다.
    static var initialPath: [Destination] {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-startTodos") { return [.todos] }
        if arguments.contains("-startPrinciples") { return [.principles] }
        if arguments.contains("-startActualContribution") { return [.actualContribution] }
        return []
    }
}

/// **내가 정한 것** — 계획의 `이대로 가면` 바로 아래 (281번).
///
/// 더보기에 있던 세 줄이 그대로 왔다. 숫자(이대로 가면) 다음에 그 숫자를 받치는 약속 · 일정 · 할 일이 오고,
/// 그 아래가 가정(기간 · 적립 · 수익률)이다. 줄 모양은 더보기 때와 같다.
struct DecidedSection: View {
    /// 챙길 것 줄의 꼬리 — `2건 · 102일 남음` (172번).
    @Fetched(sort: \TodoItem.sortIndex) private var todos: [TodoItem]

    private var todoSummary: String? {
        let open = todos.filter { !$0.isDone }
        guard !open.isEmpty else { return nil }
        let nearest = open.compactMap(\.daysRemaining).min()
        guard let nearest else { return "\(open.count)건" }
        let when = nearest < 0 ? "\(-nearest)일 지남" : (nearest == 0 ? "오늘" : "\(nearest)일 남음")
        return "\(open.count)건 · \(when)"
    }

    var body: some View {
        Section {
            NavigationLink(value: PlanTabView.Destination.principles) {
                Label("운용 원칙", systemImage: "list.number")
            }
            NavigationLink(value: PlanTabView.Destination.milestones) {
                Label("인생 이벤트", systemImage: "flag")
            }
            NavigationLink(value: PlanTabView.Destination.todos) {
                HStack {
                    Label("챙길 것", systemImage: "checklist")
                    Spacer()
                    if let summary = todoSummary {
                        Text(summary)
                            .font(.figure(11))
                            .foregroundStyle(Color.muted)
                    }
                }
            }
        } header: {
            FormHeader("내가 정한 것")
        }
    }
}
