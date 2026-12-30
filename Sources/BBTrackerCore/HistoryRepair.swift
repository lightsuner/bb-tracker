import Foundation

// Пропуски в истории: приложение не работало несколько дней или недель. Виджет 193 («Sales By Period») отдаёт
// продажи по дням за последние 30 дней и за прошлый месяц — по ним дописываются пропущенные дни и исправляются
// записанные не до конца (приложение закрыли днём и открыли через несколько дней).

/// Период виджета 193 (`time_period`). За годы сервер отдаёт только итоги месяцев (день строки — первое число).
public enum SalesHistoryPeriod: Int, Sendable {
    case lastMonth = 47
    case thisYear = 48
    case lastYear = 49
    case last30Days = 102

    /// Подпись фильтра, как её пишет само приложение MoMa.
    var caption: String {
        switch self {
        case .lastMonth: return "Last month"
        case .thisYear: return "This year"
        case .lastYear: return "Last year"
        case .last30Days: return "Last 30 Days"
        }
    }
}

/// Продажи Credit Card за один день в одной валюте.
public struct DailyCardSales: Equatable, Sendable {
    public var day: DayKey
    public var currency: String
    public var amount: Double
    public var transactions: Int

    public init(day: DayKey, currency: String, amount: Double, transactions: Int) {
        self.day = day
        self.currency = currency
        self.amount = amount
        self.transactions = transactions
    }
}

extension WidgetParsing {
    /// Строки виджета 193: только Credit Card, как и в виджете 53. `nil` — ответ не похож на этот виджет.
    public static func dailySales(from json: Any) -> [DailyCardSales]? {
        guard let data = (json as? [String: Any])?["data"] as? [Any], let rows = data.first as? [[String: Any]],
              rows.isEmpty || rows.contains(where: { $0["series_name"] != nil && $0["aggregation_value"] != nil }) else { return nil }
        var result: [String: DailyCardSales] = [:]
        for row in rows {
            guard let service = row["payment_service_translated"] as? String,
                  service.lowercased().trimmingCharacters(in: .whitespaces) == "credit card",
                  let day = (row["series_name"] as? String).flatMap({ DayKey(String($0.prefix(10))) }),
                  let amount = double(row["aggregation_value"]) else { continue }
            let currency = (row["currency_descr"] as? String)?.uppercased() ?? "EUR"
            let key = "\(day)|\(currency)"
            var sales = result[key] ?? DailyCardSales(day: day, currency: currency, amount: 0, transactions: 0)
            sales.amount += amount
            sales.transactions += max(int(row["vends"]) ?? 0, 0)
            result[key] = sales
        }
        return result.values.sorted { ($0.day, $0.currency) < ($1.day, $1.currency) }
    }
}

extension PointHistory {
    /// В прошлом месяце есть пропуски старше 30 дней — нужен ещё и запрос за прошлый месяц.
    func needsLastMonth(today: DayKey, calendar: Calendar = .current) -> Bool {
        let recent = today.adding(days: -29, calendar: calendar)
        var day = today.monthKey.previous.firstDay
        while day < recent, day.monthKey < today.monthKey {
            if days[day] == nil { return true }
            day = day.adding(days: 1, calendar: calendar)
        }
        return false
    }

    /// Дописать пропущенные дни и исправить неполные по продажам из виджета 193 (в евро). Сегодня не трогаем.
    ///
    /// - Записанный день меняется, только если чашек на сервере больше: день записали не до конца.
    ///   Выручку без этого не сверяем: у точки в кронах она отличается из-за курса.
    /// - День без продаж внутри загруженного отрезка — ноль: иначе средние для прогноза завышены.
    /// - Выручка с начала месяца — от итога месяца назад, день за днём.
    /// - Порог, коэффициент и % — дня, если он был записан, иначе месяца.
    mutating func repair(sales: [DayKey: PeriodSales], today: DayKey, calendar: Calendar = .current) {
        guard let first = sales.filter({ $0.key < today && $0.value.cups > 0 }).keys.min() else { return }
        for month in [today.monthKey.previous, today.monthKey] {
            guard let total = months[month] else { continue }
            var day = month == today.monthKey ? today : month.lastDay(calendar)
            var running = total.revenue
            while day >= first, day.monthKey == month {
                if day < today {
                    let loaded = sales[day] ?? PeriodSales(revenue: 0, cups: 0)
                    if days[day].map({ loaded.cups > $0.cups }) ?? true {
                        days[day] = DayRecord(revenue: loaded.revenue, cups: loaded.cups, monthRevenue: max(running, loaded.revenue),
                                              params: days[day]?.params ?? total.params)
                    }
                }
                running -= days[day]?.revenue ?? 0
                day = day.adding(days: -1, calendar: calendar)
            }
        }
    }
}
