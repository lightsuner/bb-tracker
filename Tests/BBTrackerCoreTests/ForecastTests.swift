import Foundation
import Testing
@testable import BBTrackerCore

@Suite("Прогноз на конец месяца")
struct ForecastTests {
    let params = ProfitParams(threshold: 10_000, coefficient: 0.5, sharePercent: 10)

    /// Выручка по дню недели: воскресенье 100, понедельник 200 … суббота 700.
    func weekdayDays(from: DayKey, to: DayKey) -> [DayKey: DayRecord] {
        var days: [DayKey: DayRecord] = [:]
        var day = from
        while day <= to {
            let weekday = utc.component(.weekday, from: day.date(utc))
            days[day] = DayRecord(revenue: Double(weekday * 100), cups: 10, monthRevenue: 0, params: params)
            day = day.adding(days: 1, calendar: utc)
        }
        return days
    }

    @Test("модель: среднее по дням недели за 8 недель, без сегодняшнего дня")
    func model() throws {
        let today = DayKey(year: 2026, month: 12, day: 17)
        var days = weekdayDays(from: DayKey(year: 2026, month: 9, day: 1), to: today.adding(days: -1, calendar: utc))
        days[today] = DayRecord(revenue: 5, cups: 1, monthRevenue: 0, params: params)   // неполный сегодня — не берём
        let model = try #require(ForecastModel.make(days: days, today: today, calendar: utc))
        #expect(model.weekdayRevenue == [100, 200, 300, 400, 500, 600, 700])
        #expect(model.daySpread == 0)
        #expect(model.sampleCount == ForecastModel.windowDays)

        // Мало истории — модели нет.
        #expect(ForecastModel.make(days: weekdayDays(from: DayKey(year: 2026, month: 12, day: 12),
                                                     to: DayKey(year: 2026, month: 12, day: 16)),
                                   today: today, calendar: utc) == nil)
    }

    @Test("модель: редкий день недели подтягивается к общему среднему")
    func sparseWeekday() throws {
        let today = DayKey(year: 2026, month: 12, day: 17)
        // 14 дней по 300 €, но один четверг — 600 €.
        var days: [DayKey: DayRecord] = [:]
        for offset in 1...14 {
            let day = today.adding(days: -offset, calendar: utc)
            days[day] = DayRecord(revenue: 300, cups: 10, monthRevenue: 0, params: params)
        }
        days[DayKey(year: 2026, month: 12, day: 10)] = DayRecord(revenue: 600, cups: 10, monthRevenue: 0, params: params)
        let model = try #require(ForecastModel.make(days: days, today: today, calendar: utc))
        let mean = (13 * 300 + 600) / 14.0
        // Четвергов два (300 и 600) из трёх нужных: третий — общее среднее.
        #expect(abs(model.weekdayRevenue[4] - (300 + 600 + mean) / 3) < 0.001)
        #expect(model.daySpread > 0)
    }

    @Test("прогноз с моделью: сегодняшний остаток плюс обычные оставшиеся дни, прибыль по формуле")
    func withModel() throws {
        let model = ForecastModel(weekdayRevenue: [100, 200, 300, 400, 500, 600, 700], daySpread: 0, sampleCount: 56)
        // 17 декабря 2026 — четверг (обычно 500 €), уже 200 €. С 18 по 31 декабря — две полные недели: 2 × 2 800 €.
        let forecast = try #require(Forecast.point(model: model, monthRevenue: 6_000, todayRevenue: 200, lastMonthRevenue: nil,
                                                   params: params, now: evening(2026, 12, 17), calendar: utc))
        #expect(forecast.revenue == 6_000 + 300 + 5_600)
        #expect(forecast.share == params.estimate(monthRevenue: 11_900).share)   // (11 900 − 10 000) × 0,5 × 10% = 95
        #expect(forecast.share == 95)
        // Разброс дней 0 — остаётся только сдвиг: 5% оставшейся выручки.
        #expect(abs(forecast.shareSpread - 0.05 * 5_900 * 0.5 * 0.1) < 0.0001)
        #expect(forecast.low < forecast.share && forecast.share < forecast.high)

        // Сегодня уже больше обычного — сегодня больше не ждём.
        let busy = try #require(Forecast.point(model: model, monthRevenue: 6_000, todayRevenue: 900, lastMonthRevenue: nil,
                                               params: params, now: evening(2026, 12, 17), calendar: utc))
        #expect(busy.revenue == 6_000 + 5_600)
    }

    @Test("последний день месяца: дальше дней нет")
    func lastDay() throws {
        let model = ForecastModel(weekdayRevenue: Array(repeating: 400, count: 7), daySpread: 50, sampleCount: 56)
        let forecast = try #require(Forecast.point(model: model, monthRevenue: 12_000, todayRevenue: 100, lastMonthRevenue: nil,
                                                   params: params, now: evening(2026, 12, 31), calendar: utc))
        #expect(forecast.revenue == 12_300)
        let closed = try #require(Forecast.point(model: model, monthRevenue: 12_000, todayRevenue: 450, lastMonthRevenue: nil,
                                                 params: params, now: evening(2026, 12, 31), calendar: utc))
        #expect(closed.revenue == 12_000)
        #expect(closed.shareSpread == 0)
    }

    @Test("без истории: средний день этого месяца, в первые дни — прошлого")
    func fallback() throws {
        // 17-е, за 16 прошедших дней 3 000 € (+200 € сегодня): обычный день 187,50 €, сегодня уже больше.
        let month = try #require(Forecast.point(model: nil, monthRevenue: 3_200, todayRevenue: 200, lastMonthRevenue: 9_000,
                                                params: params, now: evening(2026, 12, 17), calendar: utc))
        #expect(month.revenue == 3_200 + 14 * 187.5)

        // 2-е: прошлый месяц (ноябрь, 30 дней) — 300 € в день.
        let early = try #require(Forecast.point(model: nil, monthRevenue: 100, todayRevenue: 100, lastMonthRevenue: 9_000,
                                                params: params, now: evening(2026, 12, 2), calendar: utc))
        #expect(early.revenue == 100 + 200 + 29 * 300)
        #expect(early.shareSpread > 0)

        #expect(Forecast.point(model: nil, monthRevenue: 100, todayRevenue: 100, lastMonthRevenue: nil,
                               params: params, now: evening(2026, 12, 2), calendar: utc) == nil)
    }

    @Test("праздники Чехии и Словакии")
    func holidays() {
        #expect(HolidayCountry.easterSunday(year: 2025) == DayKey(year: 2025, month: 4, day: 20))
        #expect(HolidayCountry.easterSunday(year: 2026) == DayKey(year: 2026, month: 4, day: 5))
        #expect(HolidayCountry.easterSunday(year: 2027) == DayKey(year: 2027, month: 3, day: 28))

        func list(_ country: HolidayCountry, _ year: Int) -> [String] {
            var result: [String] = []
            var day = DayKey(year: year, month: 1, day: 1)
            while day.year == year {
                if country.isHoliday(day, calendar: utc) { result.append(String(format: "%02d-%02d", day.month, day.day)) }
                day = day.adding(days: 1, calendar: utc)
            }
            return result
        }
        #expect(list(.czechia, 2026) == ["01-01", "04-03", "04-06", "05-01", "05-08", "07-05", "07-06",
                                         "09-28", "10-28", "11-17", "12-24", "12-25", "12-26"])
        // 2026: 8 мая и 15 сентября — рабочие; 1 сентября и 17 ноября — рабочие насовсем.
        #expect(list(.slovakia, 2026) == ["01-01", "01-06", "04-03", "04-06", "05-01", "07-05", "08-29",
                                          "11-01", "12-24", "12-25", "12-26"])
        #expect(list(.slovakia, 2027).contains("05-08") && list(.slovakia, 2027).contains("09-15"))
        #expect(!list(.slovakia, 2027).contains("11-17") && !list(.slovakia, 2027).contains("09-01"))
        #expect(list(.slovakia, 2024).contains("11-17") && !list(.slovakia, 2024).contains("09-01"))

        #expect(HolidayCountry(currencies: ["CZK"]) == .czechia)
        #expect(HolidayCountry(currencies: ["EUR", "CZK"]) == .czechia)
        #expect(HolidayCountry(currencies: ["EUR"]) == .slovakia)
        #expect(HolidayCountry(currencies: []) == nil)
    }

    @Test("праздник в прогнозе: 10% обычного дня, а с историей — доля по прошедшим праздникам")
    func holidayForecast() throws {
        let model = ForecastModel(weekdayRevenue: [100, 200, 300, 400, 500, 600, 700], daySpread: 0, sampleCount: 56)
        // Каникулы с 21 декабря: 18–20 — обычные (600 + 700 + 100), 21–23 (пн–ср, 900 €) — 35%,
        // 24–26 (чт–сб, 1 800 €) — праздники, 10%, 27–31 (вс–чт, 1 500 €) — 17,5%.
        let forecast = try #require(Forecast.point(model: model, monthRevenue: 6_000, todayRevenue: 200, lastMonthRevenue: nil,
                                                   params: params, holidays: .slovakia, now: evening(2026, 12, 17), calendar: utc))
        let breakDays: Double = 0.35 * 900 + 0.1 * 1_800 + 0.175 * 1_500
        #expect(near(forecast.revenue, 6_000 + 300 + 1_400 + breakDays, 0.001))

        // История за год: праздники продают 20% обычного дня — модель это выучивает, а средние дней недели праздники не портят.
        let today = DayKey(year: 2026, month: 12, day: 17)
        var days = weekdayDays(from: DayKey(year: 2025, month: 12, day: 1), to: today.adding(days: -1, calendar: utc))
        for (day, record) in days where HolidayCountry.czechia.isHoliday(day, calendar: utc) {
            days[day] = DayRecord(revenue: record.revenue * 0.2, cups: 1, monthRevenue: 0, params: params)
        }
        let learned = try #require(ForecastModel.make(days: days, today: today, holidays: .czechia, calendar: utc))
        #expect(learned.weekdayRevenue == [100, 200, 300, 400, 500, 600, 700])
        #expect(abs((learned.holidayFactor ?? 0) - 0.2) < 1e-9)
        #expect(abs(learned.expectedRevenue(on: DayKey(year: 2026, month: 12, day: 24), holidays: .czechia, calendar: utc) - 100) < 1e-9)
        // Без страны праздники — обычные дни.
        #expect(ForecastModel.make(days: days, today: today, calendar: utc)?.holidayFactor == nil)
    }

    @Test("праздник в выходной долю праздника не меняет")
    func weekendHoliday() throws {
        // 1 ноября 2026 (праздник в Словакии) — воскресенье: выручка обычная для воскресенья.
        let today = DayKey(year: 2026, month: 12, day: 17)
        let days = weekdayDays(from: DayKey(year: 2026, month: 10, day: 20), to: today.adding(days: -1, calendar: utc))
        let model = try #require(ForecastModel.make(days: days, today: today, holidays: .slovakia, calendar: utc))
        #expect(model.holidayFactor == nil)
    }

    @Test("праздник без истории: средний день считается без праздников")
    func holidayFallback() throws {
        // 2 января 2027, Словакия: в декабре 2026 — 20 обычных дней, 21–23 — по 35%, 24–26 — по 10%, 27–31 — по 17,5%.
        let usualDays: Double = 20 + 1.05 + 0.3 + 0.875
        let average: Double = 9_300 / usualDays
        let forecast = try #require(Forecast.point(model: nil, monthRevenue: 100, todayRevenue: 100, lastMonthRevenue: 9_300,
                                                   params: params, holidays: .slovakia, now: evening(2027, 1, 2), calendar: utc))
        // Сегодня (2-е) — обычный день, дальше 29 дней, из них 6 января — праздник.
        let left: Double = 29 - 0.9
        #expect(near(forecast.revenue, average + average * left, 0.001))
    }

    @Test("рождественские каникулы: с понедельника недели Рождества по 1 января")
    func winterBreak() {
        func isBreak(_ y: Int, _ m: Int, _ d: Int) -> Bool { HolidayCountry.isWinterBreak(DayKey(year: y, month: m, day: d), calendar: utc) }
        #expect(!isBreak(2026, 12, 20) && isBreak(2026, 12, 21) && isBreak(2026, 12, 31) && isBreak(2027, 1, 1) && !isBreak(2027, 1, 2))
        #expect(!isBreak(2025, 12, 21) && isBreak(2025, 12, 22))   // 24 декабря 2025 — среда
        #expect(!isBreak(2028, 12, 17) && isBreak(2028, 12, 18))   // 2028 — воскресенье
        #expect(!isBreak(2026, 11, 30) && !isBreak(2026, 7, 24))
    }

    @Test("темп: точки стали продавать вдвое меньше — прогноз снижается, каникулы от темпа не зависят")
    func pace() throws {
        let today = DayKey(year: 2026, month: 12, day: 17)
        var days = weekdayDays(from: DayKey(year: 2026, month: 10, day: 1), to: today.adding(days: -1, calendar: utc))
        let steady = try #require(ForecastModel.make(days: days, today: today, holidays: .slovakia, calendar: utc))
        #expect(abs((steady.pace ?? 0) - 1) < 1e-9)
        for offset in 1...10 {
            let day = today.adding(days: -offset, calendar: utc)
            days[day]?.revenue /= 2
        }
        let slow = try #require(ForecastModel.make(days: days, today: today, holidays: .slovakia, calendar: utc))
        let pace = try #require(slow.pace)
        #expect(pace > 0.5 && pace < 0.75)
        let friday = DayKey(year: 2026, month: 12, day: 18), monday = DayKey(year: 2026, month: 12, day: 21)
        let onFriday = slow.expectedRevenue(on: friday, holidays: .slovakia, calendar: utc)
        let onMonday = slow.expectedRevenue(on: monday, holidays: .slovakia, calendar: utc)
        #expect(near(onFriday, slow.weekdayRevenue[5] * pace, 1e-9))
        #expect(near(onMonday, slow.weekdayRevenue[1] * 0.35, 1e-9))
    }

    @Test("каникулы: свои дни поправляют ожидаемую долю, средние дней недели не портят")
    func learnedBreak() throws {
        let today = DayKey(year: 2026, month: 12, day: 23)
        var days = weekdayDays(from: DayKey(year: 2026, month: 10, day: 1), to: today.adding(days: -1, calendar: utc))
        // 21 и 22 декабря — 70% обычного дня, вдвое лучше ожидаемых 35%.
        for day in [21, 22] { days[DayKey(year: 2026, month: 12, day: day)]?.revenue *= 0.7 }
        let model = try #require(ForecastModel.make(days: days, today: today, holidays: .slovakia, calendar: utc))
        #expect(model.weekdayRevenue == [100, 200, 300, 400, 500, 600, 700])
        // Два дня по 2 и два «ожидаемых» по 1: (2 + 2 + 1 + 1) / 4.
        #expect(near(model.breakScale ?? 0, 1.5, 1e-9))
        // Без страны — обычные дни.
        #expect(ForecastModel.make(days: days, today: today, calendar: utc)?.breakScale == nil)
    }

    @Test("итог: прибыль складывается, разбросы — как независимые")
    func total() throws {
        let total = try #require(Forecast.total([
            ProfitForecast(revenue: 10_000, share: 100.004, shareSpread: 30),
            ProfitForecast(revenue: 12_000, share: -40, shareSpread: 40),
        ]))
        #expect(total.share == 60)
        #expect(total.shareSpread == 50)
        #expect(total.revenue == 22_000)
        #expect(total.low == ProfitFormula.cents(60 - 1.28 * 50))
        #expect(Forecast.total([]) == nil)
    }

    @Test("полоса: шкала растягивается до прогноза")
    func barLayout() {
        let layout = ThresholdBarLayout(revenue: 5_000, threshold: 10_000, forecastRevenue: 12_000)
        #expect(abs(layout.fill - 5_000 / 12_000) < 1e-9)
        #expect(abs(layout.marker - 10_000 / 12_000) < 1e-9)
        #expect(layout.forecast == 1)
        // Прогноз ниже порога: шкала прежняя.
        let below = ThresholdBarLayout(revenue: 5_000, threshold: 9_000, forecastRevenue: 7_200)
        #expect(below.marker == ThresholdBarLayout.maxMarker)
        #expect(abs((below.forecast ?? 0) - 0.72) < 1e-9)
        #expect(ThresholdBarLayout(revenue: 5_000, threshold: 9_000).forecast == nil)
    }

    @Test("тестовый режим: прогноз по каждой точке и итог, модели — из истории")
    @MainActor
    func dashboard() async throws {
        let store = PointStore.demo(count: 3)
        let now = try #require(Dashboard.Configuration.mockNow(day: 17))
        let history = HistoryStore.memory(MockHistory.make(points: store.points, now: now))
        let dashboard = Dashboard(store: store, isMock: true,
                                  configuration: .init(autoRefresh: false, mockMonthFraction: Dashboard.Configuration.mockMonthFraction(day: 17), mockNow: now),
                                  history: history)
        await dashboard.refresh(manual: false)
        #expect(dashboard.forecastModels.count == 3)
        let forecasts = store.points.compactMap { dashboard.forecast(for: $0) }
        #expect(forecasts.count == 3)
        let total = try #require(dashboard.totalForecast)
        #expect(total.share == ProfitFormula.cents(forecasts.reduce(0) { $0 + $1.share }))
        for (point, forecast) in zip(store.points, forecasts) {
            // Прогноз не меньше того, что уже есть: выручка за месяц только растёт.
            let current = try #require(dashboard.lastSnapshots[point.id]).estimate.share
            #expect(forecast.share >= current)
        }

        // Виджет без истории: те же модели из `WidgetSettings` — тот же прогноз.
        let widget = Dashboard(store: store, isMock: true,
                               configuration: .init(autoRefresh: false, mockMonthFraction: Dashboard.Configuration.mockMonthFraction(day: 17), mockNow: now),
                               forecastModels: dashboard.forecastModels)
        await widget.refresh(manual: false)
        #expect(widget.totalForecast == total)
        let summary = SharedSummary(dashboard: widget)
        #expect(summary.totalForecast == total)
        #expect(summary.points.allSatisfy { $0.forecast != nil })
    }

    @Test("настройки виджета и сводка: модели и прогноз переживают JSON, старые записи читаются")
    func coding() throws {
        let id = UUID()
        let settings = WidgetSettings(points: [], signInRoute: 1, language: .ru,
                                      forecastModels: [id: ForecastModel(weekdayRevenue: [1, 2, 3, 4, 5, 6, 7], daySpread: 3, sampleCount: 20)])
        let decoded = try JSONDecoder().decode(WidgetSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)

        let old = #"{"points":[],"signInRoute":1}"#
        #expect(try JSONDecoder().decode(WidgetSettings.self, from: Data(old.utf8)).forecastModels == nil)

        let summary = SharedSummary(total: 10, totalScale: MoneyScale(min: -100, max: 100), points: [], pointCount: 0,
                                    updatedAt: Date(timeIntervalSince1970: 0),
                                    totalForecast: ProfitForecast(revenue: 1, share: 2, shareSpread: 3))
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(summary)) as! [String: Any]
        #expect(try JSONDecoder().decode(SharedSummary.self, from: JSONSerialization.data(withJSONObject: json)) == summary)
        json.removeValue(forKey: "totalForecast")
        #expect(try JSONDecoder().decode(SharedSummary.self, from: JSONSerialization.data(withJSONObject: json)).totalForecast == nil)
    }
}

@Suite("Исход месяца по прогнозу")
struct ForecastOutlookTests {
    @Test("Плюс, вероятный минус, точный минус", arguments: [
        (100.0, 30.0, ProfitForecast.Outlook.profit),
        (0, 30, .profit),
        (10, 100, .profit),          // диапазон заходит в минус, но сам прогноз в плюсе
        (-10, 100, .likelyLoss),
        (-132, 9, .loss),
        (-5, 0, .loss),
    ])
    func outlook(share: Double, spread: Double, expected: ProfitForecast.Outlook) {
        #expect(ProfitForecast(revenue: 1_000, share: share, shareSpread: spread).outlook == expected)
    }
}
