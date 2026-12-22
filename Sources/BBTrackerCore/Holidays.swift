import Foundation

/// Государственные праздники — выходные дни (dny pracovního klidu / dni pracovného pokoja) Чехии и Словакии.
/// В праздники точки почти ничего не продают, поэтому прогноз ждёт в них малую долю обычного дня (`ForecastModel.holidayFactor`).
///
/// Страна точки — по валюте выручки в MoMa (`init(currencies:)`): кроны — Чехия, евро — Словакия.
///
/// Словакия (таблица Národná banka Slovenska): 1 сентября — рабочий день с 2024 года, 17 ноября — с ноября 2025-го
/// (консолидация бюджета); 8 мая и 15 сентября — рабочие дни только в 2026 году.
public enum HolidayCountry: String, Codable, Sendable, CaseIterable {
    case czechia = "CZ"
    case slovakia = "SK"

    /// По валютам выручки точки: есть кроны — Чехия, иначе евро — Словакия; другие — без праздников.
    public init?(currencies: [String]) {
        if currencies.contains("CZK") {
            self = .czechia
        } else if currencies.contains("EUR") {
            self = .slovakia
        } else {
            return nil
        }
    }

    public func isHoliday(_ day: DayKey, calendar: Calendar = .current) -> Bool {
        let easter = Self.easterSunday(year: day.year)
        if day == easter.adding(days: -2, calendar: calendar) || day == easter.adding(days: 1, calendar: calendar) {
            return true   // Великая пятница и Пасхальный понедельник — в обеих странах
        }
        let date = (day.month, day.day)
        switch self {
        case .czechia:
            switch date {
            case (1, 1), (5, 1), (5, 8), (7, 5), (7, 6), (9, 28), (10, 28), (11, 17), (12, 24), (12, 25), (12, 26):
                return true
            default:
                return false
            }
        case .slovakia:
            switch date {
            case (1, 1), (1, 6), (5, 1), (7, 5), (8, 29), (11, 1), (12, 24), (12, 25), (12, 26):
                return true
            case (5, 8), (9, 15):
                return day.year != 2026
            case (9, 1):
                return day.year < 2024
            case (11, 17):
                return day.year < 2025
            default:
                return false
            }
        }
    }

    /// Рождественские каникулы: с понедельника недели, где 24 декабря, по 1 января. Вузы и офисы пустеют
    /// раньше официальных праздников, и рабочие дни 27–31 декабря — тоже не обычные.
    public static func isWinterBreak(_ day: DayKey, calendar: Calendar = .current) -> Bool {
        if day.month == 1 { return day.day == 1 }
        guard day.month == 12 else { return false }
        let eve = DayKey(year: day.year, month: 12, day: 24)
        let sinceMonday = (calendar.component(.weekday, from: eve.date(calendar)) + 5) % 7
        return day >= eve.adding(days: -sinceMonday, calendar: calendar)
    }

    /// Пасхальное воскресенье по григорианскому календарю (алгоритм Мееуса — Джонса — Батчера).
    static func easterSunday(year: Int) -> DayKey {
        let a = year % 19, b = year / 100, c = year % 100
        let d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = (h + l - 7 * m + 114) % 31 + 1
        return DayKey(year: year, month: month, day: day)
    }
}
