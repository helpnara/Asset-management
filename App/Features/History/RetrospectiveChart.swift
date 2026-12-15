import Charts
import Core
import SwiftUI

/// **회고의 달별 · 주별 그림** (276번, 12-15 사용자: *"주단위로 값이 나오니깐 월봉, 연봉 처럼"* →
/// *"회고가 가장 좋은 것 같아. 순자산궤적은 조금 역할이 다르니깐"*).
///
/// 봉 대신 막대다 — 순자산은 넣은 돈 · 꺼내 쓴 돈 · 시장이 함께 움직여서 봉의 오르내림만으로는 까닭을 모른다.
/// - **연간**: 달마다 증감을 `넣은 돈` · `자란 돈` 으로 나눠 쌓은 막대 열두 개(월봉 열두 개를 보는 셈).
///   막대를 누르면 그 달의 증감 · 넣은 · 자란 · 월말 순자산 · 최저 ~ 최고.
/// - **월간**: 그달의 주별 순자산 선(그달의 봉 하나를 펼쳐 본 셈)과 최저 ~ 최고.
/// 계산은 `PeriodBars`(Core) — 넣은 돈은 회고 카드와 같은 어림이다. 금액 가리기가 켜지면 축과 값을 가린다.
struct RetrospectiveChart: View {
    let period: Retrospective.Period
    let points: [WeeklyValue]
    let monthlyContribution: Money
    let lumps: [DatedAmount]

    @AppStorage(AmountPrivacy.key) private var hideAmounts = false
    @State private var selected: Date?

    private var bars: [MonthBar] {
        PeriodBars.months(from: period.start, to: period.end, points: points,
                          monthlyContribution: monthlyContribution, lumps: lumps)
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
    }

    // MARK: - 연간

    @ViewBuilder private var yearChart: some View {
        let bars = self.bars
        if bars.contains(where: { $0.attribution != nil }) {
            Chart {
                ForEach(bars) { bar in
                    if let split = bar.attribution {
                        BarMark(x: .value("달", bar.monthStart, unit: .month),
                                y: .value("금액", Double(split.contributed.minorUnits)))
                            .foregroundStyle(by: .value("몫", "넣은 돈"))
                        BarMark(x: .value("달", bar.monthStart, unit: .month),
                                y: .value("금액", Double(split.gained.minorUnits)))
                            .foregroundStyle(by: .value("몫", "자란 돈"))
                    }
                }
                RuleMark(y: .value("0", 0))
                    .foregroundStyle(Color.faint.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 0.5))
            }
            .chartForegroundStyleScale(["넣은 돈": Color.brand.opacity(0.45), "자란 돈": Color.gain])
            .chartLegend(position: .bottom, alignment: .leading)
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { value in
                    AxisValueLabel(format: .dateTime.month(.defaultDigits), centered: true)
                }
            }
            .chartYAxis(hideAmounts ? .hidden : .automatic)
            .chartXSelection(value: $selected)
            .frame(height: 180)

            if let bar = focused(bars) {
                monthDetail(bar)
            }
        } else {
            empty("두 달 이상 기록이 쌓이면 달마다 넣은 돈 · 자란 돈이 막대로 보입니다.")
        }
    }

    /// 누른 달, 없으면 마지막 달.
    private func focused(_ bars: [MonthBar]) -> MonthBar? {
        let calendar = Calendar.app
        if let selected,
           let bar = bars.first(where: { calendar.isDate($0.monthStart, equalTo: selected, toGranularity: .month) }) {
            return bar
        }
        return bars.last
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
                Text("넣은 \(Won.abbreviated(split.contributed, suffix: "원", sign: .always)) · 자란 \(Won.abbreviated(split.gained, suffix: "원", sign: .always))")
                    .font(.figure(11.5))
                    .foregroundStyle(Color.muted)
            }
            Text("월말 \(Won.abbreviated(bar.endValue, suffix: "원")) · 그달 \(Won.abbreviated(bar.low, suffix: "원")) ~ \(Won.abbreviated(bar.high, suffix: "원")) · 점검 \(bar.weeks)주")
                .font(.figure(11.5))
                .foregroundStyle(Color.muted)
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
            let pad = max((high - low) * 0.15, abs(high) * 0.002, 1)
            Chart {
                ForEach(weekly, id: \.date) { point in
                    LineMark(x: .value("주", point.date), y: .value("순자산", Double(point.value.minorUnits)))
                        .foregroundStyle(Color.brand)
                    PointMark(x: .value("주", point.date), y: .value("순자산", Double(point.value.minorUnits)))
                        .foregroundStyle(Color.brand)
                        .symbolSize(28)
                }
            }
            // 그달의 흔들림이 보이게 축을 0 에서 띄운다 — 0 부터 그리면 선이 납작해진다.
            .chartYScale(domain: (low - pad)...(high + pad))
            .chartXAxis {
                AxisMarks(values: weekly.map(\.date)) { _ in
                    AxisValueLabel(format: .dateTime.month(.defaultDigits).day())
                }
            }
            .chartYAxis(hideAmounts ? .hidden : .automatic)
            .frame(height: 150)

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

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(.scaled(12))
            .foregroundStyle(Color.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
