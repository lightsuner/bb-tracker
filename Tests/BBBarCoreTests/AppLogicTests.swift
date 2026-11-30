import Foundation
import Testing
@testable import BBBarCore

/// Отдельные UserDefaults на тест, чтобы не трогать настройки приложения.
func makeDefaults() -> UserDefaults {
    let name = "bbbar.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@Suite("Точки и пароли")
@MainActor
struct PointStoreTests {
    @Test("Добавление, изменение, порядок, удаление сохраняются")
    func crud() throws {
        let defaults = makeDefaults()
        let store = PointStore(defaults: defaults, passwordStorage: .memory)
        let a = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let b = CoffeePoint(name: "B", username: "b", threshold: 9_500, sharePercent: 8)
        let c = CoffeePoint(name: "C", username: "c", sharePercent: 2)
        try store.upsert(a, password: "pa")
        try store.upsert(b, password: "pb")
        try store.upsert(c, password: nil)
        #expect(store.points.map(\.name) == ["A", "B", "C"])
        #expect(try store.password(for: a.id) == "pa")
        #expect(store.hasPassword(for: b.id))
        #expect(!store.hasPassword(for: c.id))

        var renamed = a
        renamed.name = "A2"
        try store.upsert(renamed, password: nil)
        #expect(try store.password(for: a.id) == "pa")  // пароль сохранился
        store.move(from: IndexSet(integer: 2), to: 0)
        #expect(store.points.map(\.name) == ["C", "A2", "B"])
        try store.delete(b.id)
        #expect(store.points.map(\.name) == ["C", "A2"])
        #expect(!store.hasPassword(for: b.id))

        let reloaded = PointStore(defaults: defaults, passwordStorage: .memory)
        #expect(reloaded.points.map(\.name) == ["C", "A2"])
        #expect(reloaded.points.first?.sharePercent == 2)
    }

    @Test("Перенос в конец списка")
    func moveToEnd() throws {
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        for name in ["A", "B", "C"] { try store.upsert(CoffeePoint(name: name, username: name, sharePercent: 1), password: nil) }
        store.move(from: IndexSet(integer: 0), to: 3)
        #expect(store.points.map(\.name) == ["B", "C", "A"])
    }

    @Test("Коэффициент: по умолчанию 0,52 и сохраняется")
    func coefficient() {
        let defaults = makeDefaults()
        let store = PointStore(defaults: defaults, passwordStorage: .memory)
        #expect(store.profitPerEuro == ProfitFormula.defaultProfitPerEuro)
        store.profitPerEuro = 0.6
        #expect(PointStore(defaults: defaults, passwordStorage: .memory).profitPerEuro == 0.6)
    }

    @Test("Пароли в Keychain: одна запись, читается один раз")
    func keychain() throws {
        let account = "tests-\(UUID().uuidString)"
        defer { try? KeychainStore.delete(account: account) }
        let defaults = makeDefaults()
        let point = CoffeePoint(name: "K", username: "k", sharePercent: 8)
        let store = PointStore(defaults: defaults, passwordStorage: .keychain(account: account))
        try store.upsert(point, password: "kc-secret")
        #expect(try KeychainStore.loadAll(account: account) == [point.id: "kc-secret"])
        #expect(KeychainStore.label(account: account) == KeychainStore.itemLabel)

        let reopened = PointStore(defaults: defaults, passwordStorage: .keychain(account: account))
        #expect(try reopened.password(for: point.id) == "kc-secret")
        try reopened.delete(point.id)
        #expect(try KeychainStore.loadAll(account: account) == [:])
    }

    @Test("Старое название записи Keychain заменяется на английское")
    func keychainLabelRefresh() throws {
        let account = "tests-\(UUID().uuidString)"
        defer { try? KeychainStore.delete(account: account) }
        let id = UUID()
        try KeychainStore.saveAll([id: "x"], account: account)
        // Подменяем название, как у старых версий.
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: KeychainStore.service, kSecAttrAccount as String: account]
        SecItemUpdate(query as CFDictionary, [kSecAttrLabel as String: "BBBar: пароли MoMa"] as CFDictionary)
        #expect(KeychainStore.label(account: account) == "BBBar: пароли MoMa")
        KeychainStore.refreshLabelIfNeeded([id: "x"], account: account)
        #expect(KeychainStore.label(account: account) == KeychainStore.itemLabel)
        #expect(try KeychainStore.loadAll(account: account) == [id: "x"])
    }
}

@Suite("Обновление данных")
@MainActor
struct DashboardTests {
    func make(_ server: StubServer, points: [(CoffeePoint, String?)]) throws -> Dashboard {
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        for (point, password) in points { try store.upsert(point, password: password) }
        return Dashboard(store: store, configuration: .init(
            baseURL: server.baseURL,
            session: server.session,
            ratesURL: server.baseURL.appendingPathComponent("ecb.xml"),
            autoRefresh: false
        ))
    }

    @Test("Обновление: снимки, итог, статус входа")
    func refresh() async throws {
        let server = StubServer(handler: momaHandler(revenueThisMonth: 12_000))
        let a = CoffeePoint(name: "A", username: "a", threshold: 10_600, sharePercent: 8)
        let b = CoffeePoint(name: "B", username: "b", threshold: 10_600, sharePercent: 2)
        let dashboard = try make(server, points: [(a, "pa"), (b, "pb")])
        await dashboard.refresh()

        #expect(dashboard.lastSnapshots.count == 2)
        #expect(dashboard.lastSnapshots[a.id]?.estimate.share == 58.24)   // (12 000 − 10 600) × 0,52 × 8%
        #expect(dashboard.lastSnapshots[b.id]?.estimate.share == 14.56)
        #expect(dashboard.totalShare == 72.8)
        #expect(dashboard.authStatus(for: a) == .ok)
        #expect(dashboard.ratesNote == nil)                              // всё в евро — курсы не нужны
        #expect(server.requests(to: "/ecb.xml").isEmpty)
        #expect(dashboard.lastRefresh != nil)
        #expect(!dashboard.isRefreshing)
    }

    @Test("Выручка в кронах: курсы ЕЦБ загружаются и пересчитываются")
    func ratesOnlyWhenNeeded() async throws {
        let base = momaHandler()
        let server = StubServer { request in
            if request.path == "/v1/dashboard/get-widget-data", (request.json["widgetTypeId"] as? Int) == 53 {
                return .json(["data": [[], [["time_period_value": 46, "currency_descr": "CZK", "s_1_name": "Credit Card", "s_1": 300_000, "t_1": 5_000]]]])
            }
            return base(request)
        }
        let point = CoffeePoint(name: "Hilltop", username: "b", threshold: 10_350, sharePercent: 2)
        let dashboard = try make(server, points: [(point, "p")])
        await dashboard.refresh()
        #expect(near(dashboard.lastSnapshots[point.id]?.thisMonth?.revenue ?? 0, 12_000))   // 300 000 CZK / 25
        #expect(dashboard.ratesNote == "Курс ЕЦБ на 2026-11-27")
        await dashboard.refresh()
        #expect(server.requests(to: "/ecb.xml").count == 1)                                  // кэш на час
    }

    @Test("Пауза во сне: после пробуждения обновляет устаревшие данные")
    func pauseAndResume() async throws {
        let server = StubServer(handler: momaHandler())
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        try store.upsert(point, password: "p")
        let dashboard = Dashboard(store: store, configuration: .init(
            refreshInterval: 0, baseURL: server.baseURL, session: server.session,
            ratesURL: server.baseURL.appendingPathComponent("ecb.xml"), autoRefresh: false))
        dashboard.pause()
        #expect(dashboard.isPaused)
        dashboard.resume()
        #expect(!dashboard.isPaused)
        for _ in 0..<50 where dashboard.lastRefresh == nil { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(dashboard.lastSnapshots[point.id] != nil)
    }

    @Test("Без пароля: серый статус и понятная ошибка, без запросов к MoMa")
    func noPassword() async throws {
        let server = StubServer(handler: momaHandler())
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let dashboard = try make(server, points: [(point, nil)])
        await dashboard.refresh()
        #expect(dashboard.authStatus(for: point) == .noCredentials)
        #expect(server.requests(to: "/v1/auth/signin").isEmpty)
        guard case .failed? = dashboard.states[point.id] else { Issue.record("ожидалась ошибка"); return }
    }

    @Test("Отказ во входе: автообновление не повторяет вход, ручное — повторяет")
    func rejectedSignIn() async throws {
        let server = StubServer(handler: momaHandler(signIn: { _ in .text("wrong", status: 401) }))
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let dashboard = try make(server, points: [(point, "bad")])
        await dashboard.refresh()
        let attempts = server.requests.filter { $0.path.hasSuffix("signin") }.count
        #expect(attempts == MoMaClient.signInRoutes.count)
        guard case .rejected? = dashboard.auth[point.id] else { Issue.record("ожидался отказ"); return }

        await dashboard.refresh(manual: false)
        #expect(server.requests.filter { $0.path.hasSuffix("signin") }.count == attempts)

        await dashboard.refresh(manual: true)
        #expect(server.requests.filter { $0.path.hasSuffix("signin") }.count == attempts * 2)
    }

    @Test("Ошибка обновления: остаётся последний удачный снимок")
    func keepsLastSnapshot() async throws {
        let server = StubServer(handler: momaHandler())
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let dashboard = try make(server, points: [(point, "p")])
        await dashboard.refresh()
        server.setHandler { request in
            request.path == "/v1/dashboard/get-widget-data" ? .text("down", status: 500) : momaHandler()(request)
        }
        await dashboard.refresh()
        #expect(dashboard.lastSnapshots[point.id] != nil)
        guard case .failed? = dashboard.states[point.id] else { Issue.record("ожидалась ошибка"); return }
        #expect(dashboard.authStatus(for: point) == .ok)
    }

    @Test("Смена коэффициента пересчитывает без запросов")
    func coefficientChange() async throws {
        let server = StubServer(handler: momaHandler(revenueThisMonth: 12_000))
        let point = CoffeePoint(name: "A", username: "a", threshold: 10_600, sharePercent: 8)
        let dashboard = try make(server, points: [(point, "p")])
        await dashboard.refresh()
        let before = server.requests.count
        dashboard.store.profitPerEuro = 0.6
        #expect(dashboard.lastSnapshots[point.id]?.estimate.share == 67.2)   // 1 400 × 0,6 × 8%
        #expect(server.requests.count == before)
    }

    @Test("Шкала итога из точек")
    func totalScale() throws {
        let server = StubServer(handler: momaHandler())
        let dashboard = try make(server, points: [
            (CoffeePoint(name: "A", username: "a", threshold: 10_600, sharePercent: 8), nil),
            (CoffeePoint(name: "C", username: "c", threshold: 10_350, sharePercent: 2), nil),
        ])
        #expect(near(dashboard.totalScale.min, -1_055))
        #expect(near(dashboard.totalScale.max, 2_000))
    }

    @Test("Тестовый режим: данные без сети")
    func mockMode() async {
        let server = StubServer(handler: momaHandler())
        let store = PointStore.demo(count: 2)
        let dashboard = Dashboard(store: store, isMock: true, configuration: .init(
            session: server.session, ratesURL: server.baseURL.appendingPathComponent("ecb.xml"), autoRefresh: false))
        await dashboard.refresh()
        #expect(dashboard.lastSnapshots.count == 2)
        #expect(server.requests(to: "/v1/auth/signin").isEmpty)
    }
}
