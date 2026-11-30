import Foundation

/// Заголовок итога: «Ваша прибыль за» + месяц «Ноябрь 2026» (в интерфейсе месяц выделен плашкой).
/// Месяц — по-русски (как весь интерфейс), с большой буквы, год полностью. Сумма под заголовком — на текущий
/// момент (выручка с 1-го числа минус полный месячный порог), поэтому месяц всегда текущий.
public enum ProfitTitle {
    public static let prefix = "Ваша прибыль за"

    /// Целиком, для подписей и доступности: «Ваша прибыль за Ноябрь 2026».
    public static func text(for date: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> String {
        "\(prefix) \(month(of: date, calendar: calendar))"
    }

    /// «Ноябрь 2026»: месяц в именительном падеже (после «за» все месяцы мужского рода совпадают с ним).
    public static func month(of date: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "LLLL yyyy"
        let text = formatter.string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
