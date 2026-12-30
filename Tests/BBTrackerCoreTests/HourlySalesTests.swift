import Foundation
import SQLite3
import Testing
@testable import BBTrackerCore

@Suite("Продажи по часам и ход дня")
struct HourlySalesTests {
    let params = ProfitParams(threshold: 10_000, coefficient: 0.5, sharePercent: 10)

    func at(_ day: DayKey, _ hour: Int, _ minute: Int = 0) -> Date {
        day.date(utc).addingTimeInterval(Double(hour * 3600 + minute * 60))
    }

    /// Полный день: 60 € поровну с 8 до 12, 40 € поровну с 12 до 20.
    func typicalDay(scale: Double = 1) -> DayHours {
        var hours = DayHours()
        for hour in 0..<24 {
            let revenue = (8..<12).contains(hour) ? 15 : (12..<20).contains(hour) ? 5 : 0.0
            hours[hour] = HourRecord(revenue: revenue * scale, cups: 1)
        }
        return hours
    }

    /// Ответ виджета 23 как в APK: 24 строки, последняя — час, который идёт.
    func rows(until now: Date, currency: String = "EUR", amount: (Int) -> Double) -> [HourlySales] {
        (0..<24).map { offset in
            let start = now.addingTimeInterval(-Double(offset) * 3600)
            let hour = utc.component(.hour, from: start)
            return HourlySales(day: DayKey(start, calendar: utc), hour: hour, currency: currency, amount: amount(hour), cups: 2)
        }
    }

    /// Сколько часов записано.
    func count(_ history: PointHistory) -> Int {
        history.hours.values.flatMap { day in day.hours.filter { $0 != nil } }.count
    }

    @Test("разбор виджета 23: день, час, валюта; чужой ответ и мусор")
    func parsing() throws {
        let json: [String: Any] = ["data": [[
            ["amount": 13.01, "vends": 5, "currency_descr": "eur", "currency_id": 1, "date_hour": "2021-08-10T13:00:00.000", "order_by": 0],
            ["amount": 0, "vends": 0, "currency_descr": "CZK", "currency_id": 3, "date_hour": "2021-08-10T00:00:00.000", "order_by": 0],
            ["amount": 1, "vends": 1, "currency_descr": "EUR", "date_hour": "2021-08-10T25:00:00.000"],
            ["amount": "nan", "vends": 1, "currency_descr": "EUR", "date_hour": "2021-08-10T14:00:00.000"],
        ]]]
        let day = DayKey(year: 2021, month: 8, day: 10)
        #expect(WidgetParsing.hourlySales(from: json) == [
            HourlySales(day: day, hour: 13, currency: "EUR", amount: 13.01, cups: 5),
            HourlySales(day: day, hour: 0, currency: "CZK", amount: 0, cups: 0),
        ])
        #expect(WidgetParsing.hourlySales(from: try fixture("get_dashboard_sales_table")) == nil)
        #expect(WidgetParsing.hourlySales(from: ["data": [[Any]()]]) == nil)
    }

    @Test("в историю идут только закончившиеся часы, записанное не уменьшается, пропуск — ноль")
    func recording() throws {
        let today = DayKey(year: 2026, month: 11, day: 18)
        let yesterday = today.adding(days: -1, calendar: utc)
        var history = PointHistory(name: "Riverside-1")
        let now = at(today, 14, 30)
        history.record(hourly: rows(until: now) { Double($0) }, now: now, calendar: utc) { amount, _ in amount }
        #expect(history.hours[today]?[13]?.revenue == 13)
        #expect(history.hours[today]?[14] == nil)            // ещё идёт
        #expect(history.hours[yesterday]?[15]?.revenue == 15) // 23 часа назад
        #expect(history.hours[yesterday]?[14] == nil)

        // Через три часа первый час окна пришёл не целиком, а одного часа в ответе нет.
        let later = at(today, 17, 5)
        let partial = rows(until: later) { $0 == 13 ? 1 : 100 }.filter { $0.hour != 15 }
        history.record(hourly: partial, now: later, calendar: utc) { amount, _ in amount }
        #expect(history.hours[today]?[13]?.revenue == 13)
        #expect(history.hours[today]?[15]?.revenue == 0)
        #expect(history.hours[today]?[16]?.revenue == 100)

        // Нет курса или пустой ответ — ничего не меняется.
        let before = history
        history.record(hourly: rows(until: at(today, 20), currency: "CZK") { _ in 5 }, now: at(today, 20), calendar: utc) { _, _ in nil }
        history.record(hourly: [], now: at(today, 20), calendar: utc) { amount, _ in amount }
        #expect(history == before)
    }

    @Test("доли дня: только полные обычные рабочие дни, мало дней — нет")
    func curve() throws {
        let today = DayKey(year: 2026, month: 11, day: 25)
        var hours: [DayKey: DayHours] = [:]
        for offset in 1...20 {
            let day = today.adding(days: -offset, calendar: utc)
            // Выходные продают ночью — в доли попасть не должны.
            var record = typicalDay(scale: Double(offset))
            if !DayCurve.isWorkday(day, calendar: utc) { record[2] = HourRecord(revenue: 9_999, cups: 1) }
            hours[day] = record
        }
        var broken = DayHours()
        broken[3] = HourRecord(revenue: 5_000, cups: 1)
        hours[today.adding(days: -1, calendar: utc)] = broken   // неполный день
        let curve = try #require(DayCurve.make(hours: hours, today: today, holidays: .slovakia, calendar: utc))
        #expect(curve.count == 25)
        #expect(curve[8] == 0)
        #expect(near(curve[12], 0.6, 1e-9))
        #expect(near(curve[16], 0.8, 1e-9))
        #expect(curve[24] == 1)
        #expect(near(DayCurve.share(curve, at: at(today, 10, 30), calendar: utc) ?? 0, 0.375, 1e-9))

        #expect(DayCurve.make(hours: hours.filter { $0.key > today.adding(days: -10, calendar: utc) }, today: today, holidays: nil, calendar: utc) == nil)
        // Каникулы не в счёт.
        let january = DayKey(year: 2027, month: 1, day: 2)
        let winter = Dictionary(uniqueKeysWithValues: (1...12).map { (january.adding(days: -$0, calendar: utc), typicalDay()) })
        #expect(DayCurve.make(hours: winter, today: january, holidays: .slovakia, calendar: utc) == nil)
    }

    @Test("доли дня не теряются, если часы не собирались несколько недель")
    func curveSurvivesGap() throws {
        let last = DayKey(year: 2026, month: 10, day: 30)
        let hours = Dictionary(uniqueKeysWithValues: (0..<20).map { (last.adding(days: -$0, calendar: utc), typicalDay()) })
        let later = last.adding(days: 100, calendar: utc)
        #expect(DayCurve.make(hours: hours, today: later, holidays: .slovakia, calendar: utc)?[12] == DayCurve.make(
            hours: hours, today: last.adding(days: 1, calendar: utc), holidays: .slovakia, calendar: utc)?[12])
        #expect(DayCurve.make(hours: hours, today: later, holidays: .slovakia, calendar: utc) != nil)
        #expect(DayCurve.make(hours: hours, today: last.adding(days: 220, calendar: utc), holidays: nil, calendar: utc) == nil)
    }

    @Test("остаток дня: как обычно — обычный, слабое утро — меньше, сильное — больше, к ночи — ноль")
    func rest() {
        #expect(near(DayCurve.rest(expected: 1_000, sold: 0, share: 0), 1_000, 1e-9))
        #expect(near(DayCurve.rest(expected: 1_000, sold: 600, share: 0.6), 400, 1e-9))
        let slow = DayCurve.rest(expected: 1_000, sold: 300, share: 0.6)
        let busy = DayCurve.rest(expected: 1_000, sold: 900, share: 0.6)
        #expect(slow > 200 && slow < 400)
        #expect(busy > 400 && busy < 600)
        // Продали больше обычного — всё равно ждём ещё.
        #expect(DayCurve.rest(expected: 1_000, sold: 1_200, share: 0.8) > 0)
        #expect(DayCurve.rest(expected: 1_000, sold: 700, share: 1) == 0)
        #expect(DayCurve.rest(expected: 0, sold: 50, share: 0.5) == 0)
    }

    @Test("прогноз движется днём; в праздник, выходной и со вчерашними продажами — по-старому")
    func forecast() throws {
        let curve = try #require(DayCurve.make(
            hours: Dictionary(uniqueKeysWithValues: (1...20).map { (DayKey(year: 2026, month: 11, day: 18).adding(days: -$0, calendar: utc), typicalDay()) }),
            today: DayKey(year: 2026, month: 11, day: 18), holidays: nil, calendar: utc))
        let model = ForecastModel(weekdayRevenue: Array(repeating: 1_000, count: 7), daySpread: 0, sampleCount: 56, dayCurve: curve)
        var plain = model
        plain.dayCurve = nil
        func revenue(_ model: ForecastModel, day: DayKey, hour: Int, sold: Double, asOf: Date? = nil, holidays: HolidayCountry? = nil) throws -> Double {
            try #require(Forecast.point(model: model, monthRevenue: 5_000 + sold, todayRevenue: sold, lastMonthRevenue: nil, params: params,
                                        holidays: holidays, now: at(day, hour), asOf: asOf, calendar: utc)).revenue
        }
        let wednesday = DayKey(year: 2026, month: 11, day: 18)
        let usual = try revenue(plain, day: wednesday, hour: 12, sold: 600)
        // День идёт как обычно — прогноз тот же, что без часов.
        #expect(near(try revenue(model, day: wednesday, hour: 12, sold: 600), usual, 0.001))
        // Слабое и сильное утро видны сразу, а без часов — нет.
        #expect(try revenue(plain, day: wednesday, hour: 12, sold: 300) == usual)
        #expect(try revenue(model, day: wednesday, hour: 12, sold: 300) < usual - 300)
        #expect(try revenue(model, day: wednesday, hour: 12, sold: 900) > usual + 300)

        // Нет сети с 12:00: в 18:00 прогноз тот же, а не хуже.
        #expect(try revenue(model, day: wednesday, hour: 18, sold: 600, asOf: at(wednesday, 12)) == revenue(model, day: wednesday, hour: 12, sold: 600))
        let tuesday = wednesday.adding(days: -1, calendar: utc)
        #expect(try revenue(model, day: wednesday, hour: 12, sold: 300, asOf: at(tuesday, 22)) == usual)
        // Суббота; 24 декабря.
        let saturday = DayKey(year: 2026, month: 11, day: 21), eve = DayKey(year: 2026, month: 12, day: 24)
        #expect(try revenue(model, day: saturday, hour: 12, sold: 300) == revenue(plain, day: saturday, hour: 12, sold: 300))
        #expect(try revenue(model, day: eve, hour: 12, sold: 30, holidays: .slovakia) == revenue(plain, day: eve, hour: 12, sold: 30, holidays: .slovakia))
        #expect(try JSONDecoder().decode(ForecastModel.self, from: JSONEncoder().encode(model)) == model)
    }

    @Test("база: часы переживают перезапуск, база версии 1 получает таблицу и сохраняет дни")
    @MainActor
    func database() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hours-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("history.sqlite")
        let point = CoffeePoint(name: "Riverside-1", username: "u", sharePercent: 10)
        let now = Date()
        do {
            let store = HistoryStore(fileURL: url)
            store.record([(point, try snapshot(point, today: 100, thisMonth: 900))], now: now, calendar: utc)
            store.waitForWrites()
        }
        // Как у версии 1: таблицы часов нет.
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, "DROP TABLE hours; PRAGMA user_version = 1;", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)

        let store = HistoryStore(fileURL: url)
        #expect(store.history.points[point.id]?.days.count == 1)
        store.record(hourly: rows(until: now) { Double($0) + 0.5 }, for: point, now: now, calendar: utc) { amount, _ in amount }
        store.waitForWrites()
        let saved = try #require(store.history.points[point.id])
        #expect(count(saved) == 23)
        let reopened = HistoryStore(fileURL: url)
        #expect(reopened.history == store.history)
    }

    @Test("сбор: один запрос на точку раз в три часа, ошибка виджета 23 обновлению не мешает")
    @MainActor
    func collecting() async throws {
        let base = momaHandler()
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd'T'HH:00:00.000"
        let stamps = (0..<24).map { format.string(from: Date().addingTimeInterval(-Double($0) * 3600)) }
        let hourly: @Sendable (Int) -> StubServer = { status in
            StubServer { request in
                guard (request.json["widgetTypeId"] as? Int) == 23 else { return base(request) }
                return .json(["data": [stamps.map { ["date_hour": $0, "currency_descr": "EUR", "amount": 7, "vends": 3] }]], status: status)
            }
        }
        for status in [200, 500] {
            let server = hourly(status)
            let suite = "tests-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = PointStore(defaults: defaults, passwordStorage: .memory)
            let point = CoffeePoint(name: "Riverside-1", username: "u", sharePercent: 10)
            try store.upsert(point, password: "p")
            let history = HistoryStore.memory()
            let dashboard = Dashboard(store: store, configuration: .init(
                baseURL: server.baseURL, session: server.session, ratesURL: server.baseURL.appendingPathComponent("ecb.xml"),
                autoRefresh: false, routes: SignInRouteMemory(defaults: defaults)), history: history)
            await dashboard.refresh(manual: false)
            let sent = server.requests.filter { $0.json["widgetTypeId"] as? Int == 23 }.count
            await dashboard.refresh(manual: true)
            #expect(sent >= 1)
            #expect(server.requests.filter { $0.json["widgetTypeId"] as? Int == 23 }.count == sent)
            #expect(server.requests(to: "/v1/auth/signin").count == 1)
            guard case .ok? = dashboard.states[point.id] else { Issue.record("точка не обновилась"); continue }
            let known = history.history.points[point.id].map { count($0) }
            #expect(known == (status == 200 ? 23 : 0))
        }
    }
}
