import Foundation

/// Виджет 43: статус автоматов.
public struct MachineStatus: Equatable, Sendable {
    public var total: Int
    public var connected: Int
    public var silent1to24: Int
    public var silentOver24: Int

    public init(total: Int, connected: Int, silent1to24: Int, silentOver24: Int) {
        self.total = total
        self.connected = connected
        self.silent1to24 = silent1to24
        self.silentOver24 = silentOver24
    }
}

/// Периоды в виджете 53 (`time_period_value`).
public enum SalesPeriod: Int, CaseIterable, Sendable {
    case today = 41
    case yesterday = 42
    case thisWeek = 44
    case lastWeek = 45
    case thisMonth = 46
    case lastMonth = 47
}

public struct CardSales: Equatable, Sendable {
    /// Сумма Credit Card в валюте точки, с НДС.
    public var amount: Double
    public var transactions: Int

    public init(amount: Double, transactions: Int) {
        self.amount = amount
        self.transactions = transactions
    }
}

/// Виджет 53, только Credit Card. Строки бывают в нескольких валютах
/// (автоматы с разной валютой) — храним все группы.
public struct SalesSummary: Equatable, Sendable {
    /// Валюта (EUR, CZK…) → периоды.
    public var byCurrency: [String: [SalesPeriod: CardSales]]

    public init(byCurrency: [String: [SalesPeriod: CardSales]]) {
        self.byCurrency = byCurrency
    }

    public var currencies: [String] { byCurrency.keys.sorted() }

    public func transactions(_ period: SalesPeriod) -> Int {
        byCurrency.values.reduce(0) { $0 + ($1[period]?.transactions ?? 0) }
    }

    /// Сумма за период в евро по всем валютам. `nil`, если периода нет ни в одной валюте.
    public func totalEUR(_ period: SalesPeriod, convert: (Double, String) throws -> Double) rethrows -> Double? {
        var total: Double?
        for (currency, periods) in byCurrency {
            guard let amount = periods[period]?.amount else { continue }
            // Нулевые суммы не пересчитываем: курса для экзотической валюты может не быть.
            total = (total ?? 0) + (amount == 0 ? 0 : try convert(amount, currency))
        }
        return total
    }
}

public enum WidgetParsing {
    /// Больше не бывает ни чашек, ни евро, ни id: всё, что больше, — мусор от сервера.
    static let sanityLimit: Double = 1e12

    /// Целое из ответа сервера. NaN, бесконечность и огромные числа — `nil`, а не падение приложения.
    static func int(_ value: Any?) -> Int? {
        if let v = value as? Int { return v.magnitude <= UInt(sanityLimit) ? v : nil }
        if let v = value as? String, let i = Int(v.trimmingCharacters(in: .whitespaces)) {
            return i.magnitude <= UInt(sanityLimit) ? i : nil
        }
        guard let d = double(value) else { return nil }
        return Int(d.rounded(.towardZero))
    }

    /// Число из ответа сервера. NaN, бесконечность и огромные числа — `nil`.
    static func double(_ value: Any?) -> Double? {
        let d: Double?
        switch value {
        case let v as Double: d = v
        case let v as Int: d = Double(v)
        case let v as NSNumber: d = v.doubleValue
        case let v as String: d = Double(v.trimmingCharacters(in: .whitespaces))
        default: d = nil
        }
        guard let d, d.isFinite, abs(d) <= sanityLimit else { return nil }
        return d
    }

    public static func machineStatus(from json: Any) -> MachineStatus {
        let data = (json as? [String: Any])?["data"] as? [Any]
        let row = ((data?.first as? [Any])?.first as? [String: Any]) ?? [:]
        func value(_ key: String) -> Int { max(int(row[key]) ?? 0, 0) }
        return MachineStatus(
            total: value("ACTIVE_MACHINES"),
            connected: value("KEEP_ALIVE_LAST_HOUR"),
            silent1to24: value("NO_KEEP_ALIVE_LAST_HOUR"),
            silentOver24: value("NO_KEEP_ALIVE_LAST_24_HOURS")
        )
    }

    /// Слоты (сумма, транзакции, названия) в строке виджета 53.
    private static let slots = [
        ("s_1", "t_1", "s_1_name", "t_1_name"),
        ("s_2", "t_2", "s_2_name", "t_2_name"),
        ("s_2_1", "t_2_1", "s_2_1_name", "t_2_1_name"),
        ("s_3", "t_3", "s_3_name", "t_3_name"),
    ]

    static func creditCard(in row: [String: Any]) -> CardSales? {
        for (sales, tx, salesName, txName) in slots {
            let names = [row[txName], row[salesName]].compactMap { ($0 as? String)?.lowercased().trimmingCharacters(in: .whitespaces) }
            if names.contains("credit card") {
                return CardSales(amount: double(row[sales]) ?? 0, transactions: int(row[tx]) ?? 0)
            }
        }
        return nil
    }

    /// Строки группируются по валюте; в каждой берётся Credit Card за нужные периоды.
    public static func salesSummary(from json: Any) -> SalesSummary? {
        guard let data = (json as? [String: Any])?["data"] as? [Any], data.count > 1,
              let rows = data[1] as? [[String: Any]], !rows.isEmpty else { return nil }

        var byCurrency: [String: [SalesPeriod: CardSales]] = [:]
        for row in rows {
            guard let period = int(row["time_period_value"]).flatMap(SalesPeriod.init(rawValue:)),
                  let sales = creditCard(in: row) else { continue }
            let currency = (row["currency_descr"] as? String)?.uppercased() ?? "EUR"
            byCurrency[currency, default: [:]][period] = sales
        }
        return SalesSummary(byCurrency: byCurrency)
    }

    // MARK: - Раскладка дашборда (/v1/dashboard/widgets-layout)

    public struct WidgetLayout: Sendable {
        public var order: Int
        /// Уже закодированные в JSON массивы, чтобы тип был Sendable.
        public var filtersJSON: String?
        public var seriesPropertiesJSON: String?
        public var gridLinesJSON: String?
    }

    public static func layouts(from json: Any) -> [Int: WidgetLayout] {
        var result: [Int: WidgetLayout] = [:]

        func encode(_ value: Any?) -> String? {
            if let s = value as? String, !s.isEmpty, s != "[]" { return s }
            guard let array = value as? [Any], !array.isEmpty,
                  let data = try? JSONSerialization.data(withJSONObject: array) else { return nil }
            return String(data: data, encoding: .utf8)
        }

        // Вариант A: {"layout": [{widgetTypeId, widgetOrder, filters, ...}]}
        if let items = (json as? [String: Any])?["layout"] as? [[String: Any]] {
            for item in items {
                guard let type = int(item["widgetTypeId"] ?? item["data-gs-type"]), type > 0 else { continue }
                result[type] = WidgetLayout(
                    order: int(item["widgetOrder"]) ?? 0,
                    filtersJSON: encode(item["filters"]),
                    seriesPropertiesJSON: encode(item["seriesProperties"]),
                    gridLinesJSON: encode(item["gridLines"])
                )
            }
            return result
        }

        // Вариант B: [{"Table": [{"layout": "<JSON-строка>"}]}]
        for item in (json as? [[String: Any]]) ?? [] {
            for tableRow in (item["Table"] as? [[String: Any]]) ?? [] {
                guard let raw = tableRow["layout"] as? String,
                      let widgets = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [[String: Any]] else { continue }
                for (index, widget) in widgets.enumerated() {
                    guard let type = int(widget["data-gs-type"]), type > 0 else { continue }
                    result[type] = WidgetLayout(
                        order: index,
                        filtersJSON: encode(widget["data-gs-filters"]),
                        seriesPropertiesJSON: encode(widget["data-gs-display-properties"]),
                        gridLinesJSON: nil
                    )
                }
            }
        }
        return result
    }
}
