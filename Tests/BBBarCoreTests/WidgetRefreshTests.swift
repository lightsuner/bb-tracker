import Foundation
import Testing
@testable import BBBarCore

/// Виджет iPhone сам обновляет данные: общие отказы во входе, свежая сводка без сети,
/// частичный сбой не портит итог. Общие записи Keychain здесь подменены `UserDefaults`.
@Suite("Виджет обновляет данные сам", .serialized)
@MainActor
struct WidgetRefreshTests {
    func sharedRejections(_ defaults: UserDefaults) -> PointStore.RejectionStorage {
        .shared(SharedValue(defaults: defaults, key: "rejections"))
    }

    func configuration(_ server: StubServer, routes: SignInRouteMemory = .shared) -> Dashboard.Configuration {
        .init(baseURL: server.baseURL, session: server.session,
              ratesURL: server.baseURL.appendingPathComponent("ecb.xml"), autoRefresh: false, routes: routes)
    }

    func signIns(_ server: StubServer, username: String? = nil) -> [StubRequest] {
        server.requests.filter { request in
            request.path.hasSuffix("signin") && (username.map { name in request.json.values.contains { ($0 as? String) == name } } ?? true)
        }
    }

    /// Виджет: копия точек из `WidgetSettings`, пароли в памяти, отказы — в общем хранилище.
    func widgetStore(_ shared: UserDefaults, passwords: [UUID: String]) -> (WidgetSettings) -> PointStore {
        { settings in
            let store = PointStore.mirror(settings, defaults: makeDefaults(), passwordStorage: .memory,
                                          rejections: self.sharedRejections(shared))
            for point in settings.points {
                if let password = passwords[point.id] { try? store.upsert(point, password: password) }
            }
            return store
        }
    }

    @Test("Отказ, записанный приложением, виджет видит сразу и не входит")
    func appRejectionStopsWidget() async throws {
        let server = StubServer(handler: momaHandler())
        let shared = makeDefaults()
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let app = PointStore(defaults: makeDefaults(), passwordStorage: .memory, rejections: sharedRejections(shared))
        try app.upsert(point, password: "bad")

        let settings = WidgetSettings(points: [point], profitPerEuro: 0.52, signInRoute: nil)
        let summary = await WidgetRefresh.refresh(
            settings: settings, saved: nil,
            makeStore: { settings in
                let widget = self.widgetStore(shared, passwords: [point.id: "bad"])(settings)
                // Пароль у виджета уже есть; отказ приложение записывает после того, как виджет загрузил точки.
                app.setRejected(point.id, message: "MoMa не принял логин или пароль.")
                return widget
            },
            configuration: configuration(server))
        #expect(summary == nil)
        #expect(signIns(server).isEmpty)
        #expect(server.requests.isEmpty)
    }

    @Test("Отказ, полученный виджетом, приложение видит без перезапуска и не входит снова")
    func widgetRejectionStopsApp() async throws {
        let server = StubServer(handler: momaHandler(signIn: { _ in .text("wrong", status: 401) }))
        let shared = makeDefaults()
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let app = PointStore(defaults: makeDefaults(), passwordStorage: .memory, rejections: sharedRejections(shared))
        try app.upsert(point, password: "bad")
        let appDashboard = Dashboard(store: app, configuration: configuration(server))

        let settings = WidgetSettings(points: [point], profitPerEuro: 0.52, signInRoute: 0)
        let summary = await WidgetRefresh.refresh(
            settings: settings, saved: nil,
            makeStore: widgetStore(shared, passwords: [point.id: "bad"]),
            configuration: configuration(server, routes: SignInRouteMemory(defaults: makeDefaults())))
        #expect(summary == nil)
        let widgetAttempts = signIns(server).count
        #expect(widgetAttempts == 1)   // вариант входа известен: одна попытка

        await appDashboard.refresh(manual: false)
        #expect(signIns(server).count == widgetAttempts)
        #expect(app.rejectedSignIn[point.id] != nil)
    }

    @Test("Два виджета просят данные одновременно — вход в MoMa один")
    func concurrentRequestsShareOneRefresh() async throws {
        let server = StubServer(handler: momaHandler())
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let settings = WidgetSettings(points: [point], profitPerEuro: 0.52, signInRoute: 0)
        let make = widgetStore(makeDefaults(), passwords: [point.id: "p"])
        let config = configuration(server, routes: SignInRouteMemory(defaults: makeDefaults()))
        async let first = WidgetRefresh.refresh(settings: settings, saved: nil, makeStore: make, configuration: config)
        async let second = WidgetRefresh.refresh(settings: settings, saved: nil, makeStore: make, configuration: config)
        let results = await [first, second]
        #expect(results.allSatisfy { $0 != nil })
        #expect(signIns(server).count == 1)
    }

    @Test("Одна точка с отказом или без пароля — виджет не входит ни в одну")
    func blockedPointSkipsNetwork() async throws {
        let server = StubServer(handler: momaHandler())
        let shared = makeDefaults()
        let ok = CoffeePoint(name: "OK", username: "ok", sharePercent: 8)
        let noPassword = CoffeePoint(name: "N", username: "n", sharePercent: 8)
        let summary = await WidgetRefresh.refresh(
            settings: WidgetSettings(points: [ok, noPassword], profitPerEuro: 0.52, signInRoute: nil), saved: nil,
            makeStore: widgetStore(shared, passwords: [ok.id: "p"]),
            configuration: configuration(server))
        #expect(summary == nil)
        #expect(server.requests.isEmpty)
    }

    @Test("Сводка свежая — виджет в сеть не ходит")
    func freshSummarySkipsNetwork() async throws {
        let server = StubServer(handler: momaHandler())
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let now = Date()
        let saved = SharedSummary(total: 1, totalScale: MoneyScale(min: -1, max: 1), points: [], pointCount: 1,
                                  updatedAt: now.addingTimeInterval(-5 * 60))
        let summary = await WidgetRefresh.refresh(
            settings: WidgetSettings(points: [point], profitPerEuro: 0.52, signInRoute: nil), saved: saved,
            makeStore: widgetStore(makeDefaults(), passwords: [point.id: "p"]),
            configuration: configuration(server), now: now)
        #expect(summary == nil)
        #expect(server.requests.isEmpty)
    }

    @Test("Все точки обновились — новая сводка; вариант входа берётся у приложения")
    func refreshesAllPoints() async throws {
        let server = StubServer(handler: momaHandler(revenueThisMonth: 12_000))
        let a = CoffeePoint(name: "A", username: "a", threshold: 10_000, sharePercent: 10)
        let b = CoffeePoint(name: "B", username: "b", threshold: 10_000, sharePercent: 5)
        let routes = SignInRouteMemory(defaults: makeDefaults())
        let now = Date()
        let old = SharedSummary(total: 1, totalScale: MoneyScale(min: -1, max: 1), points: [], pointCount: 2,
                                updatedAt: now.addingTimeInterval(-3600))
        let summary = try #require(await WidgetRefresh.refresh(
            settings: WidgetSettings(points: [a, b], profitPerEuro: 0.5, signInRoute: 2), saved: old,
            makeStore: widgetStore(makeDefaults(), passwords: [a.id: "p", b.id: "q"]),
            configuration: configuration(server, routes: routes), now: now))
        #expect(summary.pointCount == 2)
        #expect(summary.points.map(\.name) == ["A", "B"])
        // (12 000 − 10 000) × 0,5 × (10% + 5%) = 150
        #expect(near(summary.total ?? 0, 150))
        #expect(routes.index(for: server.baseURL) == 2)
        #expect(signIns(server).allSatisfy { $0.json["email"] != nil })   // вариант 2 — поле email
    }

    @Test("Одна точка не обновилась — сводку не трогаем (частичный итог был бы неверным)")
    func partialFailureKeepsSaved() async throws {
        let server = StubServer(handler: momaHandler(signIn: { request in
            request.json.values.contains { ($0 as? String) == "down" } ? .text("busy", status: 503) : .json(["data": ["token": makeJWT()]])
        }))
        let ok = CoffeePoint(name: "OK", username: "ok", sharePercent: 8)
        let down = CoffeePoint(name: "Down", username: "down", sharePercent: 8)
        let summary = await WidgetRefresh.refresh(
            settings: WidgetSettings(points: [ok, down], profitPerEuro: 0.52, signInRoute: nil), saved: nil,
            makeStore: widgetStore(makeDefaults(), passwords: [ok.id: "p", down.id: "p"]),
            configuration: configuration(server))
        #expect(summary == nil)
    }

    @Test("Нет настроек от приложения — сеть не трогаем")
    func noSettings() async {
        let server = StubServer(handler: momaHandler())
        let summary = await WidgetRefresh.refresh(
            settings: nil, saved: nil, makeStore: widgetStore(makeDefaults(), passwords: [:]),
            configuration: configuration(server))
        #expect(summary == nil)
        #expect(server.requests.isEmpty)
    }

    @Test("Старые отказы из настроек приложения переносятся в общее хранилище")
    func legacyRejectionsMigrate() {
        let defaults = makeDefaults()
        let shared = makeDefaults()
        let id = UUID()
        defaults.set([id.uuidString: "Неверный пароль"], forKey: "rejectedSignIn.v1")
        let store = PointStore(defaults: defaults, passwordStorage: .memory, rejections: sharedRejections(shared))
        #expect(store.rejectedSignIn[id] == "Неверный пароль")
        #expect(defaults.object(forKey: "rejectedSignIn.v1") == nil)
        let other = PointStore(defaults: makeDefaults(), passwordStorage: .memory, rejections: sharedRejections(shared))
        #expect(other.rejectedSignIn[id] == "Неверный пароль")
    }

    @Test("Настройки для виджета: точки, коэффициент, вариант входа")
    func settingsFromStore() throws {
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        try store.upsert(point, password: "p")
        store.profitPerEuro = 0.6
        let routes = SignInRouteMemory(defaults: makeDefaults())
        let url = URL(string: "https://moma.example")!
        routes.set(1, for: url)
        let settings = WidgetSettings(store: store, baseURL: url, routes: routes)
        #expect(settings == WidgetSettings(points: [point], profitPerEuro: 0.6, signInRoute: 1))

        let mirror = PointStore.mirror(settings, defaults: makeDefaults(), passwordStorage: .memory,
                                       rejections: .defaults(makeDefaults()))
        #expect(mirror.points == [point])
        #expect(mirror.profitPerEuro == 0.6)
    }
}
