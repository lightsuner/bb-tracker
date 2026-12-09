import Foundation

/// Заголовок итога: «Ваша прибыль за» + месяц «Ноябрь 2026» (в интерфейсе месяц выделен плашкой).
/// Месяц — на языке интерфейса, с большой буквы, год полностью. Сумма под заголовком — на текущий
/// момент (выручка с 1-го числа минус полный месячный порог), поэтому месяц всегда текущий.
public enum ProfitTitle {
    /// «Ваша прибыль за» / «Your profit for».
    public static func prefix(_ language: AppLanguage = Localization.current) -> String {
        L.profitTitlePrefix(language)
    }

    /// Целиком, для подписей и доступности: «Ваша прибыль за Ноябрь 2026».
    public static func text(for date: Date = Date(), calendar: Calendar = .autoupdatingCurrent,
                            language: AppLanguage = Localization.current) -> String {
        "\(prefix(language)) \(month(of: date, calendar: calendar, language: language))"
    }

    /// «Ноябрь 2026» / «November 2026»: по-русски — именительный падеж (после «за» все месяцы
    /// мужского рода совпадают с ним).
    public static func month(of date: Date = Date(), calendar: Calendar = .autoupdatingCurrent,
                             language: AppLanguage = Localization.current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language.rawValue)
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "LLLL yyyy"
        let text = formatter.string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
