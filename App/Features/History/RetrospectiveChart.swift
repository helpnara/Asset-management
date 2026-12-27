import Charts
import Core
import SwiftUI

/// **회고의 달별 · 주별 그림** (276번, 12-15 사용자: *"주단위로 값이 나오니깐 월봉, 연봉 처럼"* →
/// *"회고가 가장 좋은 것 같아. 순자산궤적은 조금 역할이 다르니깐"*).
///
/// 봉 대신 막대다 — 순자산은 넣은 돈 · 꺼내 쓴 돈 · 시장이 함께 움직여서 봉의 오르내림만으로는 까닭을 모른다.
/// - **연간**: 달마다 증감을 `넣은 돈` · `자란 돈`(줄었으면 `줄어든 돈`) 으로 나눠 쌓은 막대.
///   누른 달이 진하게 남고 아래 줄이 그 달을 말한다(누르기 전에는 마지막 달).
/// - **월간**: 그달의 주별 순자산 선. 누른 주가 남고 그 주의 값 · 지난주 대비.
///
/// **277번 (12-15 사용자: *"그래프마다 단위 표기법 수정 필요 · 막대 하나를 누르고 있어야 값이 고정되는데"*)** —
/// 축은 궤적 차트와 같은 한국어 단위(`5,310만` · `3.0억`), 달은 `10월`, 주는 `12.05`. 고른 것은 손을 떼도 남는다.
/// 계산은 `PeriodBars`(Core) — 넣은 돈은 회고 카드와 같은 어림이다. 금액 가리기가 켜지면 축과 값을 가린다.
struct RetrospectiveChart: View {
    let period: Retrospective.Period
    let points: [WeeklyValue]
    let monthlyContribution: Money
    /// 계획 금액을 고친 날과 실제 넣는 금액 (292번) — 달마다 그때의 금액으로 센다. 없으면 금액 하나로.
    var schedule: ContributionSchedule?
    let lumps: [DatedAmount]

    @AppStorage(AmountPrivacy.key) private var hideAmounts = false
    /// 누르는 동안의 위치 — Charts 가 손을 떼면 지운다.
    @State private var hover: Date?
    /// **손을 떼도 남는 고른 시점** (277번). 누른 순간 `hover` 에서 옮겨 담는다.
    @State private var pinned: Date?

    private static let contributedKey = "넣은 돈"
    private static let grownKey = "자란 돈"
    private static let shrunkKey = "줄어든 돈"

    private var bars: [MonthBar] {
        PeriodBars.months(from: period.start, to: period.end, points: points,
                          monthlyContribution: monthlyContribution, schedule: schedule, lumps: lumps)
    }

    private var weekly: [WeeklyValue] {
        points.filter { $0.date >= period.start && $0.date < period.end }.sorted { $0.date < $1.date }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(period.scope == .year ? "달마다 — 넣은 돈 · 자란 돈" : "주마다 — 순자산")
                .eyebrowStyle()
            if period.scope == .year {
                yearChart
            } else {
                monthChart
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onChange(of: hover) { _, value in
            if let value { pinned = value }
        }
        // 기간을 넘기면 고른 것을 지운다 — 다른 해의 같은 달을 가리키지 않게.
        .onChange(of: period) { _, _ in pinned = nil }
    }

    // MARK: - 축

    /// 금액 눈금 — 궤적 차트와 같은 한 단위 축약(`5,310만` · `3.0억`). 가리기가 켜지면 눈금 글자를 비운다. 글씨는 11pt(원칙: 그 아래는 안 쓴다).
    private func amountAxis(sign: KoreanAmountFormatter.SignStyle) -> some AxisContent {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
            AxisGridLine().foregroundStyle(Color.rule)
            AxisValueLabel {
                if let raw = value.as(Double.self), !hideAmounts {
                    // Charts 가 건네는 값이라 터무니없이 클 수 있다 — 자르고 쓴다 (159번).
                    Text(Won.compact(Money(minorUnits: SafeMath.clampedInt(raw), currency: .krw), sign: sign))
                        .font(.figure(11))
                        .foregroundStyle(Color.faint)
                }
            }
        }
    }

    // MARK: - 연간

    @ViewBuilder private var yearChart: some View {
        let bars = self.bars
        if bars.contains(where: { $0.attribution != nil }) {
            let focus = focused(bars)
            // **목돈은 막대에서 뗀다** (291번). 목돈 든 달 하나가 눈금을 다 써서 나머지 열한 달이 납작했다 —
            // 막대에는 달마다 넣는 몫과 자란 돈만 쌓고, 목돈은 그 달 위에 작은 표시와 금액으로 적는다.
            let markerLevel = PeriodBars.lumpMarkerLevel(bars)
            let markerCeiling = PeriodBars.lumpMarkerLevel(bars, headroom: 0.6)
            Chart {
                ForEach(bars) { bar in
                    if let split = bar.attribution, let steady = bar.steadyContribution {
                        let isFocus = bar.monthStart == focus?.monthStart
                        BarMark(x: .value("달", bar.monthStart, unit: .month),
                                y: .value("금액", Double(steady.minorUnits)))
                            .foregroundStyle(by: .value("몫", Self.contributedKey))
                            .opacity(isFocus ? 1 : 0.45)
                        BarMark(x: .value("달", bar.monthStart, unit: .month),
                                y: .value("금액", Double(split.gained.minorUnits)))
                            .foregroundStyle(by: .value("몫", split.gained.minorUnits >= 0 ? Self.grownKey : Self.shrunkKey))
                            .opacity(isFocus ? 1 : 0.45)
                        if let markerLevel, bar.lumpSum.minorUnits != 0 {
                            PointMark(x: .value("달", bar.monthStart, unit: .month),
                                      y: .value("금액", markerLevel))
                                .symbol(.diamond)
                                .symbolSize(30)
                                .foregroundStyle(Color.muted)
                                .opacity(isFocus ? 1 : 0.6)
                                // 글씨는 표시 **위**에 둔다 — 아래에 두면 옆 달의 높은 막대와 겹친다(CI 83번 그림).
                                .annotation(position: .top, spacing: 2,
                                            overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                                    Text(lumpLabel(bar.lumpSum))
                                        .font(.figure(11))
                                        .foregroundStyle(Color.muted)
                                        .opacity(isFocus ? 1 : 0.7)
                                }
                        }
                    }
                }
                RuleMark(y: .value("0", 0))
                    .foregroundStyle(Color.faint)
                    .lineStyle(StrokeStyle(lineWidth: 0.6))
                // 표시 위에 금액 글씨가 설 자리 — 보이지 않는 선 하나로 세로 눈금을 그만큼 넓힌다.
                if let markerCeiling {
                    RuleMark(y: .value("목돈 글씨 자리", markerCeiling))
                        .opacity(0)
                        .accessibilityHidden(true)
                }
            }
            .chartForegroundStyleScale([
                Self.contributedKey: Color.brand.opacity(0.5),
                Self.grownKey: Color.gain,
                Self.shrunkKey: Color.loss,
            ])
            .chartLegend(position: .bottom, alignment: .leading, spacing: 8)
            .chartXScale(domain: period.start...period.end)
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { value in
                    AxisValueLabel(centered: true) {
                        if let date = value.as(Date.self) {
                            Text(verbatim: "\(Calendar.app.component(.month, from: date))월")
                                .font(.figure(11))
                                .foregroundStyle(Color.faint)
                        }
                    }
                }
            }
            .chartYAxis { amountAxis(sign: .negativeOnly) }
            .chartXSelection(value: $hover)
            .frame(height: 190)

            if let focus {
                monthDetail(focus)
            }
            Text(markerLevel == nil ? "막대를 누르면 그 달을 봅니다."
                                    : "막대를 누르면 그 달을 봅니다. ◆ 는 그 달의 목돈 — 막대에는 넣지 않았습니다.")
                .font(.scaled(11))
                .foregroundStyle(Color.faint)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            // 첫 달도 그 달의 첫 기록부터 재므로(283번) 두 주면 막대가 선다.
            empty("점검이 두 주 이상 쌓이면 달마다 넣은 돈 · 자란 돈이 막대로 보입니다.")
        }
    }

    /// 고른 달, 없으면 증감을 나눈 마지막 달.
    private func focused(_ bars: [MonthBar]) -> MonthBar? {
        let calendar = Calendar.app
        if let pinned,
           let bar = bars.first(where: { $0.attribution != nil
               && calendar.isDate($0.monthStart, equalTo: pinned, toGranularity: .month) }) {
            return bar
        }
        return bars.last { $0.attribution != nil }
    }

    /// 표시 옆 글씨 — `목돈 +8,000만`. 금액 가리기가 켜지면 금액을 뺀다(`Won` 이 가려 주지만 부호만 남으면 어색하다).
    private func lumpLabel(_ lump: Money) -> String {
        hideAmounts ? "목돈" : "목돈 \(Won.abbreviated(lump, sign: .always))"
    }

    /// 그달 줄에 붙는 말 — `(목돈 +8,000만원 포함)`. 목돈이 없으면 빈 글.
    private func lumpNote(_ lump: Money) -> String {
        guard lump.minorUnits != 0 else { return "" }
        return hideAmounts ? "(목돈 포함)" : "(목돈 \(Won.abbreviated(lump, suffix: "원", sign: .always)) 포함)"
    }

    private func monthDetail(_ bar: MonthBar) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(DateText.yearMonth(bar.monthStart))
                    .font(.scaled(12.5, weight: .semibold))
                    .foregroundStyle(Color.ink)
                Spacer()
                if let split = bar.attribution {
                    Text(Won.abbreviated(split.change, suffix: "원", sign: .always))
                        .font(.figure(13, weight: .semibold))
                        .foregroundStyle(split.change.minorUnits >= 0 ? Color.gain : Color.loss)
                }
            }
            if let split = bar.attribution {
                // 그달 줄의 넣은 돈은 목돈까지 든 값 그대로다(증감 = 넣은 돈 + 자란 돈). 목돈이 있으면 그 몫을 밝힌다 (291번).
                Text("넣은 \(Won.abbreviated(split.contributed, suffix: "원", sign: .always))\(lumpNote(bar.lumpSum)) · 자란 \(Won.abbreviated(split.gained, suffix: "원", sign: .always))")
                    .font(.figure(11.5))
                    .foregroundStyle(Color.muted)
            }
            Text("월말 \(Won.abbreviated(bar.endValue, suffix: "원")) · 그달 \(Won.abbreviated(bar.low, suffix: "원")) ~ \(Won.abbreviated(bar.high, suffix: "원")) · 점검 \(bar.weeks)주")
                .font(.figure(11.5))
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 월간

    @ViewBuilder private var monthChart: some View {
        let weekly = self.weekly
        if weekly.count >= 2 {
            // 금액은 정수로 고른다 — 실수는 그리는 축에만 쓴다(ADR-0003).
            let lowMinor = weekly.map(\.value.minorUnits).min() ?? 0
            let highMinor = weekly.map(\.value.minorUnits).max() ?? 0
            let low = Double(lowMinor)
            let high = Double(highMinor)
            let pad = max((high - low) * 0.2, abs(high) * 0.002, 1)
            let focus = focusedWeek(weekly)
            Chart {
                ForEach(weekly, id: \.date) { point in
                    AreaMark(x: .value("주", point.date),
                             yStart: .value("바닥", low - pad),
                             yEnd: .value("순자산", Double(point.value.minorUnits)))
                        .foregroundStyle(Color.brand.opacity(0.08))
                    LineMark(x: .value("주", point.date), y: .value("순자산", Double(point.value.minorUnits)))
                        .foregroundStyle(Color.brand)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    PointMark(x: .value("주", point.date), y: .value("순자산", Double(point.value.minorUnits)))
                        .foregroundStyle(point.date == focus?.date ? Color.brand : Color.brand.opacity(0.5))
                        .symbolSize(point.date == focus?.date ? 70 : 26)
                }
                if let focus {
                    RuleMark(x: .value("고른 주", focus.date))
                        .foregroundStyle(Color.faint.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                }
            }
            // 그달의 흔들림이 보이게 축을 0 에서 띄운다 — 0 부터 그리면 선이 납작해진다.
            .chartYScale(domain: (low - pad)...(high + pad))
            .chartXAxis {
                AxisMarks(values: weekly.map(\.date)) { value in
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(verbatim: DateText.short(date))
                                .font(.figure(11))
                                .foregroundStyle(Color.faint)
                        }
                    }
                }
            }
            .chartYAxis { amountAxis(sign: .negativeOnly) }
            .chartXSelection(value: $hover)
            .frame(height: 160)

            if let focus {
                weekDetail(focus, in: weekly)
            }
            let first = weekly.first!.value
            let last = weekly.last!.value
            Text("그달 \(Won.abbreviated(Money(minorUnits: lowMinor, currency: .krw), suffix: "원")) ~ \(Won.abbreviated(Money(minorUnits: highMinor, currency: .krw), suffix: "원")) · 첫 주 → 마지막 주 \(Won.abbreviated(last - first, suffix: "원", sign: .always))")
                .font(.figure(11.5))
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            empty("이달 점검이 두 주 이상 쌓이면 주마다 선으로 보입니다.")
        }
    }

    /// 고른 주(가장 가까운 점), 없으면 마지막 주.
    private func focusedWeek(_ weekly: [WeeklyValue]) -> WeeklyValue? {
        guard let pinned else { return weekly.last }
        return weekly.min { abs($0.date.timeIntervalSince(pinned)) < abs($1.date.timeIntervalSince(pinned)) }
    }

    private func weekDetail(_ point: WeeklyValue, in weekly: [WeeklyValue]) -> some View {
        let previous = points.filter { $0.date < point.date }.max { $0.date < $1.date }
        return HStack(alignment: .firstTextBaseline) {
            Text(DateText.short(point.date))
                .font(.scaled(12.5, weight: .semibold))
                .foregroundStyle(Color.ink)
            Text(Won.abbreviated(point.value, suffix: "원"))
                .font(.figure(12.5))
                .foregroundStyle(Color.bodyText)
            Spacer()
            if let previous {
                let change = point.value - previous.value
                Text("지난주보다 \(Won.abbreviated(change, suffix: "원", sign: .always))")
                    .font(.figure(11.5))
                    .foregroundStyle(change.minorUnits >= 0 ? Color.gain : Color.loss)
            }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(.scaled(12))
            .foregroundStyle(Color.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
