import Foundation
import Testing
@testable import BBTrackerCore

/// Календарь без перехода на летнее время: даты в тестах не зависят от часового пояса Mac.
let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

/// Вечер дня (18:00 UTC).
func evening(_ y: Int, _ m: Int, _ d: Int) -> Date {
    DayKey(year: y, month: m, day: d).date(utc).addingTimeInterval(18 * 3600)
}

/// Снимок точки из периодов MoMa: (выручка, чашки).
func snapshot(_ point: CoffeePoint, today: Double? = nil, yesterday: Double? = nil, thisMonth: Double? = nil, lastMonth: Double? = nil) throws -> PointSnapshot {
    var periods: [SalesPeriod: CardSales] = [:]
    if let today { periods[.today] = CardSales(amount: today, transactions: Int(today / 2.5)) }
    if let yesterday { periods[.yesterday] = CardSales(amount: yesterday, transactions: Int(yesterday / 2.5)) }
    if let thisMonth { periods[.thisMonth] = CardSales(amount: thisMonth, transactions: Int(thisMonth / 2.5)) }
    if let lastMonth { periods[.lastMonth] = CardSales(amount: lastMonth, transactions: Int(lastMonth / 2.5)) }
    let data = DashboardData(
        machines: MachineStatus(total: 1, connected: 1, silent1to24: 0, silentOver24: 0),
        sales: SalesSummary(byCurrency: ["EUR": periods]),
        entityId: nil
    )
    return try PointSnapshot.make(point: point, data: data, rates: nil)
}

@Suite("Прирост за день")
struct DayGainTests {
    @Test("выручка за день × коэффициент × ваш %, порог не участвует")
    func formula() {
        let gain = ProfitFormula.dayGain(revenue: 303, coefficient: 0.56, percent: 10)
        #expect(gain.pointProfit == 169.68)
        #expect(gain.share == 16.97)
    }

    @Test("прирост = разница вашей прибыли с выручкой за сегодня и без неё")
    func matchesMonthDifference() {
        let params = ProfitParams(threshold: 10_600, coefficient: 0.56, sharePercent: 8)
        let withToday = params.estimate(monthRevenue: 7_303).share
        let withoutToday = params.estimate(monthRevenue: 7_000).share
        #expect(near(params.dayGain(revenue: 303).share, withToday - withoutToday, 0.011))
    }

    @Test("снимок считает прирост, итог — сумма округлённых приростов точек")
    @MainActor
    func snapshotAndTotal() async throws {
        let a = CoffeePoint(name: "Riverside-1", username: "a", sharePercent: 8)
        let s = try snapshot(a, today: 303, thisMonth: 7_000)
        #expect(s.todayGain == ProfitGain(pointProfit: 169.68, share: 13.57))

        let store = PointStore.demo(count: 3)
        let dashboard = Dashboard(store: store, isMock: true, configuration: .init(autoRefresh: false))
        await dashboard.refresh(manual: false)
        let gains = store.points.compactMap { dashboard.lastSnapshots[$0.id]?.todayGain?.share }
        #expect(gains.count == 3)
        #expect(dashboard.totalTodayGain == ProfitFormula.cents(gains.reduce(0, +)))
    }

    @Test("правка % пересчитывает прирост без запросов")
    @MainActor
    func recalculatesOnEdit() async throws {
        let store = PointStore.demo(count: 1)
        let dashboard = Dashboard(store: store, isMock: true, configuration: .init(autoRefresh: false))
        await dashboard.refresh(manual: false)
        var point = store.points[0]
        let before = try #require(dashboard.lastSnapshots[point.id]?.todayGain?.share)
        point.sharePercent *= 2
        try store.upsert(point, password: nil)
        let after = try #require(dashboard.lastSnapshots[point.id]?.todayGain?.share)
        #expect(near(after, before * 2, 0.011))
    }
}

@Suite("История")
struct HistoryTests {
    let point = CoffeePoint(name: "Riverside-1", username: "a", threshold: 10_000, sharePercent: 10, coefficient: 0.5)

    @Test("сегодня, вчера задним числом, этот и прошлый месяц")
    func recordsDayAndMonths() throws {
        var history = ProfitHistory()
        let s = try snapshot(point, today: 300, yesterday: 400, thisMonth: 5_000, lastMonth: 12_000)
        let changed = history.record(point: point, snapshot: s, now: evening(2026, 12, 17), calendar: utc)
        #expect(changed)
        let h = try #require(history.points[point.id])

        let today = try #require(h.days[DayKey(year: 2026, month: 12, day: 17)])
        #expect(today.revenue == 300)
        #expect(today.monthRevenue == 5_000)
        #expect(today.share == -250)                       // (5 000 − 10 000) × 0,5 × 10%
        #expect(today.gain == ProfitGain(pointProfit: 150, share: 15))

        let yesterday = try #require(h.days[DayKey(year: 2026, month: 12, day: 16)])
        #expect(yesterday.revenue == 400)
        #expect(yesterday.monthRevenue == 4_700)            // этот месяц − сегодня
        #expect(yesterday.share == -265)
        #expect(yesterday.gain.share == 20)

        let month = try #require(h.months[MonthKey(year: 2026, month: 12)])
        #expect(month.share == -250 && !month.complete)
        let last = try #require(h.months[MonthKey(year: 2026, month: 11)])
        #expect(last.share == 100 && last.complete)        // (12 000 − 10 000) × 0,5 × 10%
    }

    @Test("вчера в прошлом месяце: месяц на конец вчера — «прошлый месяц»")
    func yesterdayAcrossMonth() throws {
        var history = ProfitHistory()
        let s = try snapshot(point, today: 300, yesterday: 400, thisMonth: 300, lastMonth: 12_000)
        history.record(point: point, snapshot: s, now: evening(2026, 12, 1), calendar: utc)
        let y = try #require(history.points[point.id]?.days[DayKey(year: 2026, month: 11, day: 30)])
        #expect(y.monthRevenue == 12_000)
        #expect(y.share == 100)
    }

    @Test("то же обновление ничего не меняет — файл не перезаписывается")
    func idempotent() throws {
        var history = ProfitHistory()
        let s = try snapshot(point, today: 300, yesterday: 400, thisMonth: 5_000, lastMonth: 12_000)
        let first = history.record(point: point, snapshot: s, now: evening(2026, 12, 17), calendar: utc)
        let second = history.record(point: point, snapshot: s, now: evening(2026, 12, 17).addingTimeInterval(300), calendar: utc)
        #expect(first)
        #expect(!second)
    }

    @Test("правка порога не меняет вчера и прошлый месяц")
    func keepsPastParams() throws {
        var history = ProfitHistory()
        let s = try snapshot(point, today: 300, yesterday: 400, thisMonth: 5_000, lastMonth: 12_000)
        history.record(point: point, snapshot: s, now: evening(2026, 12, 16), calendar: utc)
        var edited = point
        edited.threshold = 8_000
        let next = try snapshot(edited, today: 200, yesterday: 300, thisMonth: 5_200, lastMonth: 12_000)
        history.record(point: edited, snapshot: next, now: evening(2026, 12, 17), calendar: utc)
        let h = try #require(history.points[point.id])
        #expect(h.days[DayKey(year: 2026, month: 12, day: 16)]?.params.threshold == 10_000)
        #expect(h.days[DayKey(year: 2026, month: 12, day: 17)]?.params.threshold == 8_000)
        #expect(h.months[MonthKey(year: 2026, month: 11)]?.params.threshold == 10_000)
        #expect(h.months[MonthKey(year: 2026, month: 12)]?.params.threshold == 8_000)
    }

    @Test("база SQLite: запись, чтение, обновление только изменившихся строк, битая база откладывается")
    @MainActor
    func databaseRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("history.sqlite")
        let other = CoffeePoint(name: "Hilltop-1", username: "b", sharePercent: 5)

        let store = HistoryStore(fileURL: url)
        store.record([(point, try snapshot(point, today: 300, yesterday: 400, thisMonth: 5_000, lastMonth: 12_000)),
                      (other, try snapshot(other, today: 100, thisMonth: 900))],
                     now: evening(2026, 12, 17), calendar: utc)
        store.waitForWrites()
        #expect(HistoryStore(fileURL: url).history == store.history)

        // Следующий день: сегодня новое, вчера дописано, месяц обновлён; вторая точка не обновлялась.
        var renamed = point
        renamed.name = "Riverside-1 (renamed)"
        store.record([(renamed, try snapshot(renamed, today: 50, yesterday: 350, thisMonth: 5_400, lastMonth: 12_000))],
                     now: evening(2026, 12, 18), calendar: utc)
        store.waitForWrites()
        let reopened = HistoryStore(fileURL: url)
        #expect(reopened.history == store.history)
        #expect(reopened.history.points[point.id]?.name == "Riverside-1 (renamed)")
        #expect(reopened.history.points[point.id]?.days[DayKey(year: 2026, month: 12, day: 17)]?.revenue == 350)
        #expect(reopened.history.points[other.id]?.days.count == 1)

        // Битая база не затирается, а откладывается; новая — пустая.
        let files = ["", "-wal", "-shm"].map { URL(fileURLWithPath: url.path + $0) }
        for file in files { try? FileManager.default.removeItem(at: file) }
        try Data("not a database, just some text".utf8).write(to: url)
        let broken = HistoryStore(fileURL: url)
        #expect(broken.history.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(names.contains { $0.hasPrefix("history.broken-") })
        broken.record([(point, try snapshot(point, today: 300, thisMonth: 5_000))], now: evening(2026, 12, 17), calendar: utc)
        broken.waitForWrites()
        #expect(HistoryStore(fileURL: url).history.points[point.id]?.days.count == 1)
    }

    @Test("временная ошибка открытия: файл не трогаем, история не теряется, при следующей записи — снова")
    @MainActor
    func transientOpenFailure() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString)")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
            try? FileManager.default.removeItem(at: dir)
        }
        let url = dir.appendingPathComponent("history.sqlite")
        let store = HistoryStore(fileURL: url)
        store.record([(point, try snapshot(point, today: 300, thisMonth: 5_000))], now: evening(2026, 12, 17), calendar: utc)
        store.waitForWrites()

        // Папка недоступна (как база на iPhone до первой разблокировки): открыть нельзя.
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: dir.path)
        let locked = HistoryStore(fileURL: url)
        #expect(locked.history.isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(!names.contains { $0.contains("broken") })

        // Доступ вернулся: следующая запись открывает базу, старые дни на месте.
        locked.record([(point, try snapshot(point, today: 200, thisMonth: 5_200))], now: evening(2026, 12, 18), calendar: utc)
        locked.waitForWrites()
        let days = HistoryStore(fileURL: url).history.points[point.id]?.days
        #expect(days?[DayKey(year: 2026, month: 12, day: 17)]?.revenue == 300)
        #expect(days?[DayKey(year: 2026, month: 12, day: 18)]?.revenue == 200)
    }

    @Test("тестовые переменные аналитики работают только в тестовом режиме")
    func environment() {
        let real = Dashboard.Configuration.fromEnvironment(["BBTRACKER_ANALYTICS_PERIOD": "thisYear", "BBTRACKER_MOCK_DAY": "3"])
        #expect(real.analyticsPreset == nil)
        #expect(real.mockNow == nil)
        let mock = Dashboard.Configuration.fromEnvironment(["BBTRACKER_MOCK": "1", "BBTRACKER_ANALYTICS_PERIOD": "thisYear", "BBTRACKER_MOCK_DAY": "3"])
        #expect(mock.analyticsPreset == .thisYear)
        #expect(mock.mockNow.map { DayKey($0).day } == 3)
    }

    @Test("Dashboard пишет историю после обновления, только в переданное хранилище")
    @MainActor
    func dashboardRecords() async throws {
        let store = PointStore.demo(count: 2)
        let history = HistoryStore.memory()
        let now = Dashboard.Configuration.mockNow(day: 10)
        let dashboard = Dashboard(store: store, isMock: true,
                                  configuration: .init(autoRefresh: false, mockMonthFraction: Dashboard.Configuration.mockMonthFraction(day: 10), mockNow: now),
                                  history: history)
        await dashboard.refresh(manual: false)
        let today = DayKey(try #require(now))
        for point in store.points {
            let day = try #require(history.history.points[point.id]?.days[today])
            #expect(day.share == dashboard.lastSnapshots[point.id]?.estimate.share)
            #expect(day.gain == dashboard.lastSnapshots[point.id]?.todayGain)
        }
    }
}
