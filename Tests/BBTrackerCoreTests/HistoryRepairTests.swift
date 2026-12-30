import Foundation
import Testing
@testable import BBTrackerCore

@Suite("Пропуски в истории")
struct HistoryRepairTests {
    let point = CoffeePoint(name: "Riverside-1", username: "a", threshold: 10_000, sharePercent: 10, coefficient: 0.5)
    func december(_ day: Int) -> DayKey { DayKey(year: 2026, month: 12, day: day) }

    @Test("разбор виджета 193: только Credit Card, строки одного дня складываются")
    func parsing() throws {
        func row(_ day: String, _ service: String, _ amount: Any, _ vends: Int) -> [String: Any] {
            ["series_name": day, "payment_service_translated": service, "currency_descr": "CZK", "aggregation_value": amount, "vends": vends]
        }
        let json: [String: Any] = ["data": [[
            row("2026-12-01T00:00:00", "Credit Card", 39, 1), row("2026-12-01T00:00:00", "Credit Card", 78, 2),
            row("2026-12-01T00:00:00", "Prepaid Credit", 500, 9), row("2026-12-01T00:00:00", "Total", 617, 12),
            row("мусор", "Credit Card", 1, 1), row("2026-12-02T00:00:00", "Credit Card", "nan", 1),
        ]]]
        #expect(WidgetParsing.dailySales(from: json) == [DailyCardSales(day: december(1), currency: "CZK", amount: 117, transactions: 3)])
        #expect(WidgetParsing.dailySales(from: try fixture("get_dashboard_sales_table")) == nil)
        #expect(WidgetParsing.dailySales(from: ["data": [[[String: Any]]()]]) == [])
    }

    @Test("приложение не работало 10 дней: дни дописаны, неполный исправлен, целые не тронуты")
    func gap() throws {
        var history = ProfitHistory()
        var old = point
        old.sharePercent = 5
        // 9 декабря — целый день, 10-го закрыли днём: записано 50 € из 200 €.
        history.record(point: old, snapshot: try snapshot(old, today: 200, yesterday: 200, thisMonth: 1_800, lastMonth: 9_000), now: evening(2026, 12, 9), calendar: utc)
        history.record(point: old, snapshot: try snapshot(old, today: 50, yesterday: 200, thisMonth: 1_850, lastMonth: 9_000), now: evening(2026, 12, 10), calendar: utc)
        // Открыли 20-го: к вечеру 100 €, за месяц 4 000 €.
        history.record(point: point, snapshot: try snapshot(point, today: 100, yesterday: 200, thisMonth: 4_100, lastMonth: 9_000), now: evening(2026, 12, 20), calendar: utc)
        var h = try #require(history.points[point.id])
        let ninth = h.days[december(9)]
        #expect(h.days[december(15)] == nil)

        var sales: [DayKey: PeriodSales] = [:]
        for day in 1...20 where day != 13 { sales[december(day)] = PeriodSales(revenue: 200, cups: 200) }
        // Чашек в снимках `snapshot` меньше, чем здесь, только у неполного дня.
        for day in [9, 19] { sales[december(day)]?.cups = h.days[december(day)]?.cups ?? 0 }
        h.repair(sales: sales, today: december(20), calendar: utc)

        #expect(h.days[december(9)] == ninth)
        #expect(h.days[december(10)]?.revenue == 200)
        #expect(h.days[december(10)]?.params.sharePercent == 5)     // настройки того дня
        #expect(h.days[december(15)]?.revenue == 200)
        #expect(h.days[december(15)]?.params == ProfitParams(point))
        #expect(h.days[december(13)]?.revenue == 0)                 // продаж не было
        #expect(h.days[december(20)]?.revenue == 100)               // сегодня не трогаем
        // С начала месяца: 4 100 − 100 сегодня − 200 за 19-е = 3 800 на конец 18-го.
        #expect(h.days[december(18)]?.monthRevenue == 3_800)
        #expect(h.days[december(17)]?.monthRevenue == 3_600)
        #expect((1...19).allSatisfy { h.days[december($0)] != nil })

        let before = h
        h.repair(sales: sales, today: december(20), calendar: utc)
        #expect(h == before)
        h.repair(sales: [:], today: december(20), calendar: utc)
        #expect(h == before)
    }

    @Test("запрос за прошлый месяц — только если там есть пропуски старше 30 дней")
    func lastMonth() throws {
        var h = PointHistory(name: "Riverside-1")
        #expect(h.needsLastMonth(today: december(20), calendar: utc))
        #expect(h.needsLastMonth(today: DayKey(year: 2026, month: 12, day: 30), calendar: utc))
        let record = DayRecord(revenue: 1, cups: 1, monthRevenue: 1, params: ProfitParams(point))
        for day in 1...20 { h.days[DayKey(year: 2026, month: 11, day: day)] = record }
        #expect(!h.needsLastMonth(today: december(20), calendar: utc))
    }

    @Test("обновление само дописывает пропуски, один запрос в день; ошибка не мешает")
    @MainActor
    func dashboard() async throws {
        let base = momaHandler()
        let today = DayKey(Date())
        let days = (0...30).map { today.adding(days: -$0).description + "T00:00:00" }
        for status in [200, 500] {
            let server = StubServer { request in
                guard (request.json["widgetTypeId"] as? Int) == 193 else { return base(request) }
                return .json(["data": [days.map { ["series_name": $0, "payment_service_translated": "Credit Card", "currency_descr": "EUR",
                                                   "aggregation_value": 160, "vends": 64] }]], status: status)
            }
            let suite = "tests-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = PointStore(defaults: defaults, passwordStorage: .memory)
            try store.upsert(point, password: "p")
            let history = HistoryStore.memory()
            let dashboard = Dashboard(store: store, configuration: .init(
                baseURL: server.baseURL, session: server.session, ratesURL: server.baseURL.appendingPathComponent("ecb.xml"),
                autoRefresh: false, routes: SignInRouteMemory(defaults: defaults)), history: history)
            await dashboard.refresh(manual: false)
            let sent = server.requests.filter { $0.json["widgetTypeId"] as? Int == 193 }.count
            await dashboard.refresh(manual: true)
            #expect(sent >= 2 && sent <= 4)   // 30 дней, прошлый месяц, этот и прошлый год
            #expect(server.requests.filter { $0.json["widgetTypeId"] as? Int == 193 }.count == sent)
            #expect(server.requests(to: "/v1/auth/signin").count == 1)
            guard case .ok? = dashboard.states[point.id] else { Issue.record("точка не обновилась"); continue }
            #expect((history.history.points[point.id]?.days.count ?? 0 >= 30) == (status == 200))
            // Модель прогноза есть сразу, без недели ожидания.
            #expect((dashboard.forecastModels[point.id] != nil) == (status == 200))
        }
    }
}
