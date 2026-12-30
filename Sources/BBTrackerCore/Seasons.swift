import Foundation

// Сезоны точки. Многие точки стоят в вузах и общежитиях, и продажи там идут по учебному году: в сессию меньше,
// чем в семестре, летом — в разы меньше. Сколько именно, у каждой точки своё (офис лета почти не заметит),
// поэтому доли считаются по её же продажам за прошлые месяцы, а в коде — только календарь.

/// Часть учебного года. Календарь общий для Чехии и Словакии: у вузов двух стран он расходится на неделю, не больше.
public enum SchoolPhase: Int, CaseIterable, Sendable {
    /// Семестр: 13 недель.
    case teaching
    /// Зимняя сессия: с понедельника за неделю до рождественской недели до летнего семестра (третий понедельник февраля).
    case winterExams
    /// Летняя сессия: 7 недель после семестра.
    case summerExams
    /// Летние каникулы: до 31 августа.
    case summer
    /// Начало сентября: до третьего понедельника, занятий ещё нет.
    case enrolment

    /// Часть года для дня. Праздники и рождественские каникулы (`HolidayCountry`) важнее: их смотрят раньше.
    public static func of(_ day: DayKey, calendar: Calendar = .current) -> SchoolPhase {
        switch day.month {
        case 10, 11:
            return .teaching
        case 9:
            return day < monday(3, of: MonthKey(year: day.year, month: 9), calendar: calendar) ? .enrolment : .teaching
        case 12:
            // Рождественские каникулы начинаются в понедельник; сессия — неделей раньше.
            return HolidayCountry.isWinterBreak(day.adding(days: 7, calendar: calendar), calendar: calendar)
                || HolidayCountry.isWinterBreak(day, calendar: calendar) ? .winterExams : .teaching
        case 1:
            return .winterExams
        default:
            let spring = monday(3, of: MonthKey(year: day.year, month: 2), calendar: calendar)
            if day < spring { return .winterExams }
            if day < spring.adding(days: 13 * 7, calendar: calendar) { return .teaching }
            return day < spring.adding(days: 20 * 7, calendar: calendar) ? .summerExams : .summer
        }
    }

    /// `number`-й понедельник месяца.
    private static func monday(_ number: Int, of month: MonthKey, calendar: Calendar) -> DayKey {
        let first = month.firstDay
        let weekday = calendar.component(.weekday, from: first.date(calendar))   // 1 — воскресенье, 2 — понедельник
        return first.adding(days: (9 - weekday) % 7 + 7 * (number - 1), calendar: calendar)
    }
}

/// Доли частей учебного года от обычного дня семестра — по чашкам точки за прошлые месяцы
/// (чашки, а не выручка: не зависят от цен и курса).
enum SeasonShares {
    /// Меньше прошлых месяцев — сезонов не видно, поправки нет.
    static let minMonths = 10
    /// Сколько «месяцев без сезона» (в обычных неделях) добавлять к каждой доле: пока данных мало, доля близка к 1.
    static let priorWeight = 4.0
    static let range = 0.1...1.5

    /// Доли по `SchoolPhase.rawValue` (семестр — 1) или `nil`, если месяцев мало.
    ///
    /// Месяц = уровень года × сумма по дням (вес дня недели × доля части года). Уровень у каждого года свой: точка
    /// могла вырасти или просесть. Уровни и доли считаются по очереди методом наименьших квадратов.
    /// `weekdays` — обычная выручка по дням недели, важны только соотношения.
    static func make(monthCups: [MonthKey: Int], weekdays: [Double], today: DayKey,
                     holidays: HolidayCountry, calendar: Calendar) -> [Double]? {
        let workday = weekdays.count == 7 ? weekdays[1...5].reduce(0, +) / 5 : 0
        guard workday > 0 else { return nil }
        var past = monthCups.filter { $0.key < today.monthKey && $0.value > 0 }
        // Точка открылась посреди месяца — он неполный. Январь — просто начало данных сервера.
        if let first = past.keys.min(), first.month != 1 { past[first] = nil }
        guard past.count >= minMonths else { return nil }

        let phases = SchoolPhase.allCases.count
        /// Месяц в обычных днях: по частям года и отдельно праздники с каникулами.
        struct Load { var year: Int; var cups: Double; var phases: [Double]; var other = 0.0 }
        let loads = past.sorted { $0.key < $1.key }.map { month, cups -> Load in
            var load = Load(year: month.year, cups: Double(cups), phases: [Double](repeating: 0, count: phases))
            for offset in 0..<month.lastDay(calendar).day {
                let day = month.firstDay.adding(days: offset, calendar: calendar)
                let weight = weekdays[calendar.component(.weekday, from: day.date(calendar)) - 1] / workday
                if holidays.isHoliday(day, calendar: calendar) {
                    load.other += weight * ForecastModel.defaultHolidayFactor
                } else if HolidayCountry.isWinterBreak(day, calendar: calendar) {
                    load.other += weight * ForecastModel.breakShare(day)
                } else {
                    load.phases[SchoolPhase.of(day, calendar: calendar).rawValue] += weight
                }
            }
            return load
        }
        // Уровень держится на месяцах семестра: без них сравнивать не с чем.
        guard loads.contains(where: { $0.phases[0] > 0 }) else { return nil }

        var shares = [Double](repeating: 1, count: phases)
        for _ in 0..<15 {
            var levels: [Int: Double] = [:]
            for (year, months) in Dictionary(grouping: loads, by: \.year) {
                var product = 0.0, square = 0.0
                for load in months {
                    let size = zip(load.phases, shares).reduce(load.other) { $0 + $1.0 * $1.1 }
                    product += load.cups * size
                    square += size * size
                }
                guard square > 0, product > 0 else { return nil }
                levels[year] = product / square
            }
            let unknown = phases - 1
            var matrix = (0..<unknown).map { row in (0..<unknown).map { $0 == row ? priorWeight : 0 } + [priorWeight] }
            for load in loads {
                let rest = load.cups / levels[load.year]! - load.phases[0] - load.other
                for row in 0..<unknown {
                    for column in 0..<unknown { matrix[row][column] += load.phases[row + 1] * load.phases[column + 1] }
                    matrix[row][unknown] += load.phases[row + 1] * rest
                }
            }
            for (index, share) in solve(matrix).enumerated() {
                shares[index + 1] = min(max(share, range.lowerBound), range.upperBound)
            }
        }
        return shares
    }

    /// Система линейных уравнений методом Гаусса (последний столбец — правая часть). `priorWeight` на диагонали
    /// делает матрицу положительно определённой, поэтому решение есть всегда.
    private static func solve(_ matrix: [[Double]]) -> [Double] {
        var rows = matrix
        let count = rows.count
        for pivot in 0..<count {
            for row in 0..<count where row != pivot {
                let factor = rows[row][pivot] / rows[pivot][pivot]
                for column in pivot...count { rows[row][column] -= factor * rows[pivot][column] }
            }
        }
        return (0..<count).map { rows[$0][count] / rows[$0][$0] }
    }
}

extension PointHistory {
    /// За какие годы просить итоги месяцев: пока не хватает прошлого месяца или прошлого года целиком.
    func missingMonthTotals(today: DayKey) -> [SalesHistoryPeriod] {
        let previous = today.monthKey.previous
        guard monthCups[previous] == nil else { return [] }
        let hasLastYear = monthCups.keys.contains { $0.year == today.year - 1 }
        var periods: [SalesHistoryPeriod] = []
        if previous.year == today.year { periods.append(.thisYear) }
        if previous.year != today.year || !hasLastYear { periods.append(.lastYear) }
        return periods
    }

    /// Чашки закончившихся месяцев из виджета 193 за год: день строки — первое число месяца.
    mutating func record(monthTotals sales: [DailyCardSales], today: DayKey) {
        var cups: [MonthKey: Int] = [:]
        for row in sales where row.day.monthKey < today.monthKey { cups[row.day.monthKey, default: 0] += row.transactions }
        monthCups.merge(cups) { $1 }
    }
}
