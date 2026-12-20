import Foundation

/// Тестовая история для BBTRACKER_MOCK=1: 14 месяцев по дням для условных точек, без сети и файлов.
/// Сходится с `MockData`: вчера и сегодня — те же суммы, этот и прошлый месяц — та же выручка.
public enum MockHistory {
    public static let months = 14

    /// `now` — «сейчас» тестового режима (с `BBTRACKER_MOCK_DAY` — конец этого дня).
    public static func make(points: [CoffeePoint], now: Date, calendar: Calendar = .current) -> ProfitHistory {
        var history = ProfitHistory()
        let today = DayKey(now, calendar: calendar)
        let monthFraction = Double(today.day) / Double(today.monthKey.lastDay(calendar).day)
        for point in points {
            history.points[point.id] = make(point: point, today: today, monthFraction: monthFraction, calendar: calendar)
        }
        return history
    }

    static func make(point: CoffeePoint, today: DayKey, monthFraction: Double, calendar: Calendar) -> PointHistory {
        let params = ProfitParams(point)
        let seed = point.name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 7
        let monthly = 8_000 + Double(seed) * 1_000
        let daily = monthly / 30
        var random = SplitMix(seed: UInt64(seed) &* 0x9E37_79B9 &+ 17)

        // Выручка по дням: будни/выходные, сезон, шум.
        var revenue: [DayKey: Double] = [:]
        let first = today.monthKey
        var month = first
        for _ in 0..<(months - 1) { month = month.previous }
        let start = month.firstDay
        var day = start
        while day < today {
            let weekday = calendar.component(.weekday, from: day.date(calendar))
            let weekFactor = weekday == 1 ? 0.65 : weekday == 7 ? 0.8 : 1.08
            let season = 1 + 0.18 * cos(Double(day.month - 1) / 12 * 2 * .pi)
            revenue[day] = daily * weekFactor * season * (0.8 + 0.4 * random.next())
            day = day.adding(days: 1, calendar: calendar)
        }

        // Сходимся с MockData: вчера = день × 1,1, сегодня = день × 0,7, этот месяц = месяц × доля, прошлый = месяц × 1,08.
        let yesterday = today.adding(days: -1, calendar: calendar)
        let todayRevenue = daily * 0.7
        func scale(_ key: MonthKey, to target: Double, fixed: [DayKey: Double]) {
            let free = revenue.keys.filter { $0.monthKey == key && fixed[$0] == nil }
            let fixedSum = fixed.filter { $0.key.monthKey == key }.values.reduce(0, +)
            let sum = free.reduce(0) { $0 + revenue[$1]! }
            let factor = sum > 0 ? max(target - fixedSum, 0) / sum : 0
            for d in free { revenue[d]! *= factor }
            for (d, v) in fixed where d.monthKey == key { revenue[d] = v }
        }
        let fixed = [yesterday: daily * 1.1]
        scale(first.previous, to: monthly * 1.08, fixed: yesterday.monthKey == first ? [:] : fixed)
        scale(first, to: max(monthly * monthFraction - todayRevenue, 0), fixed: yesterday.monthKey == first ? fixed : [:])

        var history = PointHistory(name: point.name)
        var monthRevenue: [MonthKey: Double] = [:]
        for d in revenue.keys.sorted() {
            let value = revenue[d]!
            monthRevenue[d.monthKey, default: 0] += value
            history.days[d] = DayRecord(revenue: value, cups: Int(value / 2.6), monthRevenue: monthRevenue[d.monthKey]!, params: params)
        }
        for (key, value) in monthRevenue where key < first {
            history.months[key] = MonthRecord(revenue: value, cups: Int(value / 2.6), params: params, complete: true)
        }
        return history
    }
}

/// Предсказуемые «случайные» числа: тестовые данные одинаковые при каждом запуске.
struct SplitMix {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    /// 0…1.
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
}
