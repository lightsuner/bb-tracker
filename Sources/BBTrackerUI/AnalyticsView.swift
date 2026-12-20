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
        VStack(alignment: .leading, spacing: 14) {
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
                    chartSection(L.Analytics.byPoint) { pointsChart(report) }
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
            HStack(spacing: 16) {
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
            }
        }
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
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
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
        return Chart(report.bars.filter(\.hasData)) { bar in
            BarMark(
                x: .value(daily ? L.Analytics.day : L.Analytics.month, bar.day.date(), unit: daily ? .day : .month),
                y: .value(L.Analytics.amount, bar.value)
            )
            .foregroundStyle(Money.color(bar.value, scale: scale))
        }
        .chartXScale(domain: xDomain(report))
        .chartYAxis { moneyAxis }
        .environment(\.locale, language.dateLocale)
        .frame(height: chartHeight)
    }

    private func cumulativeChart(_ report: AnalyticsReport) -> some View {
        let color = Money.color(report.cumulative.last?.value ?? 0, scale: monthScale.scaled(by: report.monthsFactor))
        let unit: Calendar.Component = report.granularity == .day ? .day : .month
        return Chart {
            RuleMark(y: .value(L.Analytics.amount, 0))
                .foregroundStyle(.secondary.opacity(0.5))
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
        }
        .chartXScale(domain: xDomain(report))
        .chartYAxis { moneyAxis }
        .environment(\.locale, language.dateLocale)
        .frame(height: chartHeight)
    }

    /// Столбцы по точкам и таблица под ними: суммы подписаны в таблице, а не у столбцов —
    /// на узком экране iPhone подписи у столбцов вылезают за край.
    private func pointsChart(_ report: AnalyticsReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart(report.points) { point in
                BarMark(
                    x: .value(L.Analytics.amount, point.profit),
                    y: .value(L.Analytics.point, point.name)
                )
                .foregroundStyle(Money.color(point.profit, scale: point.scale))
            }
            .chartXAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let amount = value.as(Double.self) { Text(Money.eur(amount)) }
                    }
                }
            }
            .frame(height: CGFloat(report.points.count) * 26 + 24)

            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 3) {
                GridRow {
                    Text(L.Analytics.point).gridColumnAlignment(.leading)
                    Text(L.Analytics.profit)
                    Text(L.Analytics.revenue)
                }
                .foregroundStyle(.secondary)
                ForEach(report.points) { point in
                    GridRow {
                        Text(point.name).lineLimit(1)
                        Text(Money.signedEurCents(point.profit))
                            .foregroundStyle(Money.color(point.profit, scale: point.scale))
                            .fontWeight(.semibold)
                        Text(Money.eur(point.revenue))
                    }
                }
            }
            .font(.caption.monospacedDigit())
        }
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
