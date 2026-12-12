import Foundation
import Testing
@testable import BBTrackerCore

@Suite("Точки в плюсе")
@MainActor
struct PointsInProfitTests {
    @Test("Смешанно — «в плюсе / с данными»")
    func mixed() {
        #expect(PointsInProfit.mixed([10, -5, 3]) == PointsInProfit(inProfit: 2, total: 3))
        #expect(PointsInProfit.mixed([0.01, -0.01]) == PointsInProfit(inProfit: 1, total: 2))
        let many = Array(repeating: 1.0, count: 19) + [-1]
        #expect(PointsInProfit.mixed(many) == PointsInProfit(inProfit: 19, total: 20))
    }

    @Test("Все в плюсе, все в минусе, одна точка, пусто — ничего")
    func notMixed() {
        #expect(PointsInProfit.mixed([10, 3, 0.5]) == nil)
        #expect(PointsInProfit.mixed([-10, -3]) == nil)
        #expect(PointsInProfit.mixed([42]) == nil)
        #expect(PointsInProfit.mixed([-42]) == nil)
        #expect(PointsInProfit.mixed([]) == nil)
    }

    @Test("Ровно 0 — не в плюсе")
    func zeroIsNotProfit() {
        #expect(PointsInProfit.mixed([0, 0]) == nil)
        #expect(PointsInProfit.mixed([5, 0]) == PointsInProfit(inProfit: 1, total: 2))
    }

    @Test("Доля для полоски")
    func fraction() {
        #expect(PointsInProfit(inProfit: 7, total: 11).fraction == 7.0 / 11)
        #expect(PointsInProfit(inProfit: 0, total: 0).fraction == 0)
    }

    @Test("Сводка виджета: только точки с данными")
    func summary() {
        func point(_ profit: Double) -> SharedSummary.Point {
            SharedSummary.Point(id: UUID(), name: "P", profit: profit, scale: .point(threshold: 10_600, sharePercent: 8),
                                revenue: 12_000, threshold: 10_600, todayRevenue: 0, todayCups: 0, hasError: false)
        }
        // Пять точек настроено, данные — у трёх.
        let mixed = SharedSummary(total: 1, totalScale: MoneyScale(min: -1, max: 1),
                                  points: [point(10), point(-3), point(5)], pointCount: 5, updatedAt: Date())
        #expect(mixed.pointsInProfit == PointsInProfit(inProfit: 2, total: 3))
        let allUp = SharedSummary(total: 1, totalScale: MoneyScale(min: -1, max: 1),
                                  points: [point(10), point(5)], pointCount: 5, updatedAt: Date())
        #expect(allUp.pointsInProfit == nil)
    }

    @Test("Дашборд: точка без данных не считается")
    func dashboard() async throws {
        let server = StubServer(handler: momaHandler(revenueThisMonth: 12_000))
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        // При выручке 12 000: порог 10 600 — в плюсе, порог 13 000 — в минусе.
        try store.upsert(CoffeePoint(name: "A", username: "a", threshold: 10_600, sharePercent: 8), password: "pa")
        try store.upsert(CoffeePoint(name: "B", username: "b", threshold: 13_000, sharePercent: 8), password: "pb")
        try store.upsert(CoffeePoint(name: "C", username: "c", threshold: 13_000, sharePercent: 8), password: nil)
        let dashboard = Dashboard(store: store, configuration: .init(
            baseURL: server.baseURL, session: server.session,
            ratesURL: server.baseURL.appendingPathComponent("ecb.xml"), autoRefresh: false))
        await dashboard.refresh()

        #expect(dashboard.pointsInProfit == PointsInProfit(inProfit: 1, total: 2))
        #expect(SharedSummary(dashboard: dashboard).pointsInProfit == PointsInProfit(inProfit: 1, total: 2))
    }
}
