import Foundation

// Продажи по часам: из них прогноз узнаёт, какая доля дня обычно уже продана к этому часу (`DayCurve`).
// Источник — виджет 23 («Last 24 Hourly Sales/Vends»): последние 24 часа одним ответом, поэтому часы,
// пока Mac спал, тоже попадают, если перерыв меньше суток.

/// Строка виджета 23: продажи за один час в одной валюте.
public struct HourlySales: Equatable, Sendable {
    public var day: DayKey
    /// Час начала, 0…23.
    public var hour: Int
    public var currency: String
    /// Сумма в валюте точки. Виджет не делит её по способам оплаты, поэтому берём только доли дня, не саму выручку.
    public var amount: Double
    public var cups: Int

    public init(day: DayKey, hour: Int, currency: String, amount: Double, cups: Int) {
        self.day = day
        self.hour = hour
        self.currency = currency
        self.amount = amount
        self.cups = cups
    }
}

/// Закончившийся час точки, €.
public struct HourRecord: Equatable, Sendable {
    public var revenue: Double
    public var cups: Int

    public init(revenue: Double, cups: Int) {
        self.revenue = revenue
        self.cups = cups
    }
}

/// Часы одного дня: 24 места, `nil` — про этот час ничего не известно.
public struct DayHours: Equatable, Sendable {
    public private(set) var hours: [HourRecord?] = Array(repeating: nil, count: 24)

    public init() {}

    public subscript(hour: Int) -> HourRecord? {
        get { hours.indices.contains(hour) ? hours[hour] : nil }
        set { if hours.indices.contains(hour) { hours[hour] = newValue } }
    }

    /// Известны все 24 часа — по такому дню можно считать доли.
    public var isComplete: Bool { !hours.contains { $0 == nil } }
    public var revenue: Double { hours.reduce(0) { $0 + ($1?.revenue ?? 0) } }
}

extension WidgetParsing {
    /// Строки виджета 23. `nil` — ответ не похож на этот виджет.
    public static func hourlySales(from json: Any) -> [HourlySales]? {
        guard let data = (json as? [String: Any])?["data"] as? [Any],
              let rows = data.first as? [[String: Any]],
              rows.contains(where: { $0["date_hour"] != nil && $0["amount"] != nil }) else { return nil }
        return rows.compactMap { row in
            // «2026-12-23T14:00:00» — начало часа по местному времени, без пояса (проверено на живом сервере 23.12.2026).
            guard let text = row["date_hour"] as? String, text.count >= 13,
                  let day = DayKey(String(text.prefix(10))),
                  let hour = Int(text.dropFirst(11).prefix(2)), (0...23).contains(hour),
                  let amount = double(row["amount"]) else { return nil }
            return HourlySales(day: day, hour: hour, currency: (row["currency_descr"] as? String)?.uppercased() ?? "EUR",
                               amount: amount, cups: max(int(row["vends"]) ?? 0, 0))
        }
    }
}

extension PointHistory {
    /// Записать закончившиеся часы из ответа виджета 23. Час, который ещё идёт, не пишем:
    /// живой сервер его и не отдаёт (в 21:44 последняя строка — 20:00), но полагаться на это не будем.
    /// Первый час окна сервер мог отдать не целиком, поэтому уже записанное не уменьшаем.
    /// Часа нет в ответе — продаж в нём не было.
    /// `convert` — сумма в евро; `nil` (нет курса) — ничего не пишем.
    mutating func record(hourly sales: [HourlySales], now: Date, calendar: Calendar = .current,
                         convert: (Double, String) -> Double?) {
        var found: [DayKey: [Int: HourRecord]] = [:]
        for row in sales {
            guard let amount = row.amount == 0 ? 0 : convert(row.amount, row.currency) else { return }
            var record = found[row.day]?[row.hour] ?? HourRecord(revenue: 0, cups: 0)
            record.revenue += amount
            record.cups += row.cups
            found[row.day, default: [:]][row.hour] = record
        }
        guard !found.isEmpty else { return }
        for offset in 1...Self.hourlyWindow {
            let start = now.addingTimeInterval(-Double(offset) * 3600)
            let day = DayKey(start, calendar: calendar)
            let hour = calendar.component(.hour, from: start)
            let new = found[day]?[hour] ?? HourRecord(revenue: 0, cups: 0)
            let old = hours[day]?[hour] ?? HourRecord(revenue: 0, cups: 0)
            hours[day, default: DayHours()][hour] = HourRecord(revenue: max(new.revenue, old.revenue), cups: max(new.cups, old.cups))
        }
    }

    /// Сколько закончившихся часов заведомо есть в ответе из 24 строк, даже если последняя — час, который идёт.
    static let hourlyWindow = 23
}

/// Как точка обычно продаёт в течение рабочего дня: доля дневной выручки, проданная к началу каждого часа.
/// Только понедельник — пятница: в выходные точки почти не продают, и форма дня там другая.
public enum DayCurve {
    /// Меньше полных рабочих дней — доли случайны, прогноз считается по-старому.
    static let minDays = 10
    /// Сколько последних полных дней брать: столько рабочих дней в 8 неделях.
    static let maxDays = 40
    /// Доли дня меняются медленно, поэтому берём последние полные дни, даже если с тех пор часы долго
    /// не собирались (приложение не работало недели), но не старше этого.
    static let windowDays = 180

    /// 25 чисел: доля дня, проданная к 0:00, 1:00 … 24:00 (от 0 до 1). `nil` — мало данных.
    /// Праздники и рождественские каникулы не берём: это не обычные дни.
    static func make(hours: [DayKey: DayHours], today: DayKey, holidays: HolidayCountry?, calendar: Calendar) -> [Double]? {
        let start = today.adding(days: -windowDays, calendar: calendar)
        let days = hours.filter { day, hours in
            day >= start && day < today && hours.isComplete && hours.revenue > 0 && isWorkday(day, calendar: calendar)
                && !(holidays?.isHoliday(day, calendar: calendar) ?? false)
                && !(holidays != nil && HolidayCountry.isWinterBreak(day, calendar: calendar))
        }.sorted { $0.key < $1.key }.suffix(maxDays).map(\.value)
        let total = days.reduce(0) { $0 + $1.revenue }
        guard days.count >= minDays, total > 0 else { return nil }
        var curve = [0.0]
        for hour in 0..<24 {
            curve.append(curve[hour] + max(days.reduce(0) { $0 + ($1[hour]?.revenue ?? 0) }, 0) / total)
        }
        // Последнее — ровно 1: без погрешности сложения.
        curve[24] = 1
        return curve.map { min($0, 1) }
    }

    /// Доля дня, проданная к моменту `date`; внутри часа — равномерно.
    static func share(_ curve: [Double], at date: Date, calendar: Calendar) -> Double? {
        guard curve.count == 25 else { return nil }
        let time = calendar.dateComponents([.hour, .minute], from: date)
        guard let hour = time.hour, (0..<24).contains(hour) else { return nil }
        let part = Double(time.minute ?? 0) / 60
        return min(max(curve[hour] + (curve[hour + 1] - curve[hour]) * part, 0), 1)
    }

    static func isWorkday(_ day: DayKey, calendar: Calendar) -> Bool {
        (2...6).contains(calendar.component(.weekday, from: day.date(calendar)))
    }

    /// Насколько верим обычному дню, пока сегодняшних продаж мало: столько «дней» с обычной выручкой.
    /// Оценка: проверить можно будет, когда накопятся часы.
    static let priorWeight = 0.3

    /// Сколько ещё ждём сегодня: обычный остаток дня, поправленный тем, как день идёт на самом деле.
    ///
    ///     ход дня = (0,3 + продано ÷ обычный день) ÷ (0,3 + доля дня к этому часу)
    ///     остаток = обычный день × ход дня × (1 − доля дня к этому часу)
    ///
    /// Ночью доля 0 и продаж нет — ход дня 1, ждём обычный день. К вечеру остаток сходит к нулю.
    static func rest(expected: Double, sold: Double, share: Double) -> Double {
        guard expected > 0 else { return 0 }
        let level = (priorWeight + sold / expected) / (priorWeight + share)
        return expected * level * (1 - share)
    }
}
