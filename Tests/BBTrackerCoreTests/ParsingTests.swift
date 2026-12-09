import Foundation
import Testing
@testable import BBTrackerCore

@Suite("Разбор виджетов MoMa")
struct WidgetParsingTests {
    @Test("Виджет 43 из APK")
    func machinesFixture() throws {
        let m = WidgetParsing.machineStatus(from: try fixture("get_dashboard_active_machines_boxes"))
        #expect(m.total > 0)
        #expect(m.connected <= m.total)
    }

    @Test("Виджет 43: пустой ответ → нули")
    func machinesEmpty() {
        #expect(WidgetParsing.machineStatus(from: [:]) == MachineStatus(total: 0, connected: 0, silent1to24: 0, silentOver24: 0))
    }

    @Test("Виджет 53 из APK: все валюты, Credit Card по периодам")
    func salesFixture() throws {
        let sales = try #require(WidgetParsing.salesSummary(from: try fixture("get_dashboard_sales_table")))
        #expect(sales.currencies.contains("EUR"))
        #expect(sales.currencies.contains("ILS"))
        #expect(near(sales.byCurrency["EUR"]?[.thisMonth]?.amount ?? -1, 354.78))
        #expect(near(sales.byCurrency["ILS"]?[.today]?.amount ?? -1, 52.45))
        #expect(sales.byCurrency["EUR"]?[.lastMonth]?.transactions == 1401)
    }

    @Test("Сумма по всем валютам через курс")
    func totalAcrossCurrencies() throws {
        let sales = try #require(WidgetParsing.salesSummary(from: try fixture("get_dashboard_sales_table")))
        let expected = sales.byCurrency.values.reduce(0) { $0 + ($1[.thisMonth]?.amount ?? 0) / 2 }
        #expect(near(sales.totalEUR(.thisMonth) { amount, _ in amount / 2 } ?? -1, expected))
    }

    @Test("Credit Card в любом слоте и по названию продажи или транзакции")
    func creditCardSlots() {
        let row: [String: Any] = ["s_2_1_name": "credit card ", "s_2_1": "10.5", "t_2_1": 3]
        #expect(WidgetParsing.creditCard(in: row) == CardSales(amount: 10.5, transactions: 3))
        #expect(WidgetParsing.creditCard(in: ["s_1_name": "Cash", "s_1": 5]) == nil)
    }

    @Test("Период 43 и неизвестные периоды пропускаются")
    func unknownPeriods() throws {
        let json: [String: Any] = ["data": [[], [
            ["time_period_value": 43, "currency_descr": "EUR", "s_1_name": "Credit Card", "s_1": 1, "t_1": 1],
            ["time_period_value": 46, "currency_descr": "EUR", "s_1_name": "Credit Card", "s_1": 2, "t_1": 1],
        ]]]
        let sales = try #require(WidgetParsing.salesSummary(from: json))
        #expect(sales.byCurrency["EUR"]?.keys.sorted { $0.rawValue < $1.rawValue } == [.thisMonth])
    }

    @Test("Без строк продаж → nil")
    func noRows() {
        #expect(WidgetParsing.salesSummary(from: ["data": [[]]]) == nil)
    }

    @Test("Раскладка: вариант A и вариант B")
    func layouts() {
        let a = WidgetParsing.layouts(from: ["layout": [["widgetTypeId": 53, "widgetOrder": 2, "filters": [["x": 1]]]]])
        #expect(a[53]?.order == 2)
        #expect(a[53]?.filtersJSON?.contains("\"x\"") == true)

        let inner = #"[{"data-gs-type":"43"},{"data-gs-type":"53","data-gs-filters":"[1]"}]"#
        let b = WidgetParsing.layouts(from: [["Table": [["layout": inner]]]])
        #expect(b[43]?.order == 0)
        #expect(b[53]?.order == 1)
        #expect(b[53]?.filtersJSON == "[1]")
    }
}

@Suite("Курсы ЕЦБ")
struct ExchangeRatesTests {
    let xml = """
    <gesmes:Envelope><Cube><Cube time='2026-11-27'>
    <Cube currency='USD' rate='1.0512'/><Cube currency='CZK' rate='24.310'/>
    </Cube></Cube></gesmes:Envelope>
    """

    @Test("Разбор XML и пересчёт")
    func parse() throws {
        let rates = try #require(ExchangeRates.parse(xml: xml))
        #expect(rates.date == "2026-11-27")
        #expect(near(rates.toEUR(24_310, currency: "CZK") ?? 0, 1_000))
        #expect(rates.toEUR(10, currency: "eur") == 10)
        #expect(rates.toEUR(10, currency: "XXX") == nil)
        #expect(ExchangeRates.parse(xml: "<html/>") == nil)
    }

    @Test("Сервис кэширует курсы на час")
    func cache() async throws {
        let xml = self.xml
        let server = StubServer { _ in .text(xml) }
        let service = ExchangeRateService(url: server.baseURL.appendingPathComponent("ecb.xml"), session: server.session)
        _ = try await service.latest()
        _ = try await service.latest()
        #expect(server.requests.count == 1)
    }

    @Test("Ошибка сервера → исключение и пауза 10 минут без повторов")
    func serverError() async {
        let server = StubServer { _ in .text("down", status: 503) }
        let service = ExchangeRateService(url: server.baseURL.appendingPathComponent("ecb.xml"), session: server.session)
        await #expect(throws: (any Error).self) { try await service.latest() }
        await #expect(throws: (any Error).self) { try await service.latest() }
        #expect(server.requests.count == 1)
    }
}

@Suite("Снимок точки")
struct PointSnapshotTests {
    let point = CoffeePoint(name: "Hilltop-1", username: "u", threshold: 10_350, sharePercent: 2)

    func data(_ byCurrency: [String: [SalesPeriod: CardSales]]) -> DashboardData {
        DashboardData(machines: MachineStatus(total: 10, connected: 9, silent1to24: 1, silentOver24: 0),
                      sales: SalesSummary(byCurrency: byCurrency), entityId: 1)
    }

    @Test("Кроны и евро складываются в евро, чашки суммируются")
    func mixedCurrencies() throws {
        let rates = ExchangeRates(date: "2026-11-27", perEuro: ["EUR": 1, "CZK": 25])
        let snapshot = try PointSnapshot.make(point: point, data: data([
            "CZK": [.thisMonth: CardSales(amount: 250_000, transactions: 4_000)],
            "EUR": [.thisMonth: CardSales(amount: 2_000, transactions: 700), .today: CardSales(amount: 100, transactions: 40)],
        ]), rates: rates, coefficient: 0.52)
        #expect(near(snapshot.thisMonth?.revenue ?? 0, 12_000))
        #expect(snapshot.thisMonth?.cups == 4_700)
        #expect(snapshot.today?.cups == 40)
        #expect(snapshot.estimate.pointProfit == 858)
        #expect(snapshot.estimate.share == 17.16)
        #expect(snapshot.currencies == ["CZK", "EUR"])
    }

    @Test("Нет курса для валюты → понятная ошибка")
    func missingRate() {
        #expect(throws: RatesError.missing(currency: "CZK", ratesLoaded: false)) {
            try PointSnapshot.make(point: point, data: data(["CZK": [.thisMonth: CardSales(amount: 1, transactions: 1)]]),
                                   rates: nil, coefficient: 0.52)
        }
        let eurOnly = ExchangeRates(date: "2026-11-27", perEuro: ["EUR": 1])
        #expect(throws: RatesError.missing(currency: "CZK", ratesLoaded: true)) {
            try PointSnapshot.make(point: point, data: data(["CZK": [.thisMonth: CardSales(amount: 1, transactions: 1)]]),
                                   rates: eurOnly, coefficient: 0.52)
        }
    }

    @Test("Нет данных за месяц → выручка 0, доля минус")
    func noMonth() throws {
        let snapshot = try PointSnapshot.make(point: point, data: data([:]), rates: nil, coefficient: 0.52)
        #expect(snapshot.thisMonth == nil)
        #expect(snapshot.estimate.revenue == 0)
        #expect(snapshot.estimate.share < 0)
    }
}

@Suite("Числа от сервера")
struct ServerNumberTests {
    @Test("Мусор вместо чисел — пропускается, а не роняет приложение", arguments: [
        "nan", "NaN", "inf", "-inf", "1e300", "-1e300", "9223372036854775807", "abc", "",
    ] as [String])
    func garbageStrings(_ text: String) {
        #expect(WidgetParsing.int(text) == nil)
        #expect(WidgetParsing.double(text) == nil)
    }

    @Test("Мусорные Double и огромные Int")
    func garbageNumbers() {
        for d in [Double.nan, .infinity, -.infinity, 1e300] {
            #expect(WidgetParsing.int(d) == nil)
            #expect(WidgetParsing.double(d) == nil)
            #expect(WidgetParsing.int(NSNumber(value: d)) == nil)
        }
        #expect(WidgetParsing.int(Int.max) == nil)
        #expect(WidgetParsing.int(Int.min) == nil)
        #expect(WidgetParsing.int("-9223372036854775808") == nil)
    }

    @Test("Обычные числа читаются как раньше")
    func normal() {
        #expect(WidgetParsing.int(42) == 42)
        #expect(WidgetParsing.int("42") == 42)
        #expect(WidgetParsing.int(" 7 ") == 7)
        #expect(WidgetParsing.int(41.9) == 41)
        #expect(WidgetParsing.int("12.5") == 12)
        #expect(WidgetParsing.double("10.5") == 10.5)
        #expect(WidgetParsing.double(NSNumber(value: 3)) == 3)
    }

    @Test("Строка продаж с мусором не роняет разбор и не даёт NaN")
    func garbageRow() throws {
        let json: [String: Any] = ["data": [[], [
            ["time_period_value": 46, "currency_descr": "EUR", "s_1_name": "Credit Card", "s_1": "nan", "t_1": "1e300"],
            ["time_period_value": 41, "currency_descr": "EUR", "s_1_name": "Credit Card", "s_1": "12.5", "t_1": Double.infinity],
        ]]]
        let sales = WidgetParsing.salesSummary(from: json)
        for period in SalesPeriod.allCases {
            if let amount = sales?.byCurrency["EUR"]?[period]?.amount { #expect(amount.isFinite) }
        }
        #expect(WidgetParsing.machineStatus(from: ["data": [[["ACTIVE_MACHINES": "inf"]]]]).total == 0)
        #expect(MoMaClient.jwtClaims("x.e30.y").isEmpty)   // {} — без падения
    }
}
