import Foundation
import Testing
@testable import BBTrackerCore

@Suite("Аналитика")
struct AnalyticsTests {
    let today = DayKey(year: 2026, month: 12, day: 17)
    let point = CoffeePoint(name: "Riverside-1", username: "a", threshold: 10_000, sharePercent: 10, coefficient: 0.5)
    var params: ProfitParams { ProfitParams(point) }

    /// История: каждый день с `from` по `to` выручка `daily`, месяцы — по сумме дней.
    func history(from: DayKey, to: DayKey, daily: Double, skip: Set<DayKey> = [], months: Bool = true) -> ProfitHistory {
        var h = PointHistory(name: point.name)
        var monthRevenue: [MonthKey: Double] = [:]
        for day in DayRange(start: from, end: to).days(utc) {
            monthRevenue[day.monthKey, default: 0] += daily
            guard !skip.contains(day) else { continue }
            h.days[day] = DayRecord(revenue: daily, cups: 100, monthRevenue: monthRevenue[day.monthKey]!, params: params)
        }
        if months {
            for (key, revenue) in monthRevenue {
                h.months[key] = MonthRecord(revenue: revenue, cups: 100, params: params, complete: key < to.monthKey)
            }
        }
        return ProfitHistory(points: [point.id: h])
    }

    @Test("готовые периоды")
    func presets() {
        func r(_ p: AnalyticsPreset) -> DayRange { Analytics.range(p, today: today, earliest: DayKey(year: 2025, month: 10, day: 5), calendar: utc) }
        #expect(r(.today) == DayRange(start: today, end: today))
        #expect(r(.last7Days) == DayRange(start: DayKey(year: 2026, month: 12, day: 11), end: today))
        #expect(r(.last30Days).dayCount(utc) == 30)
        #expect(r(.thisMonth) == DayRange(start: DayKey(year: 2026, month: 12, day: 1), end: today))
        #expect(r(.lastMonth) == DayRange(start: DayKey(year: 2026, month: 11, day: 1), end: DayKey(year: 2026, month: 11, day: 30)))
        #expect(r(.thisYear).start == DayKey(year: 2026, month: 1, day: 1))
        #expect(r(.allTime).start == DayKey(year: 2025, month: 10, day: 5))
        // Свой период не заходит в будущее; начало и конец можно перепутать.
        let custom = Analytics.range(.custom, today: today,
                                     custom: DayRange(start: DayKey(year: 2026, month: 12, day: 25), end: DayKey(year: 2026, month: 12, day: 3)),
                                     calendar: utc)
        #expect(custom == DayRange(start: DayKey(year: 2026, month: 12, day: 3), end: today))
    }

    @Test("этот месяц кончается вашей прибылью за месяц, как в панели")
    func thisMonthEndsWithShare() {
        let h = history(from: DayKey(year: 2026, month: 12, day: 1), to: today, daily: 400)
        let report = Analytics.report(history: h, pointIDs: [point.id], range: Analytics.range(.thisMonth, today: today, calendar: utc), calendar: utc)
        let expected = params.estimate(monthRevenue: 400 * 17).share        // (6 800 − 10 000) × 0,5 × 10% = −160
        #expect(expected == -160)
        #expect(report.profit == expected)
        #expect(report.cumulative.last?.value == expected)
        // Первый день: −постоянные расходы + прирост дня.
        #expect(report.cumulative.first?.value == -480.0)               // −500 + 20
        #expect(report.granularity == .day)
        #expect(report.bars.count == 17)
        #expect(report.bars.allSatisfy { $0.value == 20 })                 // 400 × 0,5 × 10%
        #expect(report.gain == 340)
        #expect(report.revenue == 6_800)
        #expect(report.averageDayGain == 20)
    }

    @Test("выручка без хвоста сложения: по месяцам и по точкам")
    func revenueIsExactCents() {
        let amounts = [322.01, 322.07, 161.42]
        #expect(amounts.reduce(0, +) != 805.5)                              // в памяти 805,4999999999999
        let range = DayRange(start: DayKey(year: 2026, month: 9, day: 1), end: DayKey(year: 2026, month: 11, day: 30))

        // Одна точка, три месяца.
        var single = PointHistory(name: point.name)
        for (i, amount) in amounts.enumerated() {
            single.months[MonthKey(year: 2026, month: 9 + i)] = MonthRecord(revenue: amount, cups: 1, params: params, complete: true)
        }
        let byMonth = Analytics.report(history: ProfitHistory(points: [point.id: single]), pointIDs: [point.id], range: range, calendar: utc)
        #expect(byMonth.revenue == 805.5)
        #expect(byMonth.points.first?.revenue == 805.5)

        // Три точки, один день: итог и столбец дня.
        let day = DayKey(year: 2026, month: 12, day: 10)
        var points: [UUID: PointHistory] = [:]
        let ids = amounts.map { _ in UUID() }
        for (id, amount) in zip(ids, amounts) {
            var h = PointHistory(name: "Riverside")
            h.days[day] = DayRecord(revenue: amount, cups: 1, monthRevenue: amount, params: params)
            points[id] = h
        }
        let byPoint = Analytics.report(history: ProfitHistory(points: points), pointIDs: ids, range: DayRange(start: day, end: day), calendar: utc)
        #expect(byPoint.revenue == 805.5)
        #expect(byPoint.bars.first?.revenue == 805.5)
    }

    @Test("ведение по графику: день под пальцем, в пустом месте — ближайший")
    func nearestDay() {
        func at(_ day: Int, _ hour: Int, month: Int = 12) -> Date {
            DayKey(year: 2026, month: month, day: day).date(utc).addingTimeInterval(Double(hour) * 3600)
        }
        func d(_ day: Int, month: Int = 12) -> DayKey { DayKey(year: 2026, month: month, day: day) }
        let days = [d(3), d(4), d(8)]                                     // 5–7 декабря данных нет
        func nearest(_ date: Date) -> DayKey? { Analytics.nearest(to: date, in: days, granularity: .day, calendar: utc) }
        #expect(nearest(at(4, 0)) == d(4))
        #expect(nearest(at(4, 23)) == d(4))                               // конец дня — ещё этот день
        #expect(nearest(at(6, 10)) == d(4))
        #expect(nearest(at(6, 14)) == d(8))
        #expect(nearest(at(1, 0)) == d(3))                                // за краями — крайние
        #expect(nearest(at(30, 0)) == d(8))
        #expect(Analytics.period(at: at(6, 10), in: days, granularity: .day, calendar: utc) == nil)   // мышь в пустом месте

        // Месяцы разной длины: последний день января — январь.
        let months = [d(1, month: 1), d(1, month: 2), d(1, month: 6)]
        func nearestMonth(_ date: Date) -> DayKey? { Analytics.nearest(to: date, in: months, granularity: .month, calendar: utc) }
        #expect(nearestMonth(at(31, 23, month: 1)) == months[0])
        #expect(nearestMonth(at(10, 0, month: 3)) == months[1])
        #expect(nearestMonth(at(20, 0, month: 5)) == months[2])
        #expect(Analytics.nearest(to: at(1, 0), in: [], granularity: .day, calendar: utc) == nil)
    }

    @Test("пропущенные дни: итог месяца из записи месяца")
    func missingDays() {
        let skip: Set<DayKey> = [DayKey(year: 2026, month: 12, day: 5), DayKey(year: 2026, month: 12, day: 6)]
        let h = history(from: DayKey(year: 2026, month: 12, day: 1), to: today, daily: 400, skip: skip)
        let report = Analytics.report(history: h, pointIDs: [point.id], range: Analytics.range(.thisMonth, today: today, calendar: utc), calendar: utc)
        #expect(report.profit == -160)
        #expect(report.daysWithData == 15)
        #expect(!report.bars[4].hasData)
        // В пропущенный день накопленная прибыль держится на последнем известном значении.
        #expect(report.cumulative[4].value == report.cumulative[3].value)
    }

    @Test("месяц не с начала — сумма приростов, порог не вычитается")
    func partialMonth() {
        let h = history(from: DayKey(year: 2026, month: 11, day: 1), to: today, daily: 400)
        let range = Analytics.range(.last7Days, today: today, calendar: utc)
        let report = Analytics.report(history: h, pointIDs: [point.id], range: range, calendar: utc)
        #expect(report.profit == 140)                                      // 7 × 20
        #expect(report.cumulative.map(\.value) == [20, 40, 60, 80, 100, 120, 140])
    }

    @Test("период через начало месяца: в первый день месяца — минус порог")
    func crossesMonthStart() {
        let h = history(from: DayKey(year: 2026, month: 11, day: 1), to: DayKey(year: 2026, month: 12, day: 3), daily: 400)
        let range = DayRange(start: DayKey(year: 2026, month: 11, day: 29), end: DayKey(year: 2026, month: 12, day: 3))
        let report = Analytics.report(history: h, pointIDs: [point.id], range: range, calendar: utc)
        #expect(report.cumulative.map(\.value) == [20, 40, -440, -420, -400])
    }

    @Test("этот год — по месяцам, сумма прибыли месяцев")
    func yearByMonths() {
        let h = history(from: DayKey(year: 2026, month: 1, day: 1), to: today, daily: 400)
        let report = Analytics.report(history: h, pointIDs: [point.id], range: Analytics.range(.thisYear, today: today, calendar: utc), calendar: utc)
        #expect(report.granularity == .month)
        #expect(report.bars.count == 12)
        let months = h.points[point.id]!.months.sorted { $0.key < $1.key }.map(\.value.share)
        #expect(report.bars.map(\.value) == months)
        #expect(report.profit == ProfitFormula.cents(months.reduce(0, +)))
        #expect(report.cumulative.last?.value == report.profit)
        #expect(report.cumulative.count == 12)
    }

    @Test("месяц только из «прошлого месяца» MoMa, без дней")
    func monthWithoutDays() {
        var p = PointHistory(name: point.name)
        p.months[MonthKey(year: 2026, month: 11)] = MonthRecord(revenue: 12_000, cups: 4_000, params: params, complete: true)
        let h = ProfitHistory(points: [point.id: p])
        let report = Analytics.report(history: h, pointIDs: [point.id], range: Analytics.range(.lastMonth, today: today, calendar: utc), calendar: utc)
        #expect(report.profit == 100)
        #expect(report.revenue == 12_000)
        #expect(report.cumulative.last?.value == 100)
        #expect(report.cumulative.first?.value == 0)
        #expect(report.daysWithData == 0)
        #expect(report.hasData)
    }

    @Test("разбивка по точкам и удалённая точка с названием из истории")
    func breakdown() {
        var h = history(from: DayKey(year: 2026, month: 12, day: 1), to: today, daily: 400)
        let gone = UUID()
        h.points[gone] = PointHistory(name: "Hilltop-1", days: [today: DayRecord(revenue: 100, cups: 30, monthRevenue: 100, params: params)])
        let report = Analytics.report(history: h, pointIDs: [point.id, gone], names: [point.id: "Riverside-1 (new)"],
                                      range: Analytics.range(.today, today: today, calendar: utc), calendar: utc)
        #expect(report.points.map(\.name) == ["Riverside-1 (new)", "Hilltop-1"])
        #expect(report.points.map(\.gain) == [20, 5])
        #expect(report.bars.first?.value == 25)
    }

    @Test("нет истории — нет данных")
    func empty() {
        let report = Analytics.report(history: ProfitHistory(), pointIDs: [point.id], range: Analytics.range(.last30Days, today: today, calendar: utc), calendar: utc)
        #expect(!report.hasData)
        #expect(report.profit == 0)
        #expect(report.averageDayGain == nil)
    }

    @Test("тестовая история: 14 месяцев, сходится с тестовыми данными")
    @MainActor
    func mockHistory() async throws {
        let store = PointStore.demo(count: 3)
        let now = try #require(Dashboard.Configuration.mockNow(day: 12))
        let history = HistoryStore.memory(MockHistory.make(points: store.points, now: now))
        let dashboard = Dashboard(store: store, isMock: true,
                                  configuration: .init(autoRefresh: false, mockMonthFraction: Dashboard.Configuration.mockMonthFraction(day: 12), mockNow: now),
                                  history: history)
        await dashboard.refresh(manual: false)
        let today = DayKey(now)
        let all = Analytics.range(.allTime, today: today, earliest: history.history.earliest)
        #expect(all.start == { var m = today.monthKey; for _ in 0..<13 { m = m.previous }; return m.firstDay }())
        let month = Analytics.report(history: history.history, pointIDs: store.points.map(\.id),
                                     range: Analytics.range(.thisMonth, today: today))
        let total = try #require(dashboard.totalShare)
        #expect(near(month.profit, total, 0.02))
        #expect(month.bars.allSatisfy { $0.hasData })
        // День за днём прибыль с начала месяца растёт на прирост дня.
        let cumulative = month.cumulative.map(\.value)
        for (i, bar) in month.bars.enumerated().dropFirst() {
            #expect(near(cumulative[i] - cumulative[i - 1], bar.value, 0.05))
        }
    }
}
