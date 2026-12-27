import Core
import CoreData
import SwiftUI

/// **돌아보기 탭** (docs/08-feedback.md 281번 · 2.0 ①).
///
/// 더보기의 `돌아보기` 구역(회고 · 자산 진단 · 변경 이력 · 지난 기록)과 `한눈에` 가 탭 하나가 됐다.
/// **첫 화면은 회고다**(12-16 사용자가 고른 A안) — 탭을 누르면 이번 달 숫자와 그림이 바로 보인다.
/// 나머지는 맨 위 카드의 네 칸으로 간다. `목 · 실 · 감`(지난 일기)은 여기서 새로 단 문이다 —
/// 그전에는 현황판 카드로만 들어갔다.
struct LookBackView: View {
    @State private var route = AppRoute.shared
    @State private var path: [Destination] = LookBackView.initialPath
    /// 머리의 윗줄에 첫 기록의 날짜를 적는다 (294번).
    @Fetched(sort: \Snapshot.weekAnchor) private var snapshots: [Snapshot]

    /// `2026.04.18부터 기록` — 기록한 주 · 연속 기록은 바로 아래 `지난 기록` 칸에 있어 겹치지 않게 날짜로 적는다.
    private var headerEyebrow: String {
        guard let first = snapshots.first(where: { !$0.isGone }) else { return "아직 기록이 없습니다" }
        return "\(DateText.full(first.weekAnchor))부터 기록"
    }

    enum Destination: Hashable {
        case diagnostics
        case history
        case changeLog
        case diary
    }

    var body: some View {
        NavigationStack(path: $path) {
            RetrospectiveView(showsShortcuts: true)
                // 다른 탭과 같은 머리 (294번).
                .tabHeader(eyebrow: headerEyebrow, title: "돌아보기")
                .navigationDestination(for: Destination.self) { destination in
                    switch destination {
                    case .diagnostics: DiagnosticsView()
                    case .history: PastRecordsView()
                    case .changeLog: ChangeLogView()
                    case .diary: DiaryListView()
                    }
                }
                // 현황판의 `자산 진단` 카드. 안쪽에 다른 화면이 있었으면 걷고 진단 하나만 올린다.
                .onChange(of: route.wantsDiagnostics, initial: true) { _, wants in
                    guard wants else { return }
                    route.wantsDiagnostics = false
                    if path != [.diagnostics] { path = [.diagnostics] }
                }
                // 현황판의 `지난달 회고` 카드 · 월간 회고 알림 (86번). 회고가 첫 화면이라 안쪽 화면만 걷는다 —
                // 어느 달을 열지는 회고 화면이 `retrospectiveFromLastMonth` 로 정한다(194번 D1).
                .onChange(of: route.wantsRetrospective, initial: true) { _, wants in
                    guard wants else { return }
                    route.wantsRetrospective = false
                    if !path.isEmpty { path.removeAll() }
                }
        }
    }

    /// CI 스크린샷이 안쪽 화면까지 찍을 수 있도록 실행 인자로 밀어 넣는다. `-startRetrospective` 는 첫 화면이다.
    static var initialPath: [Destination] {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-startHistory") { return [.history] }
        if arguments.contains("-startDiagnostics") { return [.diagnostics] }
        if arguments.contains("-startChangeLog") { return [.changeLog] }
        if arguments.contains("-startDiary") { return [.diary] }
        return []
    }
}

/// **돌아보기 맨 위 — 카드 한 장에 네 칸** (281번).
///
/// 자산 진단 · 지난 기록 · 변경 이력 · 목 · 실 · 감. 더보기에서는 줄 넷이었다. 줄로 두면 회고가 화면
/// 아래로 밀려 탭을 눌러도 숫자가 안 보인다 — 두 줄 높이의 카드 한 장으로 줄였다.
/// 누를 수 없던 `한눈에` 세 줄은 여기로 녹였다: 기록한 주 · 연속 기록은 `지난 기록` 칸의 작은 글씨로,
/// 등록한 종목은 카드 아래 한 줄로.
struct LookBackShortcuts: View {
    @Fetched private var sessions: [ReviewSession]
    @Fetched private var holdings: [Holding]
    /// 글자를 아주 크게 쓰는 사람에게는 두 칸이 좁다 — 한 줄에 하나씩 세운다.
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(spacing: 0) {
                        diagnostics
                        level
                        history
                        level
                        changeLog
                        level
                        diary
                    }
                } else {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            diagnostics.overlay(alignment: .trailing) { upright }
                            history
                        }
                        level
                        HStack(spacing: 0) {
                            changeLog.overlay(alignment: .trailing) { upright }
                            diary
                        }
                    }
                }
            }
            .background(Color.raised, in: RoundedRectangle(cornerRadius: Card.radius, style: .continuous))

            Text("등록한 종목 \(holdingsSummary)")
                .font(.figure(11.5))
                .foregroundStyle(Color.muted)
                .padding(.horizontal, 4)
        }
    }

    private var diagnostics: some View {
        cell(.diagnostics, "자산 진단", icon: "checklist")
    }

    private var history: some View {
        cell(.history, "지난 기록", icon: "calendar", caption: "\(recordedWeeks)주 · 연속 \(streak)주")
    }

    private var changeLog: some View {
        cell(.changeLog, "변경 이력", icon: "clock.arrow.circlepath")
    }

    private var diary: some View {
        cell(.diary, "목 · 실 · 감", icon: "pencil", caption: "지난 일기")
    }

    /// 칸 사이의 가는 줄 — 가로 · 세로.
    private var level: some View { Rectangle().fill(Color.rule).frame(height: 1) }
    private var upright: some View { Rectangle().fill(Color.rule).frame(width: 1) }

    private func cell(_ destination: LookBackView.Destination, _ title: String, icon: String,
                      caption: String? = nil) -> some View {
        NavigationLink(value: destination) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.scaled(15, weight: .medium))
                    .foregroundStyle(Color.brand)
                    .frame(width: Font.scaledLength(22))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.scaled(14, weight: .semibold))
                        .foregroundStyle(Color.ink)
                    if let caption {
                        Text(caption)
                            .font(.figure(11))
                            .foregroundStyle(Color.muted)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            // 작은 글씨가 있는 칸과 없는 칸의 높이를 맞춘다 — 세로 줄이 칸 높이를 따라간다.
            .frame(maxWidth: .infinity, minHeight: Font.scaledLength(58), alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var recordedWeeks: Int {
        sessions.filter(\.isComplete).count
    }

    private var streak: Int {
        ReviewWeek.streak(
            completedAnchors: sessions.filter(\.isComplete).map(\.weekAnchor),
            asOf: .now
        )
    }

    /// 등록 · 매주 · 월 1회 · 고정을 한 줄로 (149번). 0인 주기는 적지 않는다 — `고정 0건` 은 알려 주는 것이 없다.
    private var holdingsSummary: String {
        let weekly = holdings.filter { $0.cadence == .weekly }.count
        let monthly = holdings.filter { $0.cadence == .monthly }.count
        let fixed = holdings.filter { $0.cadence == .fixed }.count
        var parts: [String] = []
        if weekly > 0 { parts.append("매주 \(weekly)") }
        if monthly > 0 { parts.append("월 \(monthly)") }
        if fixed > 0 { parts.append("고정 \(fixed)") }
        guard !parts.isEmpty else { return "\(holdings.count)건" }
        return "\(holdings.count)건 (\(parts.joined(separator: " · ")))"
    }
}
