import Combine
import Foundation

// История по дням и месяцам: выручка, прибыль, ваша прибыль и прирост за день по каждой точке.
// Данные локальные, без логинов и паролей: база SQLite в Application Support (`HistoryStore`, `HistoryDatabase`).

/// День по календарю этого устройства: `2026-12-17`.
public struct DayKey: Hashable, Comparable, Sendable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// `2026-12-17`; другой вид — `nil`.
    public init?(_ string: String) {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var monthKey: MonthKey { MonthKey(year: year, month: month) }
    public var isFirstOfMonth: Bool { day == 1 }

    /// Начало дня.
    public func date(_ calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
    }

    public func adding(days: Int, calendar: Calendar = .current) -> DayKey {
        DayKey(calendar.date(byAdding: .day, value: days, to: date(calendar)) ?? date(calendar), calendar: calendar)
    }

    /// Дней от `self` до `other` (0 — тот же день).
    public func days(to other: DayKey, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: date(calendar), to: other.date(calendar)).day ?? 0
    }

    public static func < (a: DayKey, b: DayKey) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

}

/// Месяц: `2026-12`.
public struct MonthKey: Hashable, Comparable, Sendable, CustomStringConvertible {
    public var year: Int
    public var month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public init?(_ string: String) {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[1]) else { return nil }
        self.init(year: parts[0], month: parts[1])
    }

    public var description: String { String(format: "%04d-%02d", year, month) }
    public var firstDay: DayKey { DayKey(year: year, month: month, day: 1) }

    public func lastDay(_ calendar: Calendar = .current) -> DayKey {
        let days = calendar.range(of: .day, in: .month, for: firstDay.date(calendar))?.count ?? 28
        return DayKey(year: year, month: month, day: days)
    }

    public var next: MonthKey { month == 12 ? MonthKey(year: year + 1, month: 1) : MonthKey(year: year, month: month + 1) }
    public var previous: MonthKey { month == 1 ? MonthKey(year: year - 1, month: 12) : MonthKey(year: year, month: month - 1) }

    public static func < (a: MonthKey, b: MonthKey) -> Bool { (a.year, a.month) < (b.year, b.month) }
}

/// Настройки точки, по которым посчитана запись. Правка порога, % или коэффициента потом прошлое не меняет.
public struct ProfitParams: Equatable, Sendable {
    public var threshold: Double
    public var coefficient: Double
    public var sharePercent: Double

    public init(threshold: Double, coefficient: Double, sharePercent: Double) {
        self.threshold = threshold
        self.coefficient = coefficient
        self.sharePercent = sharePercent
    }

    public init(_ point: CoffeePoint) {
        self.init(threshold: point.threshold, coefficient: point.coefficient, sharePercent: point.sharePercent)
    }

    /// Ваша часть постоянных расходов за месяц (ваша прибыль при нулевой выручке, со знаком минус).
    public var fixedCost: Double {
        ProfitFormula.fixedCost(threshold: threshold, coefficient: coefficient, percent: sharePercent)
    }

    public func estimate(monthRevenue: Double) -> ProfitEstimate {
        ProfitEstimator.estimate(revenueThisMonth: monthRevenue, threshold: threshold, sharePercent: sharePercent, coefficient: coefficient)
    }

    public func dayGain(revenue: Double) -> ProfitGain {
        ProfitFormula.dayGain(revenue: revenue, coefficient: coefficient, percent: sharePercent)
    }
}

/// Один день точки (по последнему обновлению за этот день).
public struct DayRecord: Equatable, Sendable {
    /// Выручка и чашки за день.
    public var revenue: Double
    public var cups: Int
    /// Выручка с начала месяца на конец дня.
    public var monthRevenue: Double
    /// Прибыль точки и ваша прибыль с начала месяца на конец дня (как в панели в тот день).
    public var pointProfit: Double
    public var share: Double
    /// Прирост за день: выручка за день × коэффициент (× ваш %).
    public var gain: ProfitGain
    public var params: ProfitParams

    public init(revenue: Double, cups: Int, monthRevenue: Double, params: ProfitParams) {
        let estimate = params.estimate(monthRevenue: monthRevenue)
        self.revenue = revenue
        self.cups = cups
        self.monthRevenue = monthRevenue
        self.pointProfit = estimate.pointProfit
        self.share = estimate.share
        self.gain = params.dayGain(revenue: revenue)
        self.params = params
    }

    /// Готовые значения (чтение из базы).
    init(revenue: Double, cups: Int, monthRevenue: Double, pointProfit: Double, share: Double, gain: ProfitGain, params: ProfitParams) {
        self.revenue = revenue
        self.cups = cups
        self.monthRevenue = monthRevenue
        self.pointProfit = pointProfit
        self.share = share
        self.gain = gain
        self.params = params
    }
}

/// Месяц точки: выручка за месяц из MoMa («этот месяц» — на сейчас, «прошлый месяц» — итог).
public struct MonthRecord: Equatable, Sendable {
    public var revenue: Double
    public var cups: Int
    public var pointProfit: Double
    public var share: Double
    /// Сумма приростов за месяц: выручка × коэффициент (× ваш %), без порога.
    public var gain: ProfitGain
    public var params: ProfitParams
    /// Месяц закончился и выручка взята из «прошлого месяца» MoMa.
    public var complete: Bool

    public init(revenue: Double, cups: Int, params: ProfitParams, complete: Bool) {
        let estimate = params.estimate(monthRevenue: revenue)
        self.revenue = revenue
        self.cups = cups
        self.pointProfit = estimate.pointProfit
        self.share = estimate.share
        self.gain = params.dayGain(revenue: revenue)
        self.params = params
        self.complete = complete
    }

    /// Готовые значения (чтение из базы).
    init(revenue: Double, cups: Int, pointProfit: Double, share: Double, gain: ProfitGain, params: ProfitParams, complete: Bool) {
        self.revenue = revenue
        self.cups = cups
        self.pointProfit = pointProfit
        self.share = share
        self.gain = gain
        self.params = params
        self.complete = complete
    }
}

/// История одной точки. Название хранится, чтобы удалённая точка осталась подписанной.
public struct PointHistory: Equatable, Sendable {
    public var name: String
    public var days: [DayKey: DayRecord] = [:]
    public var months: [MonthKey: MonthRecord] = [:]
    /// Закончившиеся часы по дням — для прогноза (`DayCurve`).
    public var hours: [DayKey: DayHours] = [:]
    /// Чашки за прошлые месяцы с сервера, до двух лет — для сезонов прогноза (`SeasonShares`). Отдельно от `months`:
    /// порога и % за те месяцы приложение не знает, и в аналитике их нет.
    public var monthCups: [MonthKey: Int] = [:]

    public init(name: String, days: [DayKey: DayRecord] = [:], months: [MonthKey: MonthRecord] = [:], hours: [DayKey: DayHours] = [:]) {
        self.name = name
        self.days = days
        self.months = months
        self.hours = hours
    }

    /// Самый ранний день с данными (у месяца — его первое число).
    public var earliest: DayKey? {
        [days.keys.min(), months.keys.min()?.firstDay].compactMap { $0 }.min()
    }
}

/// Вся история: точка (id) → дни и месяцы.
public struct ProfitHistory: Equatable, Sendable {
    public var points: [UUID: PointHistory] = [:]

    public init(points: [UUID: PointHistory] = [:]) {
        self.points = points
    }

    public var isEmpty: Bool { points.values.allSatisfy { $0.days.isEmpty && $0.months.isEmpty } }

    /// Самый ранний день с данными по всем точкам.
    public var earliest: DayKey? { points.values.compactMap(\.earliest).min() }

    /// Записать свежий снимок точки на `now`. Без новых запросов к MoMa, только из уже полученных периодов:
    /// - сегодня — выручка, чашки и прибыль с начала месяца на сейчас;
    /// - вчера — дописывается задним числом из «вчера» (итог дня, даже если вечером приложение не обновлялось);
    /// - этот месяц — на сейчас, прошлый месяц — итог из «прошлого месяца».
    ///
    /// Настройки (порог, коэффициент, %) — текущие для сегодня и этого месяца; у вчера и прошлого месяца
    /// остаются те, с которыми их записали раньше. Возвращает, изменилась ли история.
    @discardableResult
    public mutating func record(point: CoffeePoint, snapshot: PointSnapshot, now: Date, calendar: Calendar = .current) -> Bool {
        let before = points[point.id]
        var history = before ?? PointHistory(name: point.name)
        history.name = point.name
        let current = ProfitParams(point)
        let today = DayKey(now, calendar: calendar)
        let month = today.monthKey
        let thisMonth = snapshot.thisMonth

        if let sales = snapshot.today {
            history.days[today] = DayRecord(revenue: sales.revenue, cups: sales.cups,
                                            monthRevenue: thisMonth?.revenue ?? sales.revenue, params: current)
        }

        if let sales = snapshot.periods[.yesterday] {
            let yesterday = today.adding(days: -1, calendar: calendar)
            let existing = history.days[yesterday]
            let monthRevenue: Double?
            if yesterday.monthKey == month {
                // Вчера в этом месяце: месяц на конец вчера = этот месяц − сегодня.
                monthRevenue = thisMonth.map { max($0.revenue - (snapshot.today?.revenue ?? 0), 0) }
            } else {
                // Вчера — последний день прошлого месяца.
                monthRevenue = snapshot.periods[.lastMonth]?.revenue
            }
            if let monthRevenue = monthRevenue ?? existing?.monthRevenue {
                history.days[yesterday] = DayRecord(revenue: sales.revenue, cups: sales.cups,
                                                    monthRevenue: monthRevenue, params: existing?.params ?? current)
            }
        }

        if let thisMonth {
            history.months[month] = MonthRecord(revenue: thisMonth.revenue, cups: thisMonth.cups, params: current, complete: false)
        }

        if let last = snapshot.periods[.lastMonth] {
            let key = month.previous
            // Настройки прошлого месяца — из уже записанного месяца или его последнего дня.
            let lastDay = history.days.filter { $0.key.monthKey == key }.max { $0.key < $1.key }?.value
            let params = history.months[key]?.params ?? lastDay?.params ?? current
            history.months[key] = MonthRecord(revenue: last.revenue, cups: last.cups, params: params, complete: true)
        }

        guard history != before else { return false }
        points[point.id] = history
        return true
    }
}

/// Что поменялось в истории: только эти строки пишутся в базу.
struct HistoryChanges: Sendable {
    var names: [(UUID, String)] = []
    var days: [(UUID, DayKey, DayRecord)] = []
    var months: [(UUID, MonthKey, MonthRecord)] = []
    var hours: [(UUID, DayKey, Int, HourRecord)] = []
    var monthCups: [(UUID, MonthKey, Int)] = []

    var isEmpty: Bool { names.isEmpty && days.isEmpty && months.isEmpty && hours.isEmpty && monthCups.isEmpty }

    /// `self`, затем `newer` (строки `newer` пишутся позже и заменяют те же ключи).
    func merged(with newer: HistoryChanges) -> HistoryChanges {
        var result = self
        result.names += newer.names
        result.days += newer.days
        result.months += newer.months
        result.hours += newer.hours
        result.monthCups += newer.monthCups
        return result
    }

    init() {}

    init(from old: ProfitHistory, to new: ProfitHistory) {
        for (id, point) in new.points {
            let before = old.points[id]
            if before?.name != point.name { names.append((id, point.name)) }
            for (day, record) in point.days where before?.days[day] != record { days.append((id, day, record)) }
            for (month, record) in point.months where before?.months[month] != record { months.append((id, month, record)) }
            for (month, cups) in point.monthCups where before?.monthCups[month] != cups { monthCups.append((id, month, cups)) }
            for (day, record) in point.hours where before?.hours[day] != record {
                for hour in 0..<24 {
                    if let value = record[hour], before?.hours[day]?[hour] != value { hours.append((id, day, hour, value)) }
                }
            }
        }
    }
}

/// История в базе SQLite (Application Support): в памяти — вся (`history`), в базу пишутся только
/// изменившиеся дни и месяцы. В тестовых режимах и в виджете — только в памяти (`fileURL == nil`).
@MainActor
public final class HistoryStore: ObservableObject {
    @Published public private(set) var history: ProfitHistory
    public let fileURL: URL?
    private var database: HistoryDatabase?

    public init(fileURL: URL?) {
        self.fileURL = fileURL
        history = ProfitHistory()
        open()
    }

    /// Открыть базу и прочитать историю. Испорченная база откладывается в сторону, а не затирается
    /// (историю можно будет восстановить); при временной ошибке (на iPhone — до первой разблокировки
    /// после включения) файл не трогаем и пробуем снова при следующей записи.
    private func open() {
        guard let fileURL, database == nil else { return }
        do {
            let database = try HistoryDatabase(url: fileURL)
            history = try database.load()
            self.database = database
        } catch let error as HistoryDatabase.Failure where error.isCorrupt {
            HistoryDatabase.moveAside(fileURL)
            database = try? HistoryDatabase(url: fileURL)
        } catch {
            database = nil
        }
    }

    /// Только в памяти: тестовый режим, тесты.
    public static func memory(_ history: ProfitHistory = ProfitHistory()) -> HistoryStore {
        let store = HistoryStore(fileURL: nil)
        store.history = history
        return store
    }

    /// История для запуска приложения: в тестовом режиме — тестовая за 14 месяцев в памяти,
    /// с тестовым сервером — пустая в памяти, иначе — база (`defaultURL`). Вашу базу тестовые режимы не трогают.
    public static func forLaunch(store: PointStore, isMock: Bool, testServer: Bool, configuration: Dashboard.Configuration) -> HistoryStore {
        if isMock { return .memory(MockHistory.make(points: store.points, now: configuration.mockNow ?? Date())) }
        if testServer { return .memory() }
        return HistoryStore(fileURL: defaultURL)
    }

    /// `~/Library/Application Support/com.turretlabs.bbtracker/history.sqlite` (на iPhone — в контейнере приложения).
    public nonisolated static var defaultURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent(AppIdentity.id, isDirectory: true).appendingPathComponent("history.sqlite")
    }

    /// Записать свежие снимки (только из удачного обновления этого раза).
    public func record(_ items: [(CoffeePoint, PointSnapshot)], now: Date, calendar: Calendar = .current) {
        // База не открылась при запуске — пробуем снова (история из неё заменит ту, что была только в памяти).
        if database == nil { open() }
        var updated = history
        var changed = false
        for (point, snapshot) in items {
            changed = updated.record(point: point, snapshot: snapshot, now: now, calendar: calendar) || changed
        }
        guard changed else { return }
        save(updated)
    }

    /// Записать продажи по часам точки (виджет 23). `convert` — сумма в евро.
    public func record(hourly sales: [HourlySales], for point: CoffeePoint, now: Date, calendar: Calendar = .current,
                       convert: (Double, String) -> Double?) {
        if database == nil { open() }
        var updated = history
        updated.points[point.id, default: PointHistory(name: point.name)].record(hourly: sales, now: now, calendar: calendar, convert: convert)
        guard updated != history else { return }
        save(updated)
    }

    /// Дописать пропущенные и исправить неполные дни точки (виджет 193). `convert` — сумма в евро; нет курса — ничего не меняем.
    public func repair(_ sales: [DailyCardSales], for point: CoffeePoint, now: Date, calendar: Calendar = .current,
                       convert: (Double, String) -> Double?) {
        var days: [DayKey: PeriodSales] = [:]
        for row in sales {
            guard let revenue = row.amount == 0 ? 0 : convert(row.amount, row.currency) else { return }
            var day = days[row.day] ?? PeriodSales(revenue: 0, cups: 0)
            day.revenue += revenue
            day.cups += row.transactions
            days[row.day] = day
        }
        var updated = history
        updated.points[point.id]?.repair(sales: days, today: DayKey(now, calendar: calendar), calendar: calendar)
        guard updated != history else { return }
        save(updated)
    }

    /// Итоги прошлых месяцев точки (виджет 193 за год).
    public func record(monthTotals sales: [DailyCardSales], for point: CoffeePoint, now: Date, calendar: Calendar = .current) {
        var updated = history
        updated.points[point.id]?.record(monthTotals: sales, today: DayKey(now, calendar: calendar))
        guard updated != history else { return }
        save(updated)
    }

    private func save(_ updated: ProfitHistory) {
        let changes = HistoryChanges(from: history, to: updated)
        history = updated
        database?.write(changes)
    }

    /// Дождаться записи в базу (тесты).
    public func waitForWrites() {
        database?.waitForWrites()
    }
}
