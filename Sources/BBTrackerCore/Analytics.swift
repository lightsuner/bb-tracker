import Foundation

/// Период аналитики: готовые варианты и свой.
public enum AnalyticsPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case today, last7Days, last30Days, thisMonth, lastMonth, thisYear, allTime, custom

    public var id: String { rawValue }
}

/// Дни с `start` по `end` включительно.
public struct DayRange: Equatable, Sendable {
    public var start: DayKey
    public var end: DayKey

    public init(start: DayKey, end: DayKey) {
        self.start = min(start, end)
        self.end = max(start, end)
    }

    public func contains(_ day: DayKey) -> Bool { start <= day && day <= end }

    public func dayCount(_ calendar: Calendar = .current) -> Int { start.days(to: end, calendar: calendar) + 1 }

    /// Все дни по порядку.
    public func days(_ calendar: Calendar = .current) -> [DayKey] {
        var result: [DayKey] = []
        var day = start
        while day <= end {
            result.append(day)
            day = day.adding(days: 1, calendar: calendar)
        }
        return result
    }

    /// Куски по календарным месяцам: первый и последний могут быть неполными.
    public func monthSegments(_ calendar: Calendar = .current) -> [DayRange] {
        var result: [DayRange] = []
        var month = start.monthKey
        while month <= end.monthKey {
            result.append(DayRange(start: max(month.firstDay, start), end: min(month.lastDay(calendar), end)))
            month = month.next
        }
        return result
    }
}

/// Столбцы по дням (период до 62 дней) или по месяцам.
public enum AnalyticsGranularity: Sendable {
    case day, month
}

/// Итоги аналитики за период.
///
/// - **Прирост по дням** — сумма приростов вашей прибыли за день (выручка за день × коэффициент × ваш %).
/// - **По месяцам** — ваша прибыль за месяц по формуле (для этого месяца — на сейчас).
/// - **Накопленная прибыль** — ваша прибыль с начала периода по формуле: внутри месяца, который период
///   захватывает с первого числа, — прибыль с начала месяца (как в панели, с порогом: месяц начинается
///   с минуса); в месяце, который период захватывает не с начала, — сумма приростов (порог этого месяца
///   уже был учтён раньше). «Этот месяц» кончается вашей прибылью за месяц на сейчас, «этот год» — суммой месяцев.
public struct AnalyticsReport: Equatable, Sendable {
    public struct Bar: Equatable, Sendable, Identifiable {
        /// Первый день столбца (день или месяц).
        public var day: DayKey
        /// Ваша прибыль: прирост за день или прибыль за месяц.
        public var value: Double
        public var revenue: Double
        public var cups: Int
        /// Есть ли данные хотя бы по одной точке.
        public var hasData: Bool
        public var id: DayKey { day }
    }

    public struct CumulativePoint: Equatable, Sendable, Identifiable {
        public var day: DayKey
        public var value: Double
        public var id: DayKey { day }
    }

    public struct PointTotal: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        /// Ваша прибыль за период (как у накопленной прибыли).
        public var profit: Double
        /// Сумма приростов за период (без порога).
        public var gain: Double
        public var revenue: Double
        public var cups: Int
        /// Шкала цвета для суммы за период (`MoneyScale.point`, приведённая к длине периода).
        public var scale: MoneyScale
    }

    public var range: DayRange
    public var granularity: AnalyticsGranularity
    public var bars: [Bar]
    public var cumulative: [CumulativePoint]
    public var points: [PointTotal]
    /// Ваша прибыль за период по всем выбранным точкам.
    public var profit: Double
    /// Сумма приростов за период.
    public var gain: Double
    public var revenue: Double
    public var cups: Int
    /// Дней с данными (хотя бы по одной точке).
    public var daysWithData: Int
    /// Сколько месяцев в периоде (для шкал цвета): дней ÷ 30, не меньше одного дня.
    public var monthsFactor: Double

    /// Есть ли в периоде хоть какие-то данные (дни или месяц из MoMa).
    public var hasData: Bool
    /// Средний прирост за день с данными.
    public var averageDayGain: Double? { daysWithData > 0 ? ProfitFormula.cents(gain / Double(daysWithData)) : nil }
}

public enum Analytics {
    /// Столбец или точка графика, в чей день (месяц) попадает `date`; `nil` — для него ничего нет.
    public static func period(at date: Date, in days: [DayKey], granularity: AnalyticsGranularity,
                              calendar: Calendar = .current) -> DayKey? {
        let key = DayKey(date, calendar: calendar)
        return days.first { granularity == .day ? $0 == key : $0.monthKey == key.monthKey }
    }

    /// То же, но в пустом месте (день без данных, край графика) — ближайший по середине дня (месяца):
    /// когда по графику ведут пальцем, подсказка не пропадает.
    public static func nearest(to date: Date, in days: [DayKey], granularity: AnalyticsGranularity,
                               calendar: Calendar = .current) -> DayKey? {
        if let exact = period(at: date, in: days, granularity: granularity, calendar: calendar) { return exact }
        func distance(_ day: DayKey) -> TimeInterval {
            let start = granularity == .day ? day : day.monthKey.firstDay
            let end = granularity == .day ? day.adding(days: 1, calendar: calendar) : day.monthKey.next.firstDay
            let middle = (start.date(calendar).timeIntervalSince1970 + end.date(calendar).timeIntervalSince1970) / 2
            return abs(middle - date.timeIntervalSince1970)
        }
        return days.min { distance($0) < distance($1) }
    }

    /// До скольких дней столбцы по дням; дальше — по месяцам.
    public static let maxDailyBars = 62

    /// Дни периода. Конец — не позже сегодня; «всё время» — с первого дня в истории.
    public static func range(
        _ preset: AnalyticsPreset,
        today: DayKey,
        custom: DayRange? = nil,
        earliest: DayKey? = nil,
        calendar: Calendar = .current
    ) -> DayRange {
        switch preset {
        case .today: return DayRange(start: today, end: today)
        case .last7Days: return DayRange(start: today.adding(days: -6, calendar: calendar), end: today)
        case .last30Days: return DayRange(start: today.adding(days: -29, calendar: calendar), end: today)
        case .thisMonth: return DayRange(start: today.monthKey.firstDay, end: today)
        case .lastMonth:
            let month = today.monthKey.previous
            return DayRange(start: month.firstDay, end: month.lastDay(calendar))
        case .thisYear: return DayRange(start: DayKey(year: today.year, month: 1, day: 1), end: today)
        case .allTime: return DayRange(start: min(earliest ?? today, today), end: today)
        case .custom:
            let r = custom ?? DayRange(start: today, end: today)
            return DayRange(start: min(r.start, today), end: min(r.end, today))
        }
    }

    /// `pointIDs` — какие точки (по порядку для разбивки); `names` — текущие названия (у удалённых — из истории).
    public static func report(
        history: ProfitHistory,
        pointIDs: [UUID],
        names: [UUID: String] = [:],
        scales: [UUID: MoneyScale] = [:],
        range: DayRange,
        calendar: Calendar = .current
    ) -> AnalyticsReport {
        let days = range.days(calendar)
        let segments = range.monthSegments(calendar)
        let granularity: AnalyticsGranularity = days.count <= maxDailyBars ? .day : .month
        let monthsFactor = max(Double(days.count) / 30, 1.0 / 30)

        var cumulative = Array(repeating: 0.0, count: days.count)
        var dayBars = days.map { AnalyticsReport.Bar(day: $0, value: 0, revenue: 0, cups: 0, hasData: false) }
        var monthBars = segments.map { AnalyticsReport.Bar(day: $0.start, value: 0, revenue: 0, cups: 0, hasData: false) }
        var totals: [AnalyticsReport.PointTotal] = []
        var dataDays = Set<DayKey>()
        let index = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1, $0) })

        for id in pointIDs {
            let history = history.points[id] ?? PointHistory(name: names[id] ?? "")
            var total = AnalyticsReport.PointTotal(
                id: id, name: names[id] ?? history.name, profit: 0, gain: 0, revenue: 0, cups: 0,
                scale: scales[id].map { $0.scaled(by: monthsFactor) } ?? MoneyScale(min: 0, max: 0)
            )
            var carried = 0.0

            for (m, segment) in segments.enumerated() {
                let result = segmentValues(history, segment: segment, calendar: calendar)
                for (day, value) in zip(segment.days(calendar), result.values) {
                    if let i = index[day] { cumulative[i] += carried + value }
                }
                carried += result.profit
                total.profit += result.profit
                total.revenue += result.revenue
                total.cups += result.cups
                monthBars[m].value += result.profit
                monthBars[m].revenue += result.revenue
                monthBars[m].cups += result.cups
                monthBars[m].hasData = monthBars[m].hasData || result.hasData
            }

            for (i, day) in days.enumerated() {
                guard let record = history.days[day] else { continue }
                dayBars[i].value += record.gain.share
                dayBars[i].revenue += record.revenue
                dayBars[i].cups += record.cups
                dayBars[i].hasData = true
                total.gain += record.gain.share
                dataDays.insert(day)
            }
            total.profit = ProfitFormula.cents(total.profit)
            total.gain = ProfitFormula.cents(total.gain)
            total.revenue = ProfitFormula.cents(total.revenue)
            totals.append(total)
        }

        // Готовые суммы — до центов: хвост сложения (`805,4999…` вместо `805,50`) менял бы целые евро на экране.
        let round = { (bars: [AnalyticsReport.Bar]) in
            bars.map {
                var b = $0
                b.value = ProfitFormula.cents(b.value)
                b.revenue = ProfitFormula.cents(b.revenue)
                return b
            }
        }
        let cumulativePoints: [AnalyticsReport.CumulativePoint]
        switch granularity {
        case .day:
            cumulativePoints = zip(days, cumulative).map { .init(day: $0, value: ProfitFormula.cents($1)) }
        case .month:
            // Одна точка на конец каждого месяца.
            cumulativePoints = segments.compactMap { segment in
                index[segment.end].map { .init(day: segment.start, value: ProfitFormula.cents(cumulative[$0])) }
            }
        }
        return AnalyticsReport(
            range: range,
            granularity: granularity,
            bars: round(granularity == .day ? dayBars : monthBars),
            cumulative: cumulativePoints,
            points: totals,
            profit: ProfitFormula.cents(totals.reduce(0) { $0 + $1.profit }),
            gain: ProfitFormula.cents(totals.reduce(0) { $0 + $1.gain }),
            revenue: ProfitFormula.cents(totals.reduce(0) { $0 + $1.revenue }),
            cups: totals.reduce(0) { $0 + $1.cups },
            daysWithData: dataDays.count,
            monthsFactor: monthsFactor,
            hasData: !dataDays.isEmpty || monthBars.contains(where: \.hasData)
        )
    }

    /// Вклад одной точки в кусок периода внутри одного месяца.
    /// `values[i]` — ваша прибыль с начала куска на конец i-го дня; `profit` — за весь кусок.
    struct SegmentResult {
        var values: [Double]
        var profit: Double
        var revenue: Double
        var cups: Int
        var hasData: Bool
    }

    static func segmentValues(_ history: PointHistory, segment: DayRange, calendar: Calendar) -> SegmentResult {
        let month = segment.start.monthKey
        let days = segment.days(calendar)
        let monthRecord = history.months[month]
        let monthDays = history.days.filter { $0.key.monthKey == month }
        let inSegment = days.compactMap { history.days[$0] }
        let dayRevenue = inSegment.reduce(0) { $0 + $1.revenue }
        let dayCups = inSegment.reduce(0) { $0 + $1.cups }
        guard monthRecord != nil || !monthDays.isEmpty else {
            return SegmentResult(values: days.map { _ in 0 }, profit: 0, revenue: 0, cups: 0, hasData: false)
        }

        guard segment.start.isFirstOfMonth else {
            // Месяц захвачен не с начала: сумма приростов (порог месяца уже учтён до начала периода).
            var running = 0.0
            let values = days.map { day -> Double in
                running += history.days[day]?.gain.share ?? 0
                return running
            }
            return SegmentResult(values: values, profit: values.last ?? 0, revenue: dayRevenue, cups: dayCups, hasData: !inSegment.isEmpty)
        }

        // С первого числа: прибыль с начала месяца по последнему записанному дню.
        // Кусок до конца месяца (или до последней записи этого месяца) с записью месяца — итог из неё:
        // запись месяца берёт выручку прямо из MoMa и не зависит от пропущенных дней.
        let lastRecorded = monthDays.keys.max()
        let coversMonth = segment.end >= month.lastDay(calendar) || lastRecorded.map { segment.end >= $0 } ?? true
        let params = monthDays.min { $0.key < $1.key }?.value.params ?? monthRecord?.params
        let start = monthDays.isEmpty ? 0 : -(params?.fixedCost ?? 0)
        var latest: Double = start
        var values = days.map { day -> Double in
            if let record = history.days[day] { latest = record.share }
            return latest
        }
        var revenue = dayRevenue
        var cups = dayCups
        if coversMonth, let monthRecord {
            values[values.count - 1] = monthRecord.share
            revenue = monthRecord.revenue
            cups = monthRecord.cups
        }
        return SegmentResult(values: values, profit: values.last ?? 0, revenue: revenue, cups: cups, hasData: true)
    }
}

extension MoneyScale {
    /// Та же шкала для другого срока: `factor` — сколько месяцев (1/30 — один день).
    public func scaled(by factor: Double) -> MoneyScale {
        MoneyScale(min: min * factor, max: max * factor)
    }
}
