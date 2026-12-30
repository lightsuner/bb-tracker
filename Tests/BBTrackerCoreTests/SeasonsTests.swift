import Foundation
import Testing
@testable import BBTrackerCore

@Suite("Сезоны: учебный год")
struct SeasonsTests {
    let shape = [0.2, 1.1, 1.1, 1.1, 1.0, 0.7, 0.2]   // воскресенье … суббота
    let truth = [1.0, 0.6, 0.45, 0.25, 0.5]
    func day(_ text: String) -> DayKey { DayKey(text)! }

    /// Доля дня в придуманной точке: сезоны `shares`, праздники и каникулы — как ждёт модель.
    func share(_ day: DayKey, _ shares: [Double]) -> Double {
        if HolidayCountry.slovakia.isHoliday(day, calendar: utc) { return ForecastModel.defaultHolidayFactor }
        if HolidayCountry.isWinterBreak(day, calendar: utc) { return ForecastModel.breakShare(day) }
        return shares[SchoolPhase.of(day, calendar: utc).rawValue]
    }
    func revenue(_ day: DayKey, _ shares: [Double]) -> Double {
        1_000 * shape[utc.component(.weekday, from: day.date(utc)) - 1] * share(day, shares)
    }
    func monthCups(from: MonthKey, to: MonthKey, _ shares: [Double], level: (Int) -> Double = { _ in 1 }) -> [MonthKey: Int] {
        var result: [MonthKey: Int] = [:]
        var month = from
        while month <= to {
            result[month] = Int((0..<month.lastDay(utc).day).reduce(0.0) {
                $0 + revenue(month.firstDay.adding(days: $1, calendar: utc), shares) * level(month.year)
            })
            month = month.lastDay(utc).adding(days: 1, calendar: utc).monthKey
        }
        return result
    }
    func days(before today: DayKey, _ shares: [Double]) -> [DayKey: DayRecord] {
        Dictionary(uniqueKeysWithValues: (1...56).map {
            let day = today.adding(days: -$0, calendar: utc)
            return (day, DayRecord(revenue: revenue(day, shares), cups: 1, monthRevenue: 0,
                                   params: ProfitParams(threshold: 10_000, coefficient: 0.5, sharePercent: 10)))
        })
    }

    @Test("календарь: границы семестров и сессий", arguments: [
        ("2026-09-20", SchoolPhase.enrolment), ("2026-09-21", .teaching), ("2025-09-15", .teaching),
        ("2026-12-13", .teaching), ("2026-12-14", .winterExams), ("2025-12-14", .teaching), ("2025-12-15", .winterExams),
        ("2027-01-04", .winterExams), ("2027-02-14", .winterExams), ("2027-02-15", .teaching), ("2026-02-16", .teaching),
        ("2026-05-17", .teaching), ("2026-05-18", .summerExams), ("2026-07-05", .summerExams), ("2026-07-06", .summer),
        ("2026-08-31", .summer), ("2026-09-01", .enrolment),
    ])
    func calendar(date: String, phase: SchoolPhase) {
        #expect(SchoolPhase.of(day(date), calendar: utc) == phase)
    }

    @Test("доли узнаются по месяцам, даже если точка за год просела")
    func learnsShares() throws {
        let cups = monthCups(from: MonthKey(year: 2025, month: 1), to: MonthKey(year: 2026, month: 11), truth) { $0 == 2025 ? 1 : 0.7 }
        let shares = try #require(SeasonShares.make(monthCups: cups, weekdays: shape, today: day("2026-12-10"), holidays: .slovakia, calendar: utc))
        #expect(shares[0] == 1)
        for (found, real) in zip(shares, truth) { #expect(abs(found - real) < 0.08) }
    }

    @Test("точка без сезонов, мало месяцев, первый неполный месяц")
    func neutral() throws {
        let flat = [Double](repeating: 1, count: 5)
        let cups = monthCups(from: MonthKey(year: 2025, month: 1), to: MonthKey(year: 2026, month: 11), flat)
        let shares = try #require(SeasonShares.make(monthCups: cups, weekdays: shape, today: day("2026-12-10"), holidays: .slovakia, calendar: utc))
        for share in shares { #expect(abs(share - 1) < 0.02) }

        let short = monthCups(from: MonthKey(year: 2026, month: 3), to: MonthKey(year: 2026, month: 11), truth)
        #expect(SeasonShares.make(monthCups: short, weekdays: shape, today: day("2026-12-10"), holidays: .slovakia, calendar: utc) == nil)
        #expect(SeasonShares.make(monthCups: cups, weekdays: [0, 0, 0, 0, 0, 0, 0], today: day("2026-12-10"), holidays: .slovakia, calendar: utc) == nil)
        #expect(SeasonShares.make(monthCups: [:], weekdays: shape, today: day("2026-12-10"), holidays: .slovakia, calendar: utc) == nil)

        var opened = monthCups(from: MonthKey(year: 2025, month: 10), to: MonthKey(year: 2026, month: 11), truth)
        let whole = SeasonShares.make(monthCups: opened, weekdays: shape, today: day("2026-12-10"), holidays: .slovakia, calendar: utc)
        opened[MonthKey(year: 2025, month: 10)] = 3   // открылась 31 октября
        #expect(SeasonShares.make(monthCups: opened, weekdays: shape, today: day("2026-12-10"), holidays: .slovakia, calendar: utc) == whole)
    }

    @Test("прогноз меняется сразу на границе сезона, а не через две недели")
    func boundary() throws {
        for (now, next) in [("2027-01-03", "2027-01-13"), ("2027-02-14", "2027-02-17"), ("2027-05-17", "2027-05-26")] {
            let today = day(now)
            let cups = monthCups(from: MonthKey(year: 2025, month: 1), to: today.monthKey.previous, truth)
            let past = days(before: today, truth)
            let season = try #require(ForecastModel.make(days: past, monthCups: cups, today: today, holidays: .slovakia, calendar: utc))
            let plain = try #require(ForecastModel.make(days: past, today: today, holidays: .slovakia, calendar: utc))
            let real = revenue(day(next), truth)
            let error = abs(season.expectedRevenue(on: day(next), holidays: .slovakia, calendar: utc) / real - 1)
            #expect(error < 0.12)
            #expect(error < abs(plain.expectedRevenue(on: day(next), holidays: .slovakia, calendar: utc) / real - 1) / 2)
        }
    }

    @Test("сессия не вычитается дважды: ни темп, ни средние её больше не видят")
    func noDoubleCount() throws {
        let today = day("2026-12-19")
        let cups = monthCups(from: MonthKey(year: 2025, month: 1), to: MonthKey(year: 2026, month: 11), truth)
        let model = try #require(ForecastModel.make(days: days(before: today, truth), monthCups: cups, today: today, holidays: .slovakia, calendar: utc))
        #expect(abs((model.pace ?? 0) - 1) < 0.05)
        #expect(abs(model.weekdayRevenue[2] / 1_100 - 1) < 0.05)
    }

    @Test("прогноз другого сезона — с более широким диапазоном; модель переживает JSON")
    func spread() throws {
        let params = ProfitParams(threshold: 10_000, coefficient: 0.5, sharePercent: 10)
        var model = ForecastModel(weekdayRevenue: [Double](repeating: 100, count: 7), daySpread: 0, sampleCount: 40, phaseShares: [1, 1, 1, 1, 1])
        let now = evening(2027, 2, 10)
        let wide = try #require(Forecast.point(model: model, monthRevenue: 1_000, todayRevenue: 100, lastMonthRevenue: nil, params: params, holidays: .slovakia, now: now, calendar: utc))
        #expect(try JSONDecoder().decode(ForecastModel.self, from: JSONEncoder().encode(model)) == model)
        model.phaseShares = nil
        let narrow = try #require(Forecast.point(model: model, monthRevenue: 1_000, todayRevenue: 100, lastMonthRevenue: nil, params: params, holidays: .slovakia, now: now, calendar: utc))
        #expect(wide.revenue == narrow.revenue)
        #expect(wide.shareSpread > narrow.shareSpread * 1.5)
    }

    @Test("какие годы просить и что хранить")
    func requests() {
        func row(_ date: String, _ cups: Int) -> DailyCardSales { DailyCardSales(day: day(date), currency: "EUR", amount: 1, transactions: cups) }
        var history = PointHistory(name: "Riverside-1")
        #expect(history.missingMonthTotals(today: day("2026-12-24")) == [.thisYear, .lastYear])
        #expect(history.missingMonthTotals(today: day("2027-01-02")) == [.lastYear])
        history.record(monthTotals: [row("2025-12-01", 5), row("2026-11-01", 7), row("2026-12-01", 9)], today: day("2026-12-24"))
        #expect(history.monthCups == [MonthKey(year: 2025, month: 12): 5, MonthKey(year: 2026, month: 11): 7])   // текущий месяц не закончен
        #expect(history.missingMonthTotals(today: day("2026-12-24")) == [])
        #expect(history.missingMonthTotals(today: day("2027-01-02")) == [.lastYear])
        history.record(monthTotals: [row("2026-12-01", 11)], today: day("2027-01-02"))
        #expect(history.missingMonthTotals(today: day("2027-02-02")) == [.thisYear])
    }

    @Test("итоги месяцев сохраняются в базу")
    func database() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("history.sqlite")
        let id = UUID()
        var history = ProfitHistory()
        history.points[id] = PointHistory(name: "Riverside-1")
        history.points[id]?.monthCups = [MonthKey(year: 2026, month: 11): 7]
        let database = try HistoryDatabase(url: url)
        database.write(HistoryChanges(from: ProfitHistory(), to: history))
        database.waitForWrites()
        #expect(try HistoryDatabase(url: url).load() == history)
    }
}
