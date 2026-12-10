import Foundation
import Testing
@testable import BBTrackerCore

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

    @Test("Коэффициент у каждой точки: по умолчанию 0,56 и сохраняется")
    func coefficient() throws {
        let defaults = makeDefaults()
        let store = PointStore(defaults: defaults, passwordStorage: .memory)
        let a = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let b = CoffeePoint(name: "B", username: "b", sharePercent: 2, coefficient: 0.58)
        #expect(a.coefficient == 0.56)
        try store.upsert(a, password: nil)
        try store.upsert(b, password: nil)
        let reloaded = PointStore(defaults: defaults, passwordStorage: .memory)
        #expect(reloaded.points.map(\.coefficient) == [0.56, 0.58])
    }

    @Test("Точки старых версий без коэффициента получают 0,56, общий коэффициент не используется")
    func legacyPointsWithoutCoefficient() throws {
        let defaults = makeDefaults()
        let id = UUID()
        let legacy = #"[{"id":"\#(id.uuidString)","name":"Old","username":"u","threshold":10600,"sharePercent":8}]"#
        defaults.set(Data(legacy.utf8), forKey: "points.v1")
        defaults.set(0.52, forKey: "profitPerEuro")
        let store = PointStore(defaults: defaults, passwordStorage: .memory)
        #expect(store.points.first?.coefficient == 0.56)
        #expect(store.points.first?.id == id)
    }

    @Test("Пароли в Keychain: одна запись, читается один раз", .enabled(if: keychainAvailable, "Keychain недоступен: нет приложения-хозяина"))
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

    @Test("Пароли прежней версии переносятся в новую запись, старая удаляется", .enabled(if: keychainAvailable, "Keychain недоступен: нет приложения-хозяина"))
    func keychainLegacyMigration() throws {
        let account = "tests-\(UUID().uuidString)"
        let legacy = "com.turretlabs.tests.legacy.\(UUID().uuidString)"
        let current = "com.turretlabs.tests.current.\(UUID().uuidString)"
        defer {
            try? KeychainStore.delete(service: legacy, account: account)
            try? KeychainStore.delete(service: current, account: account)
        }
        let point = CoffeePoint(name: "K", username: "k", sharePercent: 8)
        try KeychainStore.saveAll([point.id: "old-secret"], service: legacy, account: account)

        let store = PointStore(defaults: makeDefaults(),
                               passwordStorage: .keychain(service: current, account: account, legacyService: legacy))
        #expect(try store.password(for: point.id) == "old-secret")
        #expect(try KeychainStore.loadAll(service: current, account: account) == [point.id: "old-secret"])
        #expect(!KeychainStore.exists(service: legacy, account: account))
        #expect(KeychainStore.label(service: current, account: account) == KeychainStore.itemLabel)

        // Новая запись уже есть — старую не трогаем и не переносим.
        try KeychainStore.saveAll([point.id: "stale"], service: legacy, account: account)
        #expect(try !KeychainStore.migrateLegacy(from: legacy, to: current, account: account))
        #expect(try KeychainStore.loadAll(service: current, account: account) == [point.id: "old-secret"])
        #expect(KeychainStore.exists(service: legacy, account: account))
    }

    @Test("Идентификаторы: новые от com.turretlabs.bbtracker, прежние — от com.turretlabs.bbbar")
    func identifiers() {
        #expect(KeychainStore.service == "com.turretlabs.bbtracker.passwords")
        #expect(KeychainStore.legacyService == "com.turretlabs.bbbar.passwords")
        #expect(SharedKeychain.groupSuffix == "com.turretlabs.bbtracker.shared")
        #expect(PhoneMigration.items.map(\.legacyService).allSatisfy { $0.hasPrefix("com.turretlabs.bbbar.") })
        #expect(PhoneMigration.items.map(\.service).allSatisfy { $0.hasPrefix("com.turretlabs.bbtracker.") })
    }

    @Test("iPhone: точки, вариант входа и язык из WidgetSettings прежней версии — в настройки")
    func phoneRestore() {
        let defaults = makeDefaults()
        let point = CoffeePoint(name: "K", username: "k", sharePercent: 8)
        let settings = WidgetSettings(points: [point], signInRoute: 1, language: .ru)
        PhoneMigration.restore(settings, into: defaults, preferredLanguages: ["en-US"])
        #expect(PointStore(defaults: defaults, passwordStorage: .memory).points == [point])
        #expect(SignInRouteMemory(defaults: defaults).index(for: MoMaClient.defaultBaseURL) == 1)
        #expect(defaults.string(forKey: LanguageSettings.defaultsKey) == "ru")

        // Язык совпадает с системным — выбор не сохраняем; точки уже есть — не перетираем.
        let other = makeDefaults()
        PhoneMigration.restore(settings, into: other, preferredLanguages: ["ru-RU"])
        #expect(other.string(forKey: LanguageSettings.defaultsKey) == nil)
        PhoneMigration.restore(WidgetSettings(points: [], signInRoute: nil), into: other, preferredLanguages: [])
        #expect(PointStore(defaults: other, passwordStorage: .memory).points == [point])
    }

    @Test("Старое название записи Keychain заменяется на английское", .enabled(if: keychainAvailable, "Keychain недоступен: нет приложения-хозяина"))
    func keychainLabelRefresh() throws {
        let account = "tests-\(UUID().uuidString)"
        defer { try? KeychainStore.delete(account: account) }
        let id = UUID()
        try KeychainStore.saveAll([id: "x"], account: account)
        // Подменяем название, как у старых версий.
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: KeychainStore.service, kSecAttrAccount as String: account]
        SecItemUpdate(query as CFDictionary, [kSecAttrLabel as String: "BBTracker: пароли MoMa"] as CFDictionary)
        #expect(KeychainStore.label(account: account) == "BBTracker: пароли MoMa")
        KeychainStore.refreshLabelIfNeeded([id: "x"], account: account)
        #expect(KeychainStore.label(account: account) == KeychainStore.itemLabel)
        #expect(try KeychainStore.loadAll(account: account) == [id: "x"])
    }
}

@Suite("Обновление данных", .language(.ru))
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
        #expect(dashboard.lastSnapshots[a.id]?.estimate.share == 62.72)   // (12 000 − 10 600) × 0,56 × 8%
        #expect(dashboard.lastSnapshots[b.id]?.estimate.share == 15.68)
        #expect(dashboard.totalShare == 78.4)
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

    @Test("Отказ во входе переживает перезапуск: новый запуск не входит сам",
          .enabled(if: keychainAvailable, "Keychain недоступен: нет приложения-хозяина"))
    func rejectedSurvivesRelaunch() async throws {
        let server = StubServer(handler: momaHandler(signIn: { _ in .text("wrong", status: 401) }))
        let defaults = makeDefaults()
        // Пароль в тестовой записи Keychain: как в жизни, он переживает перезапуск.
        let account = "tests-\(UUID().uuidString)"
        defer { try? KeychainStore.delete(account: account) }
        let store = PointStore(defaults: defaults, passwordStorage: .keychain(account: account))
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        try store.upsert(point, password: "bad")
        let config = Dashboard.Configuration(baseURL: server.baseURL, session: server.session,
                                             ratesURL: server.baseURL.appendingPathComponent("ecb.xml"), autoRefresh: false)
        await Dashboard(store: store, configuration: config).refresh(manual: false)
        let attempts = server.requests.filter { $0.path.hasSuffix("signin") }.count
        #expect(attempts > 0)
        #expect(store.rejectedSignIn[point.id] != nil)

        // «Перезапуск»: новое хранилище на тех же настройках и той же записи Keychain.
        let relaunched = PointStore(defaults: defaults, passwordStorage: .keychain(account: account))
        #expect(relaunched.rejectedSignIn[point.id] != nil)
        #expect(relaunched.hasPassword(for: point.id))
        let dashboard = Dashboard(store: relaunched, configuration: config)
        await dashboard.refresh(manual: false)
        #expect(server.requests.filter { $0.path.hasSuffix("signin") }.count == attempts)
        guard case .failed? = dashboard.states[point.id] else { Issue.record("ожидалась ошибка"); return }

        // Ручное обновление пробует снова.
        await dashboard.refresh(manual: true)
        #expect(server.requests.filter { $0.path.hasSuffix("signin") }.count == attempts * 2)
    }

    @Test("Новый пароль или логин снимает отказ, изменение порога — нет")
    func newPasswordClearsRejection() throws {
        let defaults = makeDefaults()
        let store = PointStore(defaults: defaults, passwordStorage: .memory)
        var point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        try store.upsert(point, password: "bad")
        store.setRejected(point.id, message: "Неверный пароль")
        point.threshold = 9_000
        try store.upsert(point, password: nil)
        #expect(store.rejectedSignIn[point.id] == "Неверный пароль")
        try store.upsert(point, password: "good")
        #expect(store.rejectedSignIn[point.id] == nil)
        #expect(PointStore(defaults: defaults, passwordStorage: .memory).rejectedSignIn.isEmpty)

        store.setRejected(point.id, message: "x")
        point.username = "b"
        try store.upsert(point, password: nil)
        #expect(store.rejectedSignIn[point.id] == nil)

        store.setRejected(point.id, message: "x")
        try store.delete(point.id)
        #expect(store.rejectedSignIn.isEmpty)
    }

    @Test("Запуск — автоматическое обновление: после отказа вход не повторяется")
    func launchIsAutomatic() async throws {
        let server = StubServer(handler: momaHandler(signIn: { _ in .text("wrong", status: 401) }))
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        try store.upsert(point, password: "bad")
        store.setRejected(point.id, message: "Неверный пароль")
        let dashboard = Dashboard(store: store, configuration: .init(
            baseURL: server.baseURL, session: server.session,
            ratesURL: server.baseURL.appendingPathComponent("ecb.xml"), autoRefresh: true))
        for _ in 0..<50 where dashboard.lastRefresh == nil { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(dashboard.lastRefresh != nil)
        #expect(server.requests.filter { $0.path.hasSuffix("signin") }.isEmpty)
        _ = dashboard
    }

    @Test("Правка точек и порядок не сбрасывают отказ во входе")
    func editsKeepRejection() async throws {
        let server = StubServer(handler: momaHandler(signIn: { request in
            request.json.values.contains { ($0 as? String) == "a" } ? .text("wrong", status: 401) : .json(["data": ["token": makeJWT()]])
        }))
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        var a = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let b = CoffeePoint(name: "B", username: "b", sharePercent: 2)
        try store.upsert(a, password: "bad")
        try store.upsert(b, password: "good")
        store.setRejected(a.id, message: "Неверный пароль")
        let dashboard = Dashboard(store: store, configuration: .init(
            baseURL: server.baseURL, session: server.session,
            ratesURL: server.baseURL.appendingPathComponent("ecb.xml"), autoRefresh: true))
        for _ in 0..<100 where dashboard.lastSnapshots[b.id] == nil { try await Task.sleep(nanoseconds: 20_000_000) }
        let first = try #require(dashboard.lastRefresh)

        a.threshold = 9_000
        try store.upsert(a, password: nil)
        store.move(from: IndexSet(integer: 1), to: 0)
        for _ in 0..<100 where dashboard.lastRefresh == first || dashboard.isRefreshing { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(dashboard.lastRefresh != first)
        let signInsForA = server.requests.filter { $0.path.hasSuffix("signin") && $0.json.values.contains { ($0 as? String) == "a" } }
        #expect(signInsForA.isEmpty)
        #expect(store.rejectedSignIn[a.id] != nil)
    }

    @Test("Сбой сервера при входе — не отказ: точка не блокируется")
    func serverErrorIsNotRejection() async throws {
        let server = StubServer(handler: momaHandler(signIn: { _ in .text("down", status: 503) }))
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let dashboard = try make(server, points: [(point, "p")])
        await dashboard.refresh(manual: false)
        #expect(dashboard.store.rejectedSignIn.isEmpty)
        #expect(dashboard.authStatus(for: point) == .unknown)
        await dashboard.refresh(manual: false)
        #expect(server.requests.filter { $0.path.hasSuffix("signin") }.count == 2)
    }

    @Test("Ошибки на карточке — понятным текстом")
    func readableStates() async throws {
        let server = StubServer(handler: momaHandler(signIn: { request in
            request.json.values.contains { ($0 as? String) == "bad" } ? .text("wrong", status: 401) : .json(["data": ["token": makeJWT()]])
        }))
        let wrong = CoffeePoint(name: "W", username: "bad", sharePercent: 8)
        let noPass = CoffeePoint(name: "N", username: "n", sharePercent: 8)
        let down = CoffeePoint(name: "D", username: "d", sharePercent: 8)
        let dashboard = try make(server, points: [(wrong, "x"), (noPass, nil), (down, "p")])
        server.setHandler { request in
            if request.path == "/v1/dashboard/get-widget-data" { return .text("<html>oops</html>", status: 502) }
            return request.json.values.contains { ($0 as? String) == "bad" } ? .text("wrong", status: 401) : .json(["data": ["token": makeJWT()]])
        }
        await dashboard.refresh(manual: false)
        func failure(_ p: CoffeePoint) -> UserError? { if case .failed(let e)? = dashboard.states[p.id] { return e }; return nil }
        #expect(failure(wrong)?.message.contains("логин или пароль") == true)
        #expect(failure(noPass) == .noPassword)
        #expect(failure(down)?.message.contains("Сервер MoMa") == true)
        #expect(failure(down)?.message.contains("502") == true)
        #expect(failure(down)?.message.contains("<html>") == false)

        // Повторное автообновление: отказ сохранён, текст объясняет, что делать.
        await dashboard.refresh(manual: false)
        #expect(failure(wrong)?.message.contains("Автообновление этой точки остановлено") == true)
    }

    @Test("Отмена задачи, которая вызвала обновление (потянуть вниз на iPhone), не обрывает запросы")
    func cancelledCallerStillRefreshes() async throws {
        let server = StubServer(handler: momaHandler())
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let dashboard = try make(server, points: [(point, "p")])
        let task = Task { await dashboard.refresh(manual: true) }
        task.cancel()
        await task.value
        guard case .ok? = dashboard.states[point.id] else {
            Issue.record("ожидались данные, а не \(String(describing: dashboard.states[point.id]))"); return
        }
        #expect(dashboard.authStatus(for: point) == .ok)
    }

    @Test("Отменённый запрос — не ошибка: остаётся прошлый снимок без «отменено»")
    func cancelledRequestIsNotAnError() async throws {
        let server = StubServer(handler: momaHandler())
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let dashboard = try make(server, points: [(point, "p")])
        await dashboard.refresh()
        let before = dashboard.lastSnapshots[point.id]
        #expect(before != nil)
        #expect(UserError.isCancellation(URLError(.cancelled)))
        #expect(UserError.isCancellation(CancellationError()))
        #expect(!UserError.isCancellation(URLError(.timedOut)))
    }

    @Test("Тестовые переменные: сервер только на этом компьютере, частота — только в тестовом режиме")
    func environmentOverrides() {
        typealias C = Dashboard.Configuration
        #expect(C.fromEnvironment([:]).baseURL == MoMaClient.defaultBaseURL)
        #expect(C.fromEnvironment([:]).refreshInterval == 300)
        for local in ["http://127.0.0.1:8765", "http://localhost:8765", "https://[::1]:8443"] {
            #expect(C.fromEnvironment(["BBTRACKER_BASE_URL": local]).baseURL.absoluteString == local)
        }
        for foreign in ["https://evil.example", "http://192.168.1.5:8765", "http://127.0.0.1.evil.example", "", "не адрес", "file:///tmp"] {
            #expect(C.testServerURL(["BBTRACKER_BASE_URL": foreign]) == nil)
            #expect(C.fromEnvironment(["BBTRACKER_BASE_URL": foreign]).baseURL == MoMaClient.defaultBaseURL)
        }
        #expect(C.fromEnvironment(["BBTRACKER_REFRESH_SECONDS": "1"]).refreshInterval == 300)          // настоящий MoMa — не чаще
        #expect(C.fromEnvironment(["BBTRACKER_REFRESH_SECONDS": "1", "BBTRACKER_MOCK": "1"]).refreshInterval == 1)
        #expect(C.fromEnvironment(["BBTRACKER_REFRESH_SECONDS": "1", "BBTRACKER_BASE_URL": "http://127.0.0.1:8765"]).refreshInterval == 1)
        #expect(C.fromEnvironment(["BBTRACKER_REFRESH_SECONDS": "0", "BBTRACKER_MOCK": "1"]).refreshInterval == 300)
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

    @Test("Смена коэффициента точки пересчитывает сразу, без запросов")
    func coefficientChange() async throws {
        let server = StubServer(handler: momaHandler(revenueThisMonth: 12_000))
        let point = CoffeePoint(name: "A", username: "a", threshold: 10_600, sharePercent: 8)
        let other = CoffeePoint(name: "B", username: "b", threshold: 10_600, sharePercent: 8)
        let dashboard = try make(server, points: [(point, "p"), (other, "p")])
        await dashboard.refresh()
        #expect(dashboard.lastSnapshots[point.id]?.estimate.share == 62.72)   // 1 400 × 0,56 × 8%
        let before = server.requests.count
        var changed = point
        changed.coefficient = 0.6
        try dashboard.store.upsert(changed, password: nil)
        #expect(dashboard.lastSnapshots[point.id]?.estimate.share == 67.2)   // 1 400 × 0,6 × 8%
        #expect(dashboard.lastSnapshots[other.id]?.estimate.share == 62.72)   // у другой точки свой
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

    @Test("Тестовый режим: BBTRACKER_MOCK_DAY задаёт долю месяца, без BBTRACKER_MOCK не действует")
    func mockDay() {
        typealias C = Dashboard.Configuration
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let november = calendar.date(from: DateComponents(year: 2026, month: 11, day: 5))!
        #expect(C.mockMonthFraction(day: 15, now: november, calendar: calendar) == 0.5)
        #expect(C.mockMonthFraction(day: 30, now: november, calendar: calendar) == 1)
        #expect(C.mockMonthFraction(day: 31, now: november, calendar: calendar) == nil)
        #expect(C.mockMonthFraction(day: 0, now: november, calendar: calendar) == nil)
        #expect(C.fromEnvironment(["BBTRACKER_MOCK": "1", "BBTRACKER_MOCK_DAY": "1"]).mockMonthFraction != nil)
        #expect(C.fromEnvironment(["BBTRACKER_MOCK_DAY": "1"]).mockMonthFraction == nil)
        #expect(C.fromEnvironment(["BBTRACKER_MOCK": "1", "BBTRACKER_MOCK_DAY": "x"]).mockMonthFraction == nil)

        let point = CoffeePoint(name: "A", username: "a", sharePercent: 10)
        let half = MockData.dashboard(for: point, monthFraction: 0.5).sales.byCurrency["EUR"]?[.thisMonth]?.amount ?? 0
        let full = MockData.dashboard(for: point, monthFraction: 1).sales.byCurrency["EUR"]?[.thisMonth]?.amount ?? 0
        #expect(full > 0)
        #expect(abs(half * 2 - full) < 0.001)
    }
}
