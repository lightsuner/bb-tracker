import Foundation
import Testing
@testable import BBTrackerCore

@Suite("Сводка для виджета")
@MainActor
struct SharedSummaryTests {
    func point(_ name: String, profit: Double) -> SharedSummary.Point {
        SharedSummary.Point(id: UUID(), name: name, profit: profit, scale: .point(threshold: 10_600, sharePercent: 8),
                            revenue: 12_000, threshold: 10_600, todayRevenue: 300, todayCups: 110, hasError: false)
    }

    @Test("Из дашборда: итог, точки по порядку, без логинов и паролей")
    func fromDashboard() async throws {
        let server = StubServer(handler: momaHandler(revenueThisMonth: 12_000))
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        let a = CoffeePoint(name: "A", username: "secret-login-a", threshold: 10_600, sharePercent: 8)
        let b = CoffeePoint(name: "B", username: "secret-login-b", threshold: 10_600, sharePercent: 2)
        let c = CoffeePoint(name: "C", username: "c", sharePercent: 2)
        try store.upsert(a, password: "TopSecret123")
        try store.upsert(b, password: "TopSecret456")
        try store.upsert(c, password: nil)   // без пароля — без данных
        let dashboard = Dashboard(store: store, configuration: .init(
            baseURL: server.baseURL, session: server.session,
            ratesURL: server.baseURL.appendingPathComponent("ecb.xml"), autoRefresh: false))
        await dashboard.refresh()

        let summary = SharedSummary(dashboard: dashboard)
        #expect(summary.total == 78.4)
        #expect(summary.points.map(\.name) == ["A", "B"])
        #expect(summary.points.map(\.profit) == [62.72, 15.68])
        #expect(summary.pointCount == 3)
        #expect(summary.totalScale == dashboard.totalScale)
        #expect(summary.points[0].scale == .point(a))
        #expect(summary.updatedAt == dashboard.lastRefresh)

        let json = String(decoding: try JSONEncoder().encode(summary), as: UTF8.self)
        for secret in ["secret-login", "TopSecret"] { #expect(!json.contains(secret)) }
    }

    @Test("Сохранение и чтение без потерь; пусто и битые данные — nil")
    func storeRoundTrip() {
        let store = SharedSummaryStore(defaults: makeDefaults())
        #expect(store.load() == nil)
        let summary = SharedSummary(total: -12.5, totalScale: MoneyScale(min: -1_000, max: 2_000),
                                    points: [point("A", profit: -12.5)], pointCount: 1,
                                    updatedAt: Date(timeIntervalSince1970: 1_796_000_000))
        store.save(summary)
        #expect(store.load() == summary)
        store.clear()
        #expect(store.load() == nil)

        let defaults = makeDefaults()
        defaults.set(Data("not json".utf8), forKey: SharedSummaryStore.key)
        #expect(SharedSummaryStore(defaults: defaults).load() == nil)
    }

    @Test("Сводка в Keychain: запись, обновление, удаление", .enabled(if: keychainAvailable, "Keychain недоступен: нет приложения-хозяина"))
    func keychainStore() {
        let account = "tests-\(UUID().uuidString)"
        let store = SharedSummaryStore.keychain(accessGroup: nil, account: account)
        defer { store.clear() }
        #expect(store.load() == nil)
        var summary = SharedSummary(total: 10, totalScale: MoneyScale(min: -1, max: 1), points: [point("A", profit: 10)],
                                    pointCount: 1, updatedAt: Date(timeIntervalSince1970: 1_796_000_000))
        store.save(summary)
        #expect(store.load() == summary)
        summary.total = 20
        store.save(summary)
        #expect(store.load()?.total == 20)
        store.clear()
        #expect(store.load() == nil)
    }

    @Test("Устаревает через 2 часа")
    func stale() {
        let now = Date()
        let fresh = SharedSummary(total: 1, totalScale: MoneyScale(min: -1, max: 1), points: [], pointCount: 0,
                                  updatedAt: now.addingTimeInterval(-3_600))
        var old = fresh
        old.updatedAt = now.addingTimeInterval(-2 * 3_600 - 1)
        #expect(!fresh.isStale(now: now))
        #expect(old.isStale(now: now))
    }

    @Test("Виджет на всю ширину: до 3 точек, остальные — «ещё N»", arguments: [0, 1, 3, 5])
    func widgetPoints(count: Int) {
        let points = (0..<count).map { point("P\($0)", profit: Double($0)) }
        let summary = SharedSummary(total: 0, totalScale: MoneyScale(min: -1, max: 1), points: points,
                                    pointCount: count, updatedAt: Date())
        #expect(summary.widgetPoints(limit: 3).map(\.name) == points.prefix(3).map(\.name))
        #expect(summary.hiddenPointCount(limit: 3) == max(0, count - 3))
    }
}
