import BBTrackerCore
import Charts
import SwiftUI

/// Аналитика: период (готовый или свой), точки, итоги за период, прирост по дням (или прибыль по месяцам),
/// накопленная прибыль и разбивка по точкам. Расчёт — `Analytics` в `BBTrackerCore`.
/// Окно аналитики на Mac и экран аналитики на iPhone.
public struct AnalyticsView: View {
    @ObservedObject var history: HistoryStore
    let points: [CoffeePoint]
    let now: Date
    /// Широкий экран (Mac): итоги в один ряд, графики выше.
    let wide: Bool

    @State private var preset: AnalyticsPreset
    @State private var customStart: Date
    @State private var customEnd: Date
    /// `nil` — все точки.
    @State private var selectedPoint: UUID?
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language
    /// Под мышкой (Mac), под пальцем или закреплённые нажатием (iPhone): столбец и точка накопленной прибыли — подсказка с суммой.
    @State private var hoverBar: DayKey?
    @State private var hoverCumulative: DayKey?

    public init(history: HistoryStore, points: [CoffeePoint], now: Date = Date(), preset: AnalyticsPreset = .thisMonth, wide: Bool = false) {
        self.history = history
        self.points = points
        self.now = now
        self.wide = wide
        _preset = State(initialValue: preset)
        let calendar = Calendar.current
        _customStart = State(initialValue: calendar.date(byAdding: .day, value: -13, to: now) ?? now)
        _customEnd = State(initialValue: now)
    }

    // MARK: - Данные

    /// Текущие точки и удалённые, о которых есть история (с названием из истории).
    private var allPoints: [(id: UUID, name: String, scale: MoneyScale)] {
        let current = points.map { (id: $0.id, name: $0.name, scale: MoneyScale.point($0)) }
        let known = Set(points.map(\.id))
        let deleted = history.history.points
            .filter { !known.contains($0.key) }
            .map { id, h -> (id: UUID, name: String, scale: MoneyScale) in
                let params = h.days.max { $0.key < $1.key }?.value.params ?? h.months.max { $0.key < $1.key }?.value.params
                let scale = params.map { MoneyScale.point(threshold: $0.threshold, sharePercent: $0.sharePercent) } ?? MoneyScale(min: 0, max: 0)
                return (id: id, name: L.Analytics.deleted(h.name), scale: scale)
            }
            .sorted { $0.name < $1.name }
        return current + deleted
    }

    private var selected: [(id: UUID, name: String, scale: MoneyScale)] {
        let all = allPoints
        guard let selectedPoint else { return all }
        return all.filter { $0.id == selectedPoint }
    }

    private var today: DayKey { DayKey(now) }

    private var range: DayRange {
        Analytics.range(preset, today: today,
                        custom: DayRange(start: DayKey(customStart), end: DayKey(customEnd)),
                        earliest: history.history.earliest)
    }

    private func makeReport() -> AnalyticsReport {
        let points = selected
        return Analytics.report(
            history: history.history,
            pointIDs: points.map(\.id),
            names: Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0.name) }),
            scales: Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0.scale) }),
            range: range
        )
    }

    /// Шкала цвета суммы выбранных точек за месяц.
    private var monthScale: MoneyScale {
        selected.reduce(MoneyScale(min: 0, max: 0)) { MoneyScale(min: $0.min + $1.scale.min, max: $0.max + $1.scale.max) }
    }

    // MARK: - Вид

    public var body: some View {
        let report = makeReport()
        VStack(alignment: .leading, spacing: wide ? 18 : 20) {
            controls
            Text(rangeText(report.range))
                .font(.headline)
            if report.hasData {
                totals(report)
                chartSection(report.granularity == .day ? L.Analytics.dailyGain : L.Analytics.monthlyProfit) {
                    barsChart(report)
                }
                chartSection(L.Analytics.cumulative) { cumulativeChart(report) }
                if report.points.count > 1 {
                    chartSection(L.Analytics.byPoint) { pointsBreakdown(report) }
                }
            } else {
                Text(L.Analytics.noHistory)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 20)
            }
            Text(L.Analytics.footnote)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: wide ? 16 : 10) {
                Picker(L.Analytics.period, selection: $preset) {
                    ForEach(AnalyticsPreset.allCases) { Text(L.Analytics.preset($0)).tag($0) }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .accessibilityIdentifier("analyticsPeriod")
                if allPoints.count > 1 {
                    Picker(L.Analytics.points, selection: $selectedPoint) {
                        Text(L.Analytics.allPoints).tag(UUID?.none)
                        ForEach(allPoints, id: \.id) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                Spacer(minLength: 0)
            }
            if preset == .custom {
                HStack(spacing: 12) {
                    DatePicker(L.Analytics.from, selection: $customStart, in: ...now, displayedComponents: .date)
                    DatePicker(L.Analytics.to, selection: $customEnd, in: ...now, displayedComponents: .date)
                }
                .fixedSize()
                .environment(\.locale, language.dateLocale)
            }
        }
        #if os(iOS)
        .buttonStyle(.bordered)
        #endif
    }

    private func rangeText(_ range: DayRange) -> String {
        let formatter = DateIntervalFormatter()
        formatter.locale = language.dateLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: range.start.date(), to: range.end.date())
    }

    private func totals(_ report: AnalyticsReport) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .topLeading), count: wide ? 4 : 2)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            tile(L.Analytics.profit, Money.signedEurCents(report.profit),
                 color: Money.color(report.profit, scale: monthScale.scaled(by: report.monthsFactor)))
            tile(L.Analytics.revenue, Money.eur(report.revenue))
            tile(L.Analytics.cups, Money.integer(report.cups))
            tile(L.Analytics.averageGain, report.averageDayGain.map(Money.signedEurCents) ?? "—",
                 color: report.averageDayGain.map { Money.color($0, scale: monthScale.scaled(by: MoneyScale.dayFactor)) })
        }
    }

    private func tile(_ title: String, _ value: String, color: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(value)
                .font(.system(size: wide ? 22 : 19, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(color ?? .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }

    private func chartSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(wide ? .subheadline.weight(.semibold) : .headline)
            content()
        }
    }

    private var chartHeight: CGFloat { wide ? 200 : 180 }

    /// Подписи оси сумм — через `Money` (формат региона).
    private var moneyAxis: some AxisContent {
        AxisMarks(position: .leading) { value in
            AxisGridLine()
            AxisValueLabel {
                if let amount = value.as(Double.self) { Text(Money.eur(amount)) }
            }
        }
    }

    private func barsChart(_ report: AnalyticsReport) -> some View {
        let daily = report.granularity == .day
        let scale = daily ? monthScale.scaled(by: MoneyScale.dayFactor) : monthScale
        let bars = report.bars.filter(\.hasData)
        let hoveredIndex = bars.firstIndex { $0.day == hoverBar }
        let domain = AmountAxis.domain(for: bars.map(\.value))
        return Chart {
            ForEach(bars) { bar in
                BarMark(
                    x: .value(daily ? L.Analytics.day : L.Analytics.month, bar.day.date(), unit: daily ? .day : .month),
                    y: .value(L.Analytics.amount, bar.value)
                )
                .foregroundStyle(Money.color(bar.value, scale: scale))
                .opacity(hoveredIndex == nil || hoverBar == bar.day ? 1 : 0.45)
            }
            // Подсказка — у невидимой точки на конце столбца, после всех столбцов: рисуется поверх них.
            if let hoveredIndex {
                let bar = bars[hoveredIndex]
                PointMark(
                    x: .value(L.Analytics.day, bar.day.date(), unit: daily ? .day : .month),
                    y: .value(L.Analytics.amount, bar.value)
                )
                .symbolSize(1)
                .foregroundStyle(.clear)
                .annotation(position: tooltipPosition(bar.value, in: domain),
                            alignment: edgeAlignment(hoveredIndex, of: bars.count), spacing: 4) {
                    tooltip(title: periodTitle(bar.day, daily: daily), amount: bar.value,
                            color: Money.color(bar.value, scale: scale),
                            detail: "\(L.Analytics.revenue): \(Money.eurCents(bar.revenue)) · \(L.Analytics.cups): \(Money.integer(bar.cups))")
                }
            }
        }
        .chartYScale(domain: domain)
        .chartXScale(domain: xDomain(report))
        .chartYAxis { moneyAxis }
        .chartOverlay { proxy in
            hoverLayer(proxy, selection: $hoverBar, other: $hoverCumulative) { x, snap in
                guard let date = proxy.value(atX: x, as: Date.self) else { return nil }
                let days = bars.map(\.day)
                return snap ? Analytics.nearest(to: date, in: days, granularity: report.granularity)
                    : Analytics.period(at: date, in: days, granularity: report.granularity)
            }
        }
        .environment(\.locale, language.dateLocale)
        .frame(height: chartHeight)
    }

    private func cumulativeChart(_ report: AnalyticsReport) -> some View {
        let color = Money.color(report.cumulative.last?.value ?? 0, scale: monthScale.scaled(by: report.monthsFactor))
        let unit: Calendar.Component = report.granularity == .day ? .day : .month
        let points = report.cumulative
        let hoveredIndex = points.firstIndex { $0.day == hoverCumulative }
        let domain = AmountAxis.domain(for: points.map(\.value))
        return Chart {
            RuleMark(y: .value(L.Analytics.amount, 0))
                // Именно Color.secondary: иерархический .secondary внутри графика берёт цвет графика (синий).
                .foregroundStyle(Color.secondary.opacity(0.5))
            ForEach(report.cumulative) { point in
                LineMark(
                    x: .value(L.Analytics.day, point.day.date(), unit: unit),
                    y: .value(L.Analytics.amount, point.value)
                )
                .interpolationMethod(.linear)
                .foregroundStyle(color)
                if report.cumulative.count < 40 {
                    PointMark(
                        x: .value(L.Analytics.day, point.day.date(), unit: unit),
                        y: .value(L.Analytics.amount, point.value)
                    )
                    .symbolSize(18)
                    .foregroundStyle(Money.color(point.value, scale: monthScale.scaled(by: report.monthsFactor)))
                }
            }
            // После линии, чтобы она не проходила поверх подсказки.
            if let hoveredIndex {
                let point = points[hoveredIndex]
                RuleMark(x: .value(L.Analytics.day, point.day.date(), unit: unit))
                    .foregroundStyle(Color.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                PointMark(
                    x: .value(L.Analytics.day, point.day.date(), unit: unit),
                    y: .value(L.Analytics.amount, point.value)
                )
                .symbolSize(70)
                .foregroundStyle(Money.color(point.value, scale: monthScale.scaled(by: report.monthsFactor)))
                .annotation(position: tooltipPosition(point.value, in: domain),
                            alignment: edgeAlignment(hoveredIndex, of: points.count), spacing: 6) {
                    tooltip(title: periodTitle(point.day, daily: report.granularity == .day), amount: point.value,
                            color: Money.color(point.value, scale: monthScale.scaled(by: report.monthsFactor)), detail: nil)
                }
            }
        }
        .chartYScale(domain: domain)
        .chartXScale(domain: xDomain(report))
        .chartYAxis { moneyAxis }
        .chartOverlay { proxy in
            hoverLayer(proxy, selection: $hoverCumulative, other: $hoverBar) { x, _ in
                guard let date = proxy.value(atX: x, as: Date.self) else { return nil }
                return Analytics.nearest(to: date, in: points.map(\.day), granularity: report.granularity)
            }
        }
        .environment(\.locale, language.dateLocale)
        .frame(height: chartHeight)
    }

    /// По точкам: название, столбец от общего нуля, выручка и ваша прибыль. Широко (Mac) — одной строкой,
    /// на iPhone столбец под названием и суммами.
    @ViewBuilder
    private func pointsBreakdown(_ report: AnalyticsReport) -> some View {
        let profits = report.points.map(\.profit)
        if wide {
            Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    Text(L.Analytics.point).gridColumnAlignment(.leading)
                    Color.clear.frame(height: 1)
                    Text(L.Analytics.revenue)
                    Text(L.Analytics.profit)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                ForEach(report.points) { point in
                    let color = Money.color(point.profit, scale: point.scale)
                    GridRow {
                        Text(point.name).lineLimit(1)
                        DivergingBar(layout: DivergingBarLayout(value: point.profit, in: profits), color: color)
                        Text(Money.eur(point.revenue)).foregroundStyle(.secondary)
                        Text(Money.signedEurCents(point.profit)).fontWeight(.semibold).foregroundStyle(color)
                    }
                }
            }
            .font(.callout.monospacedDigit())
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(report.points) { point in
                    let color = Money.color(point.profit, scale: point.scale)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(point.name).font(.subheadline).lineLimit(1)
                                Text("\(L.Analytics.revenue): \(Money.eur(point.revenue))")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Text(Money.signedEurCents(point.profit))
                                .font(.callout.weight(.semibold).monospacedDigit())
                                .foregroundStyle(color)
                                .fixedSize()
                        }
                        DivergingBar(layout: DivergingBarLayout(value: point.profit, in: profits), color: color)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: - Подсказка

    /// Прозрачный слой над графиком. `find(x, snap)` — что под этим местом (x — от начала области графика);
    /// `snap` — если под ним пусто, взять ближайшее. Мышь (Mac) — наведением, палец (iPhone) — ведением по графику
    /// или нажатием, см. `ChartScrubber`. `other` — выбор на соседнем графике: подсказка на экране одна.
    private func hoverLayer(_ proxy: ChartProxy, selection: Binding<DayKey?>, other: Binding<DayKey?>,
                            find: @escaping (_ x: CGFloat, _ snap: Bool) -> DayKey?) -> some View {
        GeometryReader { geometry in
            let plot = plotFrame(proxy, geometry)
            let select = { (day: DayKey?) in
                // Только при смене: ведение присылает десятки событий в секунду, а вид пересчитывает отчёт.
                if selection.wrappedValue != day { selection.wrappedValue = day }
                if other.wrappedValue != nil { other.wrappedValue = nil }
            }
            #if os(iOS)
            // За краем графика (над подписями оси) остаётся крайний столбец.
            let locate = { (location: CGPoint) in find(min(max(location.x - plot.minX, 0), plot.width), true) }
            ChartScrubber { event in
                switch event {
                case .scrub(let location): select(locate(location))
                case .scrubEnded: select(nil)
                case .tap(let location):
                    let found = locate(location)
                    select(found == selection.wrappedValue ? nil : found)
                }
            }
            #else
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location): select(find(location.x - plot.minX, false))
                    case .ended: selection.wrappedValue = nil
                    }
                }
            #endif
        }
    }

    private func plotFrame(_ proxy: ChartProxy, _ geometry: GeometryProxy) -> CGRect {
        if #available(macOS 14, iOS 17, *) {
            return proxy.plotFrame.map { geometry[$0] } ?? .zero
        } else {
            return geometry[proxy.plotAreaFrame]
        }
    }

    /// Подсказка всегда внутри графика: у верхней половины — под точкой, у нижней — над ней.
    private func tooltipPosition(_ value: Double, in domain: ClosedRange<Double>) -> AnnotationPosition {
        value > (domain.lowerBound + domain.upperBound) / 2 ? .bottom : .top
    }

    /// У краёв графика подсказка прижимается внутрь, чтобы не вылезать за окно.
    private func edgeAlignment(_ index: Int, of count: Int) -> Alignment {
        guard count > 2 else { return .center }
        let position = Double(index) / Double(count - 1)
        if position < 0.2 { return .leading }
        if position > 0.8 { return .trailing }
        return .center
    }

    /// День «15 дек. 2026 г.» или месяц «Ноябрь 2026» — на языке интерфейса.
    private func periodTitle(_ day: DayKey, daily: Bool) -> String {
        guard daily else { return ProfitTitle.month(of: day.date(), language: language) }
        let formatter = DateFormatter()
        formatter.locale = language.dateLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: day.date())
    }

    private func tooltip(title: String?, amount: Double, color: Color, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if let title {
                Text(title).font(.caption2).foregroundStyle(.secondary)
            }
            Text(Money.signedEurCents(amount))
                .font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
            if let detail {
                Text(detail).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .fixedSize()
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(.background))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.secondary.opacity(0.25)))
        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
    }

    /// Ось дат: от начала первого до конца последнего дня (месяца) периода — столбцы не обрезаются по краям.
    private func xDomain(_ report: AnalyticsReport) -> ClosedRange<Date> {
        let calendar = Calendar.current
        switch report.granularity {
        case .day:
            let start = report.range.start.date()
            let end = report.range.end.adding(days: 1).date()
            return start...max(end, start.addingTimeInterval(1))
        case .month:
            let start = report.range.start.monthKey.firstDay.date()
            let end = calendar.date(byAdding: .month, value: 1, to: report.range.end.monthKey.firstDay.date()) ?? start
            return start...max(end, start.addingTimeInterval(1))
        }
    }
}
