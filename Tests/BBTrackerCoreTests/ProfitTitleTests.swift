import Foundation
import Testing
@testable import BBTrackerCore

@Suite("Заголовок итога", .language(.ru))
struct ProfitTitleTests {
    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }

    func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test("Месяц по-русски с большой буквы, год полностью")
    func november() {
        #expect(ProfitTitle.text(for: date(2026, 11, 30), calendar: calendar) == "Ваша прибыль за Ноябрь 2026")
    }

    @Test("Все месяцы: именительный падеж, с большой буквы", arguments: zip(1...12, [
        "Январь", "Февраль", "Март", "Апрель", "Май", "Июнь",
        "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь",
    ]))
    func months(month: Int, name: String) {
        #expect(ProfitTitle.month(of: date(2027, month, 15), calendar: calendar) == "\(name) 2027")
    }

    @Test("По-английски: «Your profit for November 2026»")
    func english() {
        #expect(ProfitTitle.text(for: date(2026, 11, 30), calendar: calendar, language: .en) == "Your profit for November 2026")
        #expect(ProfitTitle.month(of: date(2027, 1, 15), calendar: calendar, language: .en) == "January 2027")
    }

    @Test("Смена месяца в полночь по местному времени")
    func midnight() {
        #expect(ProfitTitle.month(of: date(2026, 11, 30, hour: 23), calendar: calendar) == "Ноябрь 2026")
        #expect(ProfitTitle.month(of: date(2026, 12, 1, hour: 0), calendar: calendar) == "Декабрь 2026")
        #expect(ProfitTitle.month(of: date(2027, 1, 1, hour: 0), calendar: calendar) == "Январь 2027")
    }
}
