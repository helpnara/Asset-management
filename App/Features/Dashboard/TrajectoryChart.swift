import Charts
import Core
import Foundation
import SwiftUI

/// 순자산 궤적 — 이 앱이 존재하는 이유.
///
/// 왼쪽은 매주 직접 적어 넣은 **사실**, 오른쪽은 가정에 따른 **추정**이다.
/// 둘을 같은 축 위에 잇되 실선과 점선으로 절대 섞이지 않게 그린다 (설계 2.2.3).
///
/// **Y축은 선형이고 0에서 시작한다** (docs/08-feedback.md 31번).
/// 한때 로그였는데, 그 축은 일정 비율 성장을 **직선으로 펴 버린다** —
/// `느린 부자` 라는 이름 그대로 느림이 쌓여 휘는 순간을 보려고 만든
/// 그래프가 정작 그 휘어짐을 지우고 있었다.
///
/// 선형의 값은 대신 **앞 10년이 바닥에 눌리는 것**이다. 은퇴까지 63억을
/// 168pt 에 담으면 지금의 3억은 바닥에서 8pt 고, 한 주에 500만원이 움직여도
/// 0.13pt 라 눈에 보이지 않는다. 그래서 축을 바꾸는 대신 **보는 창을 좁힌다** —
/// `1년` · `5년` 은 범위가 작아 선형에서도 주간 증감이 또렷하다.
/// 축은 하나(선형)로 두므로 "지금 어떤 눈금인가" 를 사람이 신경 쓸 필요가 없다.
///
/// 기간은 현황판과 구성원 궤적이 **같은 값을 나눠 쓴다**. 두 화면에서 다른
/// 기간을 보면 같은 자산을 두 번 다르게 읽게 된다.
struct TrajectoryChart: View {

    struct Point: Identifiable, Hashable {
        enum Series: String {
            case actual = "실제 기록"
            case projected = "예측"
            /// **계획을 세운 날에서 출발한 선** (docs/08-feedback.md 37번).
            /// 이것이 있어야 "이번 주 숫자가 계획선 위인지 아래인지" 를 볼 수 있다 —
            /// 로드맵 M2 의 완료 기준인데 여태 비어 있었다.
            case plan = "계획선"
        }
        let date: Date
        let minor: Int
        /// 오늘 돈으로 환산한 값 (docs/08-feedback.md 47번).
        /// 없으면 명목과 같다 — 과거 기록은 이미 그때의 돈이라 환산할 것이 없다.
        var realMinor: Int?
        let series: Series

        var id: String { "\(series.rawValue)-\(date.timeIntervalSince1970)" }
        func value(real: Bool) -> Double { Double(real ? (realMinor ?? minor) : minor) }
    }

    /// 인생 이벤트. 로드맵의 뼈대를 흔들지 않으면서 "그 사건이 궤적의 어디쯤
    /// 오는가" 를 보여주는 자리다 (docs/08-feedback.md 5번).
    struct EventMark: Identifiable, Hashable {
        let date: Date
        let label: String
        var id: String { "\(label)-\(date.timeIntervalSince1970)" }
    }

    /// 보는 창.
    ///
    /// `1년` · `5년` 은 **오늘을 가운데 두고 앞뒤로** 자른다. 앞뒤 둘 다 자르는
    /// 이유는 기록이 쌓이기 때문이다 — 미래만 자르면 20년 뒤에는 지난 20년치가
    /// 창에 남아 `1년` 이 다시 넓은 창이 된다.
    ///
    /// `은퇴까지` 는 은퇴 시점에서 끊고, `전체` 는 계획의 지평선까지 — **은퇴
    /// 이후 인출 구간을 포함해** 그린다 (docs/08-feedback.md 36번).
    /// 자산이 줄어드는 구간을 봐야 노후 계획이 완성되기 때문이다.
    enum Span: String, CaseIterable, Identifiable {
        case year1 = "1년"
        case year5 = "5년"
        case retirement = "은퇴까지"
        case all = "전체"

        var id: String { rawValue }

        /// 오늘 앞뒤로 볼 햇수. 나머지 둘은 날짜로 자른다.
        var years: Int? {
            switch self {
            case .year1: return 1
            case .year5: return 5
            case .retirement, .all: return nil
            }
        }
    }

    /// 계열마다 색과 선 모양. 범례가 같은 값을 읽어야 그림과 설명이 어긋나지 않는다.
    static func color(of series: Point.Series) -> Color {
        switch series {
        case .actual: return .ink
        case .projected: return .dad
        case .plan: return .muted
        }
    }

    static func stroke(of series: Point.Series) -> StrokeStyle {
        switch series {
        case .actual: return StrokeStyle(lineWidth: 2.2, lineCap: .round)
        case .projected: return StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [4, 3])
        // 계획선은 가장 조용하다. 비교 기준이지 주인공이 아니다.
        case .plan: return StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [1, 3])
        }
    }

    /// 현황판과 구성원 궤적이 함께 읽는다. 화면 밖(범례·목표선)에서도 이 값을
    /// 봐야 해서 열쇠를 공개해 둔다.
    static let spanKey = "trajectory.span"
    /// **실질(오늘 돈) 로 볼 것인가** (로드맵 M2 · docs/08-feedback.md 47번).
    ///
    /// 30년 뒤 63억이 지금 얼마인지가 노후 준비의 진짜 질문이다. 화면마다
    /// `오늘 돈으로 …` 를 덧붙여 적고 있었지만 **궤적 자체를 실질로 보는**
    /// 선택지는 없었다.
    static let realKey = "trajectory.real"

    let points: [Point]
    let today: Date
    let targetMinor: Int
    /// 은퇴 시점. `은퇴까지` 창이 여기서 끊는다. 없으면 자르지 않는다.
    var retirementDate: Date? = nil
    var events: [EventMark] = []
    /// 크게 보기 창의 제목 (204번). 현황판은 `순자산 궤적`, 구성원 화면은 `○○ 궤적`.
    var title = "순자산 궤적"
    /// **크게 보기 창 안에서 그리나** (204번). 차트가 남은 높이를 다 쓰고, 눈금 · 점 · 읽은 값 글씨가
    /// 커지고, 손을 떼도 마지막에 짚은 시점의 값이 남는다. 창을 여는 돋보기는 숨는다.
    var isLarge = false
    /// **은퇴 해의 목표를 그해 돈으로** (208번). 목표(`targetMinor`)는 오늘 돈이다(194번 E3). 오늘 돈 보기에서는
    /// 목표 그대로 가로선을 긋고, 명목 보기에서는 은퇴 시점에 이 값으로 점 하나를 찍는다. 예전에는 명목 축에
    /// 오늘 돈 목표를 가로선으로 그어 목표가 실제보다 낮아 보였고, 오늘 돈 보기에서는 목표가 사라졌다.
    var targetAtRetirementMinor: Int? = nil
    /// 자산이 바닥나는 때 — 있으면 크게 보기에 세로선으로 (208번).
    var depletionDate: Date? = nil
    /// 크게 보기 차트 아래의 숫자 표 (208번). 카드에서는 그리지 않고 창에 건네기만 한다.
    var facts: [Fact] = []

    /// 크게 보기 아래 표의 한 줄 (208번).
    struct Fact: Hashable {
        let label: String
        let value: String
    }

    /// 크게 보기 창에 건네는 것 (204번). 열 때의 값을 그대로 담는다 — 창은 `RootView` 가
    /// **탭 바깥에서** 띄운다(199번 C4: 아이패드를 돌리면 탭 안의 창이 닫혔다). 기간 · 오늘 돈
    /// 보기는 `@AppStorage` 라 카드와 창이 같은 값을 나눠 쓴다.
    struct Expanded: Identifiable {
        let id = UUID()
        let title: String
        let points: [Point]
        let today: Date
        let targetMinor: Int
        let retirementDate: Date?
        let events: [EventMark]
        var targetAtRetirementMinor: Int? = nil
        var depletionDate: Date? = nil
        var facts: [Fact] = []
    }

    /// 기본은 `은퇴까지` — 이 앱이 답하는 질문의 기본 범위다.
    /// 저장된 값이 있으면 그것을 따른다.
    @AppStorage(TrajectoryChart.spanKey) private var span: Span = .retirement
    @AppStorage(TrajectoryChart.realKey) private var showsReal = false
    /// **누른 시점** (docs/08-feedback.md 84번, C2). 차트가 예쁘지만 숫자를
    /// 읽을 수 없었다 — 누르거나 끌면 그 시점의 실제·예측·계획선 값을 적는다.
    @State private var scrubDate: Date?
    /// 크게 보기에서 **손을 뗀 뒤에도 남기는** 시점 (204번). 카드에서는 손을 떼면 사라진다 —
    /// 좁은 카드에 값이 계속 남으면 다음에 열었을 때 무슨 값인지 헷갈린다.
    @State private var pinnedDate: Date?
    /// **크게 보기에서 두 손가락으로 좁힌 구간** (215번). `nil` 이면 고른 기간 전체 — 지금까지와 같다.
    /// 기간을 바꾸면 지운다. 카드에서는 쓰지 않는다(카드는 화면을 위아래로 쓸어야 해서 좌우 손짓을 빼앗지 않는다).
    @State private var zoom: ClosedRange<Date>?
    /// 손짓이 시작될 때의 구간 — 손짓 값은 시작부터 쌓인 양이라 시작점에서 다시 센다.
    @State private var zoomBase: ClosedRange<Date>?
    @State private var panBase: ClosedRange<Date>?
    /// 두 손가락이 닿아 있는 동안은 넘기기를 쉰다 — 둘이 같은 구간을 동시에 움직이면 튄다.
    @State private var isPinching = false
    /// 그림 안쪽 폭 — 점을 찍을 만큼 성긴지(215번), x 눈금을 얼마나 촘촘히 세울지(290번) 재는 데 쓴다.
    @State private var plotWidth: Double = 320

    /// 지금 짚은 시점 — 누르는 중이면 그 자리, 크게 보기에서는 마지막에 짚은 자리.
    private var markedDate: Date? { scrubDate ?? (isLarge ? pinnedDate : nil) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("기간", selection: $span) {
                    ForEach(Span.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: isLarge ? 360 : 260)
                Spacer(minLength: 0)
                if !isLarge {
                    expandButton
                } else if zoom != nil {
                    // 좁혀 본 것을 한 번에 되돌린다 (215번). 기간 칸을 다시 눌러도 같다.
                    Button("전체 보기") { zoom = nil }
                        .font(.scaled(12, weight: .medium))
                        .foregroundStyle(Color.brand)
                }
            }

            // **폭을 묶지 않는다.** 위 세그먼트 컨트롤을 따라 260 으로 잘라 뒀더니
            // 스위치가 카드 한가운데 떠서 고장처럼 보였다. 스위치는 차트·범례의
            // 오른쪽 끝과 맞아야 한 덩어리로 읽힌다.
            Toggle(isOn: $showsReal) {
                Text("오늘 돈으로 보기")
                    .font(.scaled(11.5))
                    .foregroundStyle(Color.muted)
            }
            .toggleStyle(.switch)
            .controlSize(.mini)

            if visiblePoints.count < 2 {
                placeholder
            } else {
                chart
                readoutLine
            }
        }
        .onChange(of: scrubDate) { _, date in
            if let date { pinnedDate = date }
        }
        // 기간을 바꾸면 짚어 둔 시점이 창 밖일 수 있다 — 지운다. 좁혀 본 구간도 새 기간 전체로.
        .onChange(of: span) { _, _ in
            pinnedDate = nil
            zoom = nil
        }
        .onAppear(perform: applyLaunchZoom)
    }

    /// **돋보기** (204번, 10-22 사용자: *"순자산궤적에 돋보기 같은 버튼을 하나 만들어서 크게 자세히 볼 수 있는
    /// 기능"*). 카드의 차트는 168pt 라 은퇴까지를 보면 지금의 몇 년이 바닥에 눌리고 눈금 글씨가 8pt 다.
    /// 누르는 자리는 44pt 너비로.
    private var expandButton: some View {
        Button {
            AppRoute.shared.expandedTrajectory = Expanded(
                title: title, points: points, today: today, targetMinor: targetMinor,
                retirementDate: retirementDate, events: events,
                targetAtRetirementMinor: targetAtRetirementMinor, depletionDate: depletionDate, facts: facts)
        } label: {
            Image(systemName: "plus.magnifyingglass")
                .font(.scaled(16, weight: .medium))
                .foregroundStyle(Color.ink)
                .frame(width: 44, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) 크게 보기")
    }

    /// 차트 아래 한 줄. 누르기 전에는 누르라고 알려 준다.
    @ViewBuilder
    private var readoutLine: some View {
        if let markedDate, let readout = readout(at: markedDate) {
            Text(readout)
                .font(.figure(isLarge ? 13 : 10.5, weight: .medium))
                .foregroundStyle(Color.brand)
                .lineLimit(2)
        } else {
            Text(isLarge ? "두 손가락으로 벌려 확대 · 끌어서 넘기기 · 누르거나 길게 눌러 끌면 그 시점의 값"
                         : "차트를 누르거나 끌면 그 시점의 값이 보입니다")
                .font(.scaled(isLarge ? 11.5 : 9.5))
                .foregroundStyle(Color.faint)
        }
    }

    /// 누른 날짜에 가장 가까운 점을 계열마다 하나씩 찾아 한 줄로 적는다.
    /// 실제 기록은 주마다 있으니 60일 안, 예측·계획선은 분기 점이라 200일 안에서만.
    private func readout(at date: Date) -> String? {
        let calendar = Calendar.app
        var parts: [String] = []
        var shownDate: Date?
        for series in [Point.Series.actual, .projected, .plan] {
            let candidates = visiblePoints.filter { $0.series == series }
            guard let nearest = candidates.min(by: {
                abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
            }) else { continue }
            let days = abs(calendar.dateComponents([.day], from: nearest.date, to: date).day ?? 0)
            guard days <= (series == .actual ? 60 : 200) else { continue }
            if shownDate == nil { shownDate = nearest.date }
            let money = Money(minorUnits: Int(nearest.value(real: showsReal)), currency: .krw)
            parts.append("\(series.rawValue) \(Won.compact(money))")
        }
        guard let shownDate, !parts.isEmpty else { return nil }
        let year = calendar.component(.year, from: shownDate)
        let month = calendar.component(.month, from: shownDate)
        return "\(year).\(String(format: "%02d", month)) · " + parts.joined(separator: " · ")
    }

    private var chart: some View {
        Chart {
            ForEach(visiblePoints) { point in
                LineMark(
                    x: .value("시점", point.date),
                    y: .value("순자산", point.value(real: showsReal)),
                    series: .value("구분", point.series.rawValue)
                )
                .foregroundStyle(Self.color(of: point.series))
                .lineStyle(Self.stroke(of: point.series))

                // 은퇴까지를 보면 과거 몇 달은 전체 폭의 1%도 안 되어 선이 사라진다.
                // 점을 함께 찍어야 "실제로 적어 온 기록"이 눈에 남는다.
                if point.series == .actual && (!isLarge || marksVisible) {
                    PointMark(
                        x: .value("시점", point.date),
                        y: .value("순자산", point.value(real: showsReal))
                    )
                    .foregroundStyle(Color.ink)
                    .symbolSize(isLarge ? 34 : 20)
                }
            }

            // **목표** (208번). 목표는 오늘 돈이라(194번 E3) 오늘 돈 보기에서는 그 값에 가로선을, 명목 보기에서는
            // 은퇴 시점에 그해 돈으로 점 하나를 찍는다. 글씨는 여기서 붙이지 않는다 — 아래 `labelLayer` 가
            // 다른 글씨와 견주어 자리를 정한다 (209번).
            if showsTarget && showsReal {
                RuleMark(y: .value("목표", Double(targetMinor)))
                    .foregroundStyle(Color.ink.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [1, 3]))
            }
            if let target = nominalTarget {
                PointMark(x: .value("시점", target.date), y: .value("목표", target.value))
                    .symbol(.diamond)
                    .symbolSize(isLarge ? 90 : 46)
                    .foregroundStyle(Color.ink.opacity(0.7))
            }

            // **크게 보기의 이정표** (208번) — 지금 · 은퇴 · 목표에 닿는 해 · 고갈. 카드는 그대로 둔다(좁아서 겹친다).
            if isLarge {
                if let now = latestActual {
                    PointMark(x: .value("시점", now.date), y: .value("순자산", now.value(real: showsReal)))
                        .symbolSize(70)
                        .foregroundStyle(Color.ink)
                }
                if let retirementDate, inWindow(retirementDate) {
                    RuleMark(x: .value("은퇴", retirementDate))
                        .foregroundStyle(Color.dad.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    if let peak = projectedPoint(near: retirementDate) {
                        PointMark(x: .value("시점", peak.date), y: .value("순자산", peak.value(real: showsReal)))
                            .symbolSize(60)
                            .foregroundStyle(Color.dad)
                    }
                }
                if let reach = targetReached, inWindow(reach.date) {
                    PointMark(x: .value("시점", reach.date), y: .value("순자산", reach.value(real: showsReal)))
                        .symbolSize(60)
                        .foregroundStyle(Color.gain)
                }
                if let depletionDate, inWindow(depletionDate) {
                    RuleMark(x: .value("고갈", depletionDate))
                        .foregroundStyle(Color.loss.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                }
            }

            // 인생 이벤트는 x축에 눈금으로 선다. 개수가 늘어도 눈금이 촘촘해질
            // 뿐, 로드맵의 여섯 칸은 그대로다. 이름은 `labelLayer` 가 단다.
            ForEach(visibleEvents) { event in
                RuleMark(x: .value("이벤트", event.date))
                    .foregroundStyle(Color.muted.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }

            RuleMark(x: .value("오늘", today))
                .foregroundStyle(Color.ink)
                .lineStyle(StrokeStyle(lineWidth: 1))

            // 누른 자리 (84번).
            if let markedDate {
                RuleMark(x: .value("선택", markedDate))
                    .foregroundStyle(Color.dad.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        // 카드는 누르거나 끌면 값을 읽는다. 크게 보기는 끌기가 넘기기라 아래 손짓 겹이 값 읽기를 맡는다 (215번).
        .modifier(CardSelection(enabled: !isLarge, date: $scrubDate))
        // 좁혀 본 구간이 있으면 그 구간이 x 범위다. 없으면 지금까지처럼 점이 정한다.
        .modifier(ZoomedXScale(domain: isLarge ? zoom : nil))
        .chartYScale(domain: domain)
        // **글씨는 그림 위 한 겹에서 한꺼번에 놓는다** (209번). 표시마다 제 글씨를 붙이면 서로를 몰라 포갰다.
        // 카드에서는 누르기 · 끌기를 아래 차트가 받는다. 크게 보기에서는 글씨 밑에 손짓 겹을 하나 더 깐다.
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plotFrame = proxy.plotFrame {
                    let plot = geometry[plotFrame]
                    ZStack(alignment: .topLeading) {
                        if isLarge {
                            Color.clear
                                .contentShape(Rectangle())
                                .gesture(largeGestures(proxy: proxy, plot: plot))
                        }
                        // 폭은 카드에서도 잰다 — x 눈금의 간격을 폭으로 고른다 (290번).
                        labelLayer(proxy: proxy, plot: plot)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .allowsHitTesting(false)
                            .onAppear { plotWidth = Double(plot.width) }
                            .onChange(of: plot.width) { _, width in plotWidth = Double(width) }
                    }
                }
            }
            .allowsHitTesting(isLarge)
        }
        // 궤적을 벗어난 선이 아래 카드 위에 그려지지 않게 한다.
        .chartPlotStyle { plot in plot.clipped() }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: isLarge ? 6 : 4)) { value in
                AxisGridLine().foregroundStyle(Color.rule)
                AxisValueLabel {
                    if let raw = value.as(Double.self) {
                        // 금액 가리기를 켜면 축 눈금도 함께 가려진다.
                        // 예전 눈금은 자체 포맷터를 써서 이것만 새어 나갔다.
                        Text(axisLabel(raw))
                            .font(.figure(isLarge ? 10 : 8))
                            .foregroundStyle(Color.faint)
                    }
                }
            }
        }
        .chartXAxis { xAxis(axisTicks) }
        // 크게 보기는 남은 높이를 다 쓴다 (204번).
        .frame(minHeight: isLarge ? 240 : 168, maxHeight: isLarge ? .infinity : 168)
    }

    // MARK: - 글씨 (209번)

    /// 그림 위 글씨 하나 — 무엇을, 어디에 붙이나.
    private struct ChartLabel: Identifiable {
        enum Style { case mark, event }
        let id: String
        let text: String
        let color: Color
        let style: Style
        let anchor: LabelPlacement.Anchor
    }

    /// 값 → 화면 좌표. `ChartProxy` 는 그림 안쪽 기준이라 그림이 놓인 자리를 더한다.
    @MainActor
    private struct ScreenMap {
        let proxy: ChartProxy
        let plot: CGRect
        func x(_ date: Date) -> Double? { proxy.position(forX: date).map { Double(plot.minX + $0) } }
        func y(_ value: Double) -> Double? { proxy.position(forY: value).map { Double(plot.minY + $0) } }
    }

    /// **글씨 한 겹** (209번, 10-25 사용자: *"글자 겹침 여부를 체크하는 로직을 만들던가 해서 글자들이 겹치지
    /// 않도록 점검 후 새로운 내용을 추가하는 방식"*). 글씨를 실제로 재서 `LabelPlacement` 가 중요한 순서대로
    /// 놓는다 — 이미 놓인 글씨와는 절대 안 겹치고, 선 · 점은 되도록 덜 가린다. 놓을 곳이 없는 글씨는 빠진다.
    private func labelLayer(proxy: ChartProxy, plot: CGRect) -> some View {
        let map = ScreenMap(proxy: proxy, plot: plot)
        let layout = LabelLayout(
            bounds: LabelPlacement.Box(minX: Double(plot.minX), minY: Double(plot.minY),
                                       width: Double(plot.width), height: Double(plot.height)),
            ink: labelInk(map)
        )
        return layout {
            ForEach(chartLabels(map)) { label in
                labelView(label)
                    .layoutValue(key: LabelAnchorKey.self, value: label.anchor)
            }
        }
        .clipped()
    }

    /// 놓을 글씨 — **중요한 순서로**: 은퇴 · 목표 · 마지막 기록 · 목표 닿음 · 고갈 · 인생 이벤트(날짜순).
    /// 자리가 모자라면 뒤의 것부터 빠진다. 카드는 좁아서 인생 이벤트 이름만 단다(이정표는 크게 보기 몫).
    private func chartLabels(_ map: ScreenMap) -> [ChartLabel] {
        var labels: [ChartLabel] = []
        func add(_ id: String, _ text: String, _ color: Color, _ anchor: LabelPlacement.Anchor?) {
            guard let anchor else { return }
            labels.append(ChartLabel(id: id, text: text, color: color, style: .mark, anchor: anchor))
        }
        func point(_ date: Date, _ value: Double) -> LabelPlacement.Anchor? {
            guard let x = map.x(date), let y = map.y(value) else { return nil }
            return .point(x: x, y: y)
        }
        if isLarge {
            if let retirementDate, inWindow(retirementDate) {
                // 은퇴 해와 그때 값을 **한 글씨로** (208번) — 값이 없으면 세로선 위에 해만.
                if let peak = projectedPoint(near: retirementDate) {
                    let value = peak.value(real: showsReal)
                    add("retirement", "은퇴 \(year(retirementDate)) · \(money(value))", .dad, point(peak.date, value))
                } else {
                    add("retirement", "은퇴 \(year(retirementDate))", .dad,
                        map.x(retirementDate).map { LabelPlacement.Anchor.verticalTop(x: $0) })
                }
            }
            if showsTarget && showsReal {
                add("target", "목표 \(money(Double(targetMinor))) · 오늘 돈", .ink,
                    map.y(Double(targetMinor)).map { LabelPlacement.Anchor.horizontal(y: $0) })
            }
            if let target = nominalTarget {
                add("target", "목표 \(money(target.value))\n오늘 돈 \(money(Double(targetMinor)))", .ink,
                    point(target.date, target.value))
            }
            if let now = latestActual {
                let value = now.value(real: showsReal)
                add("latest", "마지막 기록 \(money(value))", .ink, point(now.date, value))
            }
            if let reach = targetReached, inWindow(reach.date) {
                add("reach", "목표 닿음 \(year(reach.date))", .gain, point(reach.date, reach.value(real: showsReal)))
            }
            if let depletionDate, inWindow(depletionDate) {
                add("depletion", "고갈 \(year(depletionDate))", .loss,
                    map.x(depletionDate).map { LabelPlacement.Anchor.verticalTop(x: $0) })
            }
        }
        for event in visibleEvents.sorted(by: { $0.date < $1.date }) {
            guard let x = map.x(event.date) else { continue }
            // 바닥부터 쌓는 줄 수 — 카드는 높이가 168 이라 셋까지.
            labels.append(ChartLabel(id: event.id, text: event.label, color: .muted, style: .event,
                                     anchor: .verticalBottom(x: x, lanes: isLarge ? 5 : 3)))
        }
        return labels
    }

    /// 글씨가 피해 갈 그림 — 선은 몇 포인트마다 끊어 점으로, 점 표시는 둘레까지. 실제 기록이 가장 무겁다.
    private func labelInk(_ map: ScreenMap) -> [LabelPlacement.Ink] {
        var ink: [LabelPlacement.Ink] = []
        let weights: [(Point.Series, Double)] = [(.actual, 4), (.projected, 3), (.plan, 1.5)]
        for (series, weight) in weights {
            let line = visiblePoints
                .filter { $0.series == series }
                .sorted { $0.date < $1.date }
                .compactMap { point -> (x: Double, y: Double)? in
                    guard let x = map.x(point.date), let y = map.y(point.value(real: showsReal)) else { return nil }
                    return (x, y)
                }
            ink += LabelPlacement.trace(line, weight: weight)
        }
        func vertical(_ date: Date, weight: Double) {
            guard let x = map.x(date) else { return }
            ink += LabelPlacement.trace([(x: x, y: Double(map.plot.minY)), (x: x, y: Double(map.plot.maxY))],
                                        weight: weight)
        }
        func marker(_ date: Date, _ value: Double) {
            guard let x = map.x(date), let y = map.y(value) else { return }
            ink += LabelPlacement.marker(x: x, y: y)
        }
        // 오늘 세로선은 진하다 — 글씨가 꿰이면 눈에 걸린다(빌드 135 사진의 목표 글씨).
        vertical(today, weight: 2)
        for event in visibleEvents { vertical(event.date, weight: 1) }
        if showsTarget && showsReal, let y = map.y(Double(targetMinor)) {
            ink += LabelPlacement.trace([(x: Double(map.plot.minX), y: y), (x: Double(map.plot.maxX), y: y)], weight: 1)
        }
        if let target = nominalTarget { marker(target.date, target.value) }
        if isLarge {
            if let now = latestActual { marker(now.date, now.value(real: showsReal)) }
            if let retirementDate, inWindow(retirementDate) {
                vertical(retirementDate, weight: 1)
                if let peak = projectedPoint(near: retirementDate) { marker(peak.date, peak.value(real: showsReal)) }
            }
            if let reach = targetReached, inWindow(reach.date) { marker(reach.date, reach.value(real: showsReal)) }
            if let depletionDate, inWindow(depletionDate) { vertical(depletionDate, weight: 1) }
        }
        return ink
    }

    @ViewBuilder
    private func labelView(_ label: ChartLabel) -> some View {
        switch label.style {
        case .mark:
            markLabel(label.text, color: label.color)
        case .event:
            // 바탕을 깐다 — 이제 다른 선 위에도 놓일 수 있다.
            Text(label.text)
                .font(.scaled(isLarge ? 10 : 7.5))
                .foregroundStyle(isLarge ? Color.muted : Color.faint)
                .lineLimit(1)
                .padding(.horizontal, 2)
                .background(Color.raised.opacity(0.85), in: RoundedRectangle(cornerRadius: 2))
        }
    }

    private var placeholder: some View {
        VStack(spacing: 6) {
            Text("궤적은 점검을 두 번 하면 그려집니다")
                .font(.scaled(12))
                .foregroundStyle(Color.muted)
            Text("계획 탭에서 월 적립액과 기대수익률을 넣으면 예측선이 먼저 나타납니다")
                .font(.scaled(11))
                .foregroundStyle(Color.faint)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 168)
    }

    // MARK: - 보는 창

    /// 고른 기간 안의 점.
    private var spanPoints: [Point] {
        guard let range = dateRange else { return points }
        return points.filter { range.contains($0.date) }
    }

    /// **그리는 점** — 좁혀 보고 있으면 그 구간 안의 점과, 계열마다 양 끝 바로 바깥 점 하나씩(215번).
    /// 바깥 점이 있어야 선이 구간 끝까지 이어진다 — 넘친 부분은 그림 테두리에서 잘린다.
    private var visiblePoints: [Point] {
        guard isLarge, let zoom else { return spanPoints }
        var result: [Point] = []
        for series in [Point.Series.actual, .projected, .plan] {
            let line = spanPoints.filter { $0.series == series }.sorted { $0.date < $1.date }
            guard !line.isEmpty else { continue }
            let start = line.lastIndex { $0.date < zoom.lowerBound } ?? 0
            let end = line.firstIndex { $0.date > zoom.upperBound } ?? (line.count - 1)
            if start <= end { result += line[start...end] }
        }
        return result
    }

    private var visibleEvents: [EventMark] {
        var shown = events
        if let range = dateRange { shown = shown.filter { range.contains($0.date) } }
        if isLarge, let zoom { shown = shown.filter { zoom.contains($0.date) } }
        return shown
    }

    // MARK: - 넓히고 좁히기 (215번)

    /// 좁혀 볼 수 있는 가장 넓은 구간 — 고른 기간의 첫 점부터 끝 점까지.
    private var fullBounds: ClosedRange<Date>? {
        let dates = spanPoints.map(\.date)
        guard let first = dates.min(), let last = dates.max(), first < last else { return nil }
        return first...last
    }

    /// 가장 좁게는 석 달 — 주간 점이 열서너 개 보인다.
    private static let minZoomSeconds: Double = 91 * 86_400

    /// 실제 기록 점을 찍을 만큼 성긴가 — 주마다 하나라 그 간격이 4pt 보다 좁으면 선만.
    private var marksVisible: Bool {
        guard let window = zoom ?? fullBounds else { return true }
        return ChartWindow.showsMarks(step: 7 * 86_400, window: Self.seconds(window), width: plotWidth)
    }

    private static func seconds(_ range: ClosedRange<Date>) -> ChartWindow.Span {
        ChartWindow.Span(lower: range.lowerBound.timeIntervalSinceReferenceDate,
                         upper: range.upperBound.timeIntervalSinceReferenceDate)
    }

    private static func dates(_ span: ChartWindow.Span) -> ClosedRange<Date> {
        Date(timeIntervalSinceReferenceDate: span.lower)...Date(timeIntervalSinceReferenceDate: span.upper)
    }

    /// 크게 보기의 손짓 — **두 손가락으로 넓히고 좁히기 · 끌어서 넘기기 · 누르거나 길게 눌러 끌면 값**.
    /// 길게 누르기가 먼저 이기면 값 읽기, 그 전에 손가락이 움직이면 넘기기(주식 앱과 같은 약속, 11-08 사용자).
    private func largeGestures(proxy: ChartProxy, plot: CGRect) -> some Gesture {
        let select = LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                if case .second(true, let drag?) = value {
                    scrubDate = proxy.value(atX: drag.location.x - plot.minX, as: Date.self)
                }
            }
            .onEnded { _ in scrubDate = nil }
        let sweep = DragGesture(minimumDistance: 10)
            .onChanged { value in panWindow(by: value.translation.width, width: plot.width) }
            .onEnded { _ in panBase = nil }
        let pinch = MagnifyGesture()
            .onChanged { value in zoomWindow(by: value.magnification, anchor: value.startAnchor.x) }
            .onEnded { _ in
                zoomBase = nil
                isPinching = false
            }
        let tap = SpatialTapGesture()
            .onEnded { value in
                if let date = proxy.value(atX: value.location.x - plot.minX, as: Date.self) { pinnedDate = date }
            }
        return select.exclusively(before: sweep).simultaneously(with: pinch).simultaneously(with: tap)
    }

    private func zoomWindow(by scale: CGFloat, anchor: CGFloat) {
        guard let bounds = fullBounds else { return }
        isPinching = true
        let base = zoomBase ?? zoom ?? bounds
        if zoomBase == nil { zoomBase = base }
        let result = ChartWindow.zoomed(Self.seconds(base), by: Double(scale), anchor: Double(anchor),
                                        bounds: Self.seconds(bounds), minLength: Self.minZoomSeconds)
        // 기간 전체까지 넓혔으면 좁힌 것이 없는 것과 같다 — `전체 보기` 단추도 사라진다.
        zoom = result.length >= Self.seconds(bounds).length ? nil : Self.dates(result)
    }

    private func panWindow(by points: CGFloat, width: CGFloat) {
        guard !isPinching, let current = zoom, let bounds = fullBounds else { return }
        let base = panBase ?? current
        if panBase == nil { panBase = base }
        let delta = ChartWindow.panDelta(points: Double(points), width: Double(width), window: Self.seconds(base))
        zoom = Self.dates(ChartWindow.panned(Self.seconds(base), by: delta, bounds: Self.seconds(bounds)))
    }

    /// CI 스크린샷이 **좁혀 본 모습**을 찍게 (215번) — 실행 인자 `-trajectory.zoomMonths 6` 이면 오늘을 가운데 두고 그 달 수만큼.
    /// 손짓은 스크린샷으로 못 찍는다.
    private func applyLaunchZoom() {
        let months = UserDefaults.standard.integer(forKey: "trajectory.zoomMonths")
        guard isLarge, zoom == nil, months > 0, let bounds = fullBounds else { return }
        let half = Double(months) * 30.44 * 86_400 / 2
        let center = today.timeIntervalSinceReferenceDate
        let window = ChartWindow.clamp(ChartWindow.Span(lower: center - half, upper: center + half),
                                       to: Self.seconds(bounds))
        zoom = Self.dates(window)
    }

    private var dateRange: ClosedRange<Date>? {
        // 은퇴까지는 오른쪽만 자른다. 왼쪽(적어 온 기록)은 남길수록 좋다.
        if span == .retirement {
            guard let retirementDate else { return nil }
            let first = points.map(\.date).min() ?? today
            return min(first, today)...max(retirementDate, today)
        }
        guard let years = span.years else { return nil }
        let calendar = Calendar.app
        guard
            let from = calendar.date(byAdding: .year, value: -years, to: today),
            let to = calendar.date(byAdding: .year, value: years, to: today)
        else { return nil }
        return from...to
    }

    /// **목표선은 넓은 창에서만 그린다.** 좁은 창에서 수십억짜리 선을 그리면
    /// 그 하나 때문에 축이 늘어나 나머지가 전부 바닥에 눌린다.
    private var showsTarget: Bool {
        // 몇 달로 좁혀 본 동안은 빼다 — 수십억 목표 하나가 세로 축을 늘여 지금 몇 달이 바닥에 붙는다 (215번).
        (span == .retirement || span == .all) && targetMinor > 0 && !(isLarge && zoom != nil)
    }

    /// 명목 보기의 목표 점 — 은퇴 시점 · 그해 돈 (208번).
    private var nominalTarget: (date: Date, value: Double)? {
        guard showsTarget, !showsReal, let retirementDate, inWindow(retirementDate),
              let nominal = targetAtRetirementMinor, nominal > 0 else { return nil }
        return (retirementDate, Double(nominal))
    }

    /// 창 안의 날짜인가 — 실제 · 예측 점이 그리는 범위. 예측 점은 석 달마다라 끝 점이 은퇴 해 마지막 날보다
    /// 몇 달 앞에서 멈춘다 — `은퇴까지` 창에서 은퇴 표시가 빠지지 않게 끝에 200일을 둔다 (208번 CI 스크린샷).
    private func inWindow(_ date: Date) -> Bool {
        if isLarge, let zoom { return zoom.contains(date) }
        guard let first = visiblePoints.map(\.date).min(), let last = visiblePoints.map(\.date).max()
        else { return false }
        return date >= first && date <= last.addingTimeInterval(200 * 86_400)
    }

    /// 가장 최근에 적은 기록.
    private var latestActual: Point? {
        visiblePoints.filter { $0.series == .actual && inWindow($0.date) }.max { $0.date < $1.date }
    }

    /// 그 날짜에 가장 가까운 예측 점(200일 안).
    private func projectedPoint(near date: Date) -> Point? {
        let candidates = visiblePoints.filter { $0.series == .projected }
        guard let nearest = candidates.min(by: {
            abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
        }), abs(nearest.date.timeIntervalSince(date)) <= 200 * 86_400 else { return nil }
        return nearest
    }

    /// 예측이 **오늘 돈으로** 목표에 처음 닿는 점 (목표가 오늘 돈이라 같은 돈끼리 견준다, 194번 E3).
    private var targetReached: Point? {
        guard targetMinor > 0 else { return nil }
        return points
            .filter { $0.series == .projected && $0.date > today }
            .sorted { $0.date < $1.date }
            .first { ($0.realMinor ?? $0.minor) >= targetMinor }
    }

    private func year(_ date: Date) -> String {
        String(Calendar.app.component(.year, from: date))
    }

    private func money(_ raw: Double) -> String {
        Won.compact(Money(minorUnits: SafeMath.clampedInt(raw), currency: .krw))
    }

    /// 그림 위 글씨 하나 — 바탕을 깔아 선 위에서도 읽힌다.
    private func markLabel(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.figure(10, weight: .semibold))
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Color.raised.opacity(0.85), in: RoundedRectangle(cornerRadius: 3))
    }

    // MARK: - 축

    /// **바닥은 0이다.** 최솟값에서 시작하면 없는 기울기가 생겨 증감이 실제보다
    /// 커 보인다. 복리를 정직하게 보여주려면 바닥이 0이어야 한다.
    /// 순자산이 음수인 구간이 있으면 그때만 0 아래로 내린다.
    private var domain: ClosedRange<Double> {
        let values = visiblePoints.map { $0.value(real: showsReal) }
        // **좁혀 본 동안만 바닥을 띄운다** (215번, 11-08 CI 스크린샷 37). 몇 달을 크게 보려고 좁혔는데 바닥이 0이면
        // 주간 기록이 위쪽 한 줄로 납작해져 "자세히" 가 안 된다. 보이는 값의 위아래에 여유를 두고 맞춘다 —
        // 좁히지 않은 그림은 아래 규칙(바닥 0) 그대로라 처음 보는 모양은 정직하다. `전체 보기` 로 언제든 돌아간다.
        if isLarge, zoom != nil, let low = values.min(), let high = values.max() {
            let pad = max((high - low) * 0.15, abs(high) * 0.02, 1_000_000)
            return (low - pad)...(high + pad)
        }
        var upper = values.max() ?? 0
        if showsTarget && showsReal { upper = max(upper, Double(targetMinor)) }
        if let target = nominalTarget { upper = max(upper, target.value) }
        let lower = min(0, values.min() ?? 0)
        // 위쪽에 숨 쉴 틈을 둔다. 최고점이 천장에 닿으면 선이 잘려 보인다.
        return lower...max(upper * 1.08, lower + 1_000_000)
    }

    /// 축 눈금 글자. 눈금은 대개 딱 떨어지는 값이라 `60.0억` 이 아니라 `60억` 이다.
    /// 소수가 필요할 때만 한 자리를 붙인다.
    private func axisLabel(_ raw: Double) -> String {
        // **여기서 앱이 죽었다** (159번, 2026-09-19). `raw` 는 우리가 만든 값이
        // 아니라 Charts 가 도메인에서 뽑아 건네주는 것이라, 자료에 터무니없이
        // 큰 금액이 하나 들어가면 `Int` 범위를 넘는다. `Int(raw)` 는 그때
        // 그 자리에서 트랩이고, 현황판이 첫 화면이라 **값을 고칠 기회조차
        // 없었다.** 이상한 자료는 이상한 눈금으로 보여 줘야지 멈추면 안 된다.
        let value = SafeMath.clampedInt(raw)
        let eok = 100_000_000
        guard value >= eok else {
            return Won.compact(Money(minorUnits: value, currency: .krw))
        }
        // **나누기를 먼저.** `value * 10` 도 같은 이유로 넘친다.
        // (value + 0.5억) / 0.1억 은 value/1억 을 소수 첫째 자리에서 반올림한 것과 같다.
        let tenths = (value + eok / 20) / (eok / 10)
        let text = tenths % 10 == 0 ? "\(tenths / 10)억" : "\(tenths / 10).\(tenths % 10)억"
        return AmountPrivacy.mask(text)
    }

    // MARK: - x 눈금 (208 · 215 · 290번)

    /// **x 눈금** — 셈은 `Core.TimeAxisTicks`. 그림의 폭과 글씨의 폭으로 간격을 고른다 (290번).
    ///
    /// 예전에는 기간(해 수)만 보고 간격을 골라, 기록이 오래된 집의 `5년`(9 ~ 10년)이 5년 간격이 되고
    /// 안쪽 눈금이 "양 끝에서 반 칸 안" 이라 다 빠졌다 — 양 끝 해만 남았다. `1년` 은 달 눈금이 없었다.
    /// - 두 해 남짓 안이면 **달 눈금** — `1년` 보기와, 크게 보기에서 좁혀 본 구간(215번).
    /// - 그보다 길면 **해 눈금** — 처음 해를 늘 적고, 끝 해는 딱 떨어지면 제자리에, 아니면 끝 점에.
    /// - 크게 보기는 자세히 보려고 연 화면이라 글씨 사이 틈을 덜 준다(같은 기간이 한 단계 촘촘해진다).
    private var axisTicks: [TimeAxisTicks.Tick] {
        guard let bounds = tickBounds else { return [] }
        let (first, last) = bounds
        let seconds = last.timeIntervalSince(first)
        let width = max(plotWidth, 1)
        if usesMonthTicks {
            // 글씨는 눈금선의 오른쪽에 붙는다 — 한 칸에 긴 글씨(`2026.04`) 하나와 틈이 들어가야 다음 글씨와 안 포갠다.
            let spacing = yearMonthLabelWidth + 3
            let step = TimeAxisTicks.stride(units: seconds / (30.4375 * 86_400), width: width,
                                        minSpacing: spacing, candidates: [1, 2, 3, 6])
            // 글씨가 그림 오른쪽 밖으로 나가지 않을 만큼 끝에서 띄운다 (선과 글씨 사이 4pt 를 더해서).
            let perPoint = seconds / width
            return TimeAxisTicks.monthTicks(from: first, to: last, step: step,
                                        trailingGap: (monthLabelWidth + 6) * perPoint,
                                        wideTrailingGap: (yearMonthLabelWidth + 6) * perPoint,
                                        calendar: .app)
                .map { TimeAxisTicks.Tick(date: $0, kind: .inner) }
        }
        let step = TimeAxisTicks.stride(units: seconds / (365.25 * 86_400), width: width,
                                    minSpacing: yearLabelWidth * (isLarge ? 1.4 : 2),
                                    candidates: [1, 2, 5, 10, 20])
        return TimeAxisTicks.yearTicks(from: first, to: last, step: step,
                                   labelSpan: yearLabelWidth / width * seconds, calendar: .app)
    }

    /// 눈금 글씨의 크기 — 글자 크기 설정을 따라 커진다(`Font.figure` 와 같은 배율).
    private var tickFontSize: CGFloat { isLarge ? 10 : 8 }
    private var tickEm: Double { Double(Font.scaledLength(tickFontSize)) }
    /// 글씨 폭 어림 — 고정폭 숫자 한 자가 0.62em, 한글 한 자가 1em.
    private var yearLabelWidth: Double { tickEm * 2.5 }        // `2031`
    private var monthLabelWidth: Double { tickEm * 2.3 }       // `10월`
    private var yearMonthLabelWidth: Double { tickEm * 4.1 }   // `2026.04`

    private func xAxis(_ ticks: [TimeAxisTicks.Tick]) -> some AxisContent {
        let months = usesMonthTicks
        return AxisMarks(values: ticks.map(\.date)) { value in
            AxisGridLine().foregroundStyle(Color.rule.opacity(0.6))
            // 양 끝 점의 글씨는 안쪽으로 뻗는다 — 가운데에 달면 그림 밖으로 반쯤 잘렸다("20…", 208번).
            // 딱 떨어지는 해 · 달은 `.top` — Swift Charts 는 이것을 눈금선의 오른쪽에 적는다(가운데가 아니다).
            // `TimeAxisTicks` 의 틈 셈이 그 자리를 따른다.
            AxisValueLabel(anchor: Self.labelAnchor(ticks, at: value.index)) {
                if let date = value.as(Date.self) {
                    Text(verbatim: months ? Self.monthLabel(date, isFirst: value.index == 0)
                                          : "\(Calendar.app.component(.year, from: date))")
                        .font(.figure(tickFontSize))
                        .foregroundStyle(Color.faint)
                }
            }
        }
    }

    private static func labelAnchor(_ ticks: [TimeAxisTicks.Tick], at index: Int) -> UnitPoint {
        guard ticks.indices.contains(index) else { return .top }
        switch ticks[index].kind {
        case .start: return .topLeading
        case .inner: return .top
        case .end: return .topTrailing
        }
    }

    /// 달 눈금의 글씨 — 첫 눈금과 1월에만 해를 붙인다(`2026.04` · `7월` · `10월` · `2027.01`).
    /// 다 `2026.07` 로 적으면 석 달 간격에서 글씨가 붙는다. 한국어 로케일의 `.dateTime.year()` 는 `2031년` 이라 쓰지 않는다.
    private static func monthLabel(_ date: Date, isFirst: Bool) -> String {
        let month = Calendar.app.component(.month, from: date)
        return isFirst || month == 1 ? DateText.yearMonth(date) : "\(month)월"
    }

    /// 눈금을 세울 양 끝 — 좁혀 보고 있으면 그 구간, 아니면 그리는 점의 처음과 끝.
    private var tickBounds: (Date, Date)? {
        if isLarge, let zoom { return (zoom.lowerBound, zoom.upperBound) }
        let dates = visiblePoints.map(\.date)
        guard let first = dates.min(), let last = dates.max(), first < last else { return nil }
        return (first, last)
    }

    /// **두 해 남짓 안이면 달 눈금** (215 · 290번). 해 눈금만 두면 `1년` 보기에는 양 끝 해뿐이고,
    /// 석 달로 좁혀 보면 눈금이 하나도 없다.
    private var usesMonthTicks: Bool {
        guard let bounds = tickBounds else { return false }
        return TimeAxisTicks.prefersMonths(from: bounds.0, to: bounds.1)
    }
}

/// 글씨가 붙을 곳 — `LabelLayout` 이 글씨마다 읽는다.
private struct LabelAnchorKey: LayoutValueKey {
    static let defaultValue: LabelPlacement.Anchor? = nil
}

/// **글씨를 실제로 재서 놓는 자리** (209번). 글자 수로 크기를 어림하면 큰 글씨 설정에서 어긋난다 —
/// `Layout` 은 놓기 전에 글씨마다 제 크기를 물을 수 있어서, 잰 크기를 `LabelPlacement` 에 넘기고
/// 돌려받은 자리에 놓는다. 놓을 곳이 없는 글씨는 그림 밖 멀리 두고 겉을 잘라(`clipped`) 감춘다 —
/// `Layout` 에는 감추기가 없다.
private struct LabelLayout: Layout {
    /// 그림 안쪽 — 이 겹의 좌표로.
    let bounds: LabelPlacement.Box
    let ink: [LabelPlacement.Ink]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in rect: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let requests = zip(subviews, sizes).map { subview, size in
            LabelPlacement.Request(anchor: subview[LabelAnchorKey.self] ?? .point(x: 0, y: 0),
                                   width: Double(size.width), height: Double(size.height))
        }
        let boxes = LabelPlacement.place(requests, in: bounds, ink: ink)
        for (index, subview) in subviews.enumerated() {
            let origin = boxes[index].map { CGPoint(x: rect.minX + $0.minX, y: rect.minY + $0.minY) }
                ?? CGPoint(x: rect.minX - 10_000, y: rect.minY - 10_000)
            subview.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(sizes[index]))
        }
    }
}

/// 카드에서만 누르기 · 끌기로 값을 읽는다 (215번). 크게 보기는 끌기가 넘기기라 손짓 겹이 따로 받는다.
private struct CardSelection: ViewModifier {
    let enabled: Bool
    @Binding var date: Date?

    func body(content: Content) -> some View {
        if enabled {
            content.chartXSelection(value: $date)
        } else {
            content
        }
    }
}

/// 좁혀 본 구간이 있을 때만 x 범위를 못 박는다 (215번). 없으면 지금까지처럼 점이 정한다 — 카드 모양이 그대로다.
private struct ZoomedXScale: ViewModifier {
    let domain: ClosedRange<Date>?

    func body(content: Content) -> some View {
        if let domain {
            content.chartXScale(domain: domain)
        } else {
            content
        }
    }
}
