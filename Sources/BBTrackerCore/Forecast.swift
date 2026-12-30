import Foundation

/// Чего ждать от точки в обычный день: средняя выручка по дням недели за последние 8 недель
/// истории (без праздников и рождественских каникул) и разброс дней вокруг неё, темп последних дней,
/// а в праздник, на каникулах, в сессию и летом — какая доля обычного дня. Строится из истории приложения (`ForecastModel.make`);
/// виджет iPhone истории не видит и получает модель готовой через `WidgetSettings`.
public struct ForecastModel: Codable, Equatable, Sendable {
    /// Ожидаемая выручка за день по дням недели, €: индекс — `weekday − 1` (`Calendar`: 1 — воскресенье).
    public var weekdayRevenue: [Double]
    /// Насколько день обычно отличается от ожидаемого (стандартное отклонение), €.
    public var daySpread: Double
    /// По скольким дням посчитано: чем меньше, тем меньше веры среднему.
    public var sampleCount: Int
    /// Праздник — такая доля обычного дня недели: по прошедшим праздникам в истории.
    /// `nil` — праздников в истории ещё не было (и модели прежних версий): `defaultHolidayFactor`.
    public var holidayFactor: Double?
    /// Темп: последние `paceDays` обычных дней ÷ ожидаемое по дням недели. Семестр кончается — точки продают
    /// меньше, чем в среднем за 8 недель, ещё до праздников. `nil` — 1.
    public var pace: Double?
    /// Насколько каникулы лучше или хуже ожидаемых долей (`breakShare`), по уже прошедшим дням каникул. `nil` — 1.
    public var breakScale: Double?
    /// Доля рабочего дня, проданная к началу каждого часа (`DayCurve`, 25 чисел). `nil` — часов мало: сегодня ждём до обычного дня.
    public var dayCurve: [Double]?
    /// Доли частей учебного года от дня семестра (`SeasonShares`), индекс — `SchoolPhase.rawValue`. С ними
    /// `weekdayRevenue` — день семестра. `nil` — прошлых месяцев мало: поправки на сезон нет.
    public var phaseShares: [Double]?

    /// Сколько последних дней истории смотреть.
    public static let windowDays = 56
    /// Меньше дней с данными — модели нет, прогноз берёт среднее за месяц.
    public static let minDays = 7
    /// Сколько дней одного дня недели нужно, чтобы верить его среднему: меньше — среднее
    /// подтягивается к общему среднему за окно.
    static let weekdayWeight = 3.0
    /// В праздник, пока в истории праздников нет, ждём столько от обычного дня: точки почти ничего не продают.
    public static let defaultHolidayFactor = 0.1
    /// По скольким последним обычным дням считать темп и сколько средних дней «за то, что темп прежний».
    static let paceDays = 10
    static let paceWeight = 4.0
    /// Каникулы, пока своих данных мало: до 24 декабря — такая доля обычного дня, после 26-го — вдвое меньше.
    /// Первое — по первому понедельнику каникул 2026 года, второе — оценка: данных за эти дни ещё нет.
    static let breakShareBefore = 0.35
    static let breakShareAfter = 0.175
    /// Сколько «ожидаемых» дней каникул добавлять к своим: один необычный день не должен всё решать.
    static let breakWeight = 2.0
    /// Праздников в истории смотрим за этот срок (их мало, окна в 8 недель не хватает).
    static let holidayWindowDays = 400

    public init(weekdayRevenue: [Double], daySpread: Double, sampleCount: Int, holidayFactor: Double? = nil,
                pace: Double? = nil, breakScale: Double? = nil, dayCurve: [Double]? = nil, phaseShares: [Double]? = nil) {
        self.weekdayRevenue = weekdayRevenue
        self.daySpread = daySpread
        self.sampleCount = sampleCount
        self.holidayFactor = holidayFactor
        self.pace = pace
        self.breakScale = breakScale
        self.dayCurve = dayCurve
        self.phaseShares = phaseShares
    }

    /// Модель по дням до `today` (сам сегодняшний день не полный — не берём). `nil` — мало истории.
    /// Праздники `holidays` и каникулы в средние дней недели не идут: по ним считаются `holidayFactor` и `breakScale`.
    /// `hours` — продажи по часам для `dayCurve`, `monthCups` — чашки прошлых месяцев для `phaseShares`.
    public static func make(days: [DayKey: DayRecord], hours: [DayKey: DayHours] = [:], monthCups: [MonthKey: Int] = [:], today: DayKey,
                            holidays: HolidayCountry? = nil, calendar: Calendar = .current) -> ForecastModel? {
        let start = today.adding(days: -windowDays, calendar: calendar)
        let isHoliday = { (day: DayKey) in holidays?.isHoliday(day, calendar: calendar) ?? false }
        let isBreak = { (day: DayKey) in holidays != nil && HolidayCountry.isWinterBreak(day, calendar: calendar) }
        var samples = days.filter { $0.key >= start && $0.key < today && !isHoliday($0.key) && !isBreak($0.key) }
            .sorted { $0.key < $1.key }
            .map { Sample(day: $0.key, weekday: calendar.component(.weekday, from: $0.key.date(calendar)), revenue: $0.value.revenue) }
        guard samples.count >= minDays else { return nil }
        // Сезон: доли по прошлым месяцам, а дни окна приводим к дням семестра — дальше всё считается без сезона.
        let shares = holidays.flatMap {
            SeasonShares.make(monthCups: monthCups, weekdays: weekdayMeans(samples), today: today, holidays: $0, calendar: calendar)
        }
        if let shares {
            for index in samples.indices {
                samples[index].revenue /= shares[SchoolPhase.of(samples[index].day, calendar: calendar).rawValue]
            }
        }
        let mean = samples.reduce(0) { $0 + $1.revenue } / Double(samples.count)
        let weekday = weekdayMeans(samples)
        let squares = samples.reduce(0) { sum, sample in
            let delta = sample.revenue - weekday[sample.weekday - 1]
            return sum + delta * delta
        }
        let spread = (squares / Double(samples.count - 1)).squareRoot()
        var model = ForecastModel(weekdayRevenue: weekday, daySpread: spread, sampleCount: samples.count)
        model.phaseShares = shares
        model.dayCurve = DayCurve.make(hours: hours, today: today, holidays: holidays, calendar: calendar)
        // Темп: последние обычные дни против ожидаемых.
        let recent = samples.suffix(paceDays)
        let base = mean * paceWeight
        let expected = recent.reduce(base) { $0 + weekday[$1.weekday - 1] }
        if expected > 0 { model.pace = recent.reduce(base) { $0 + $1.revenue } / expected }
        // Доля праздника: выручка в прошедшие праздники ÷ обычная для их дня недели.
        let holidayStart = today.adding(days: -holidayWindowDays, calendar: calendar)
        // Только праздники в будни: в выходной точки и так почти не продают, и такой праздник выглядел бы обычным днём.
        let ratios = days.filter { $0.key >= holidayStart && $0.key < today && isHoliday($0.key) }
            .filter { day, _ in (2...6).contains(calendar.component(.weekday, from: day.date(calendar))) }
            .compactMap { day, record -> Double? in
                let usual = model.weekdayExpected(on: day, calendar: calendar) * model.phaseShare(on: day, calendar: calendar)
                return usual > 0 ? record.revenue / usual : nil
            }
        if !ratios.isEmpty {
            model.holidayFactor = min(max(ratios.reduce(0, +) / Double(ratios.count), 0), 1.5)
        }
        // Каникулы: во сколько раз прошедшие дни лучше или хуже ожидаемых долей.
        let scales = days.filter { $0.key >= holidayStart && $0.key < today && isBreak($0.key) && !isHoliday($0.key) }
            .compactMap { day, record -> Double? in
                let usual = model.weekdayExpected(on: day, calendar: calendar) * breakShare(day)
                return usual > 0 ? record.revenue / usual : nil
            }
        if !scales.isEmpty {
            model.breakScale = min((scales.reduce(0, +) + breakWeight) / (Double(scales.count) + breakWeight), 3)
        }
        return model
    }

    private struct Sample {
        var day: DayKey
        var weekday: Int
        var revenue: Double
    }

    /// Средняя выручка по дням недели. Мало дней — доверяем им частично: недостающие «дни» — общее среднее.
    private static func weekdayMeans(_ samples: [Sample]) -> [Double] {
        let mean = samples.reduce(0) { $0 + $1.revenue } / Double(max(samples.count, 1))
        return (1...7).map { weekday in
            let values = samples.filter { $0.weekday == weekday }.map(\.revenue)
            let missing = max(0, weekdayWeight - Double(values.count))
            return (values.reduce(0, +) + mean * missing) / (Double(values.count) + missing)
        }
    }

    /// Доля дня по части учебного года: семестр — 1, нет данных о сезонах — тоже 1.
    func phaseShare(on day: DayKey, calendar: Calendar) -> Double {
        guard let phaseShares, phaseShares.count == SchoolPhase.allCases.count else { return 1 }
        return phaseShares[SchoolPhase.of(day, calendar: calendar).rawValue]
    }

    /// Ожидаемая доля обычного дня в день каникул.
    static func breakShare(_ day: DayKey) -> Double {
        day.month == 12 && day.day < 24 ? breakShareBefore : breakShareAfter
    }

    /// Обычная выручка этого дня недели (без поправки на темп и праздник).
    func weekdayExpected(on day: DayKey, calendar: Calendar) -> Double {
        weekdayRevenue[(calendar.component(.weekday, from: day.date(calendar)) - 1) % 7]
    }

    /// Доля обычного дня недели: праздник страны `holidays`, каникулы или обычный день в текущем темпе.
    func dayShare(on day: DayKey, holidays: HolidayCountry?, calendar: Calendar) -> Double {
        guard let holidays else { return pace ?? 1 }
        if holidays.isHoliday(day, calendar: calendar) {
            return (holidayFactor ?? Self.defaultHolidayFactor) * phaseShare(on: day, calendar: calendar)
        }
        if HolidayCountry.isWinterBreak(day, calendar: calendar) { return Self.breakShare(day) * (breakScale ?? 1) }
        return (pace ?? 1) * phaseShare(on: day, calendar: calendar)
    }

    /// Ожидаемая выручка дня: в праздник и на каникулах — доля обычного дня.
    public func expectedRevenue(on day: DayKey, holidays: HolidayCountry? = nil, calendar: Calendar = .current) -> Double {
        weekdayExpected(on: day, calendar: calendar) * dayShare(on: day, holidays: holidays, calendar: calendar)
    }
}

/// Прогноз на конец месяца: ожидаемая выручка и ваша прибыль, диапазон — где итог будет примерно в 4 месяцах из 5.
public struct ProfitForecast: Codable, Equatable, Sendable {
    /// Ожидаемая выручка точки за месяц, €.
    public var revenue: Double
    /// Ожидаемая ваша прибыль за месяц, €.
    public var share: Double
    /// Разброс вашей прибыли (стандартное отклонение), €.
    public var shareSpread: Double

    /// Ширина диапазона в разбросах: 80% нормального распределения.
    public static let rangeWidth = 1.28

    public init(revenue: Double, share: Double, shareSpread: Double) {
        self.revenue = revenue
        self.share = share
        self.shareSpread = shareSpread
    }

    public var low: Double { ProfitFormula.cents(share - Self.rangeWidth * shareSpread) }
    public var high: Double { ProfitFormula.cents(share + Self.rangeWidth * shareSpread) }

    /// Чем, скорее всего, кончится месяц: минус в середине месяца — норма, важен минус в прогнозе.
    public enum Outlook: Equatable, Sendable {
        /// Прогноз — ноль или плюс.
        case profit
        /// Прогноз в минусе, но диапазон заходит в плюс.
        case likelyLoss
        /// В минусе весь диапазон.
        case loss
    }

    public var outlook: Outlook {
        guard share < 0 else { return .profit }
        return high < 0 ? .loss : .likelyLoss
    }
}

/// Прогноз вашей прибыли на конец месяца.
///
///     выручка к концу месяца = выручка за месяц на сейчас
///                            + сколько ещё ждём сегодня (по ходу дня, `DayCurve.rest`; пока часов мало —
///                              обычный такой день недели − уже за сегодня, не меньше 0)
///                            + обычная выручка каждого оставшегося дня (по его дню недели и темпу последних дней)
///     прибыль = по той же формуле с порогом (`ProfitFormula`)
///
/// Обычный день — из `ForecastModel` (8 недель истории). Пока истории мало — средняя выручка дня
/// за прошедшие дни этого месяца, а в первые дни месяца — за прошлый месяц.
/// Праздники Чехии и Словакии (`HolidayCountry`, по валюте точки) — малая доля обычного дня
/// (по прошедшим праздникам в истории, пока их нет — 10%), и в средних они считаются этой долей дня.
/// Рождественские каникулы (`HolidayCountry.isWinterBreak`) — тоже доля обычного дня (`ForecastModel.breakShare`).
/// Сессия, лето и начало сентября (`SchoolPhase`) — доля дня семестра, своя у каждой точки (`SeasonShares`).
/// Разброс выручки к концу месяца складывается из трёх частей: дни случайно выше или ниже обычного,
/// неточное «обычно» (мало дней в истории) и сдвиги, которых модель не видит (праздники, погода) — 5% оставшейся выручки,
/// для другой части учебного года — 12%, а на каникулах, где своих данных почти нет, — 50%.
/// Формула линейна по выручке, поэтому разброс прибыли = разброс выручки × коэффициент × ваш %.
public enum Forecast {
    /// Без модели среднее за месяц берём, когда прошло хотя бы столько полных дней.
    static let minMonthDays = 3
    /// Без модели разброс дня — такая доля средней выручки дня.
    static let fallbackSpread = 0.3
    /// Сдвиг, которого модель не видит, — доля ожидаемой оставшейся выручки.
    static let driftShare = 0.05
    /// То же для дней другой части учебного года, чем сегодня: на 11 прошлых месяцах средняя ошибка была около 9%.
    static let seasonDriftShare = 0.12
    /// То же для дней рождественских каникул: доли там — оценка.
    static let breakDriftShare = 0.5

    /// `asOf` — когда получены продажи (`nil` — сейчас): без сети время идёт, а продажи стоят,
    /// и по часам «сейчас» день выглядел бы слабым.
    public static func point(
        model: ForecastModel?,
        monthRevenue: Double,
        todayRevenue: Double?,
        lastMonthRevenue: Double?,
        params: ProfitParams,
        holidays: HolidayCountry? = nil,
        now: Date,
        asOf: Date? = nil,
        calendar: Calendar = .current
    ) -> ProfitForecast? {
        let today = DayKey(now, calendar: calendar)
        let lastDay = today.monthKey.lastDay(calendar)
        let daysLeft = today.days(to: lastDay, calendar: calendar)
        let todayRevenue = max(todayRevenue ?? 0, 0)

        let expected: (DayKey) -> Double
        let spread: Double
        let samples: Int
        // Сколько «обычных дней» в днях: праздник и каникулы — только доля дня.
        let shares = model ?? ForecastModel(weekdayRevenue: [], daySpread: 0, sampleCount: 0)
        let weight = { (day: DayKey) in shares.dayShare(on: day, holidays: holidays, calendar: calendar) }
        let isBreak = { (day: DayKey) in holidays != nil && HolidayCountry.isWinterBreak(day, calendar: calendar) }
        if let model {
            expected = { model.expectedRevenue(on: $0, holidays: holidays, calendar: calendar) }
            spread = model.daySpread
            samples = model.sampleCount
        } else {
            /// Дни месяца до `last` включительно в «обычных днях».
            func weightedDays(_ month: MonthKey, through last: Int) -> Double {
                (0..<max(last, 0)).reduce(0) { $0 + weight(month.firstDay.adding(days: $1, calendar: calendar)) }
            }
            let pastDays = today.day - 1
            let average: Double
            if pastDays >= minMonthDays {
                average = max(monthRevenue - todayRevenue, 0) / max(weightedDays(today.monthKey, through: pastDays), 1)
                samples = pastDays
            } else if let lastMonthRevenue, lastMonthRevenue > 0 {
                let previous = today.monthKey.previous
                samples = previous.lastDay(calendar).day
                average = lastMonthRevenue / max(weightedDays(previous, through: samples), 1)
            } else {
                return nil
            }
            expected = { average * weight($0) }
            spread = average * fallbackSpread
        }

        let soldAt = asOf ?? now
        // По ходу дня — только в рабочий день, не праздник, и если продажи получены сегодня.
        let isHoliday = holidays?.isHoliday(today, calendar: calendar) ?? false
        let shareNow: Double? = model?.dayCurve.flatMap { curve in
            guard !isHoliday, DayCurve.isWorkday(today, calendar: calendar), DayKey(soldAt, calendar: calendar) == today else { return nil }
            return DayCurve.share(curve, at: soldAt, calendar: calendar)
        }
        let restToday: Double
        // Неизвестная часть сегодняшнего дня: по часам — непроданная доля, без них — половина, если он ещё идёт.
        let unknownToday: Double
        if let shareNow {
            restToday = DayCurve.rest(expected: expected(today), sold: todayRevenue, share: shareNow)
            unknownToday = 1 - shareNow
        } else {
            restToday = max(expected(today) - todayRevenue, 0)
            unknownToday = restToday > 0 ? 0.5 : 0
        }
        // Неизвестных дней: оставшиеся целиком и часть сегодняшнего. Слабый день и разброс даёт меньше.
        var unknownDays = unknownToday * weight(today)
        var squaredDays = unknownToday * weight(today) * weight(today)
        var rest = restToday
        var breakRest = isBreak(today) ? restToday : 0
        var seasonRest = 0.0
        let phase = SchoolPhase.of(today, calendar: calendar)
        let isOtherSeason = { (day: DayKey) in model?.phaseShares != nil && SchoolPhase.of(day, calendar: calendar) != phase }
        var day = today
        for _ in 0..<max(daysLeft, 0) {
            day = day.adding(days: 1, calendar: calendar)
            rest += expected(day)
            if isBreak(day) {
                breakRest += expected(day)
            } else if isOtherSeason(day) {
                seasonRest += expected(day)
            }
            unknownDays += weight(day)
            squaredDays += weight(day) * weight(day)
        }
        let revenue = monthRevenue + rest
        let daily = spread * spread * squaredDays
        let mean = spread * unknownDays / Double(max(samples, 1)).squareRoot()
        let drift = driftShare * (rest - breakRest - seasonRest) + seasonDriftShare * seasonRest + breakDriftShare * breakRest
        let revenueSpread = (daily + mean * mean + drift * drift).squareRoot()
        let share = params.estimate(monthRevenue: revenue).share
        let shareSpread = revenueSpread * params.coefficient * params.sharePercent / 100
        return ProfitForecast(revenue: revenue, share: share, shareSpread: shareSpread)
    }

    /// Итог по точкам: прибыль складывается, разбросы — как независимые (корень из суммы квадратов).
    public static func total(_ forecasts: [ProfitForecast]) -> ProfitForecast? {
        guard !forecasts.isEmpty else { return nil }
        let share = ProfitFormula.cents(forecasts.reduce(0) { $0 + $1.share })
        let spread = forecasts.reduce(0) { $0 + $1.shareSpread * $1.shareSpread }.squareRoot()
        return ProfitForecast(revenue: forecasts.reduce(0) { $0 + $1.revenue }, share: share, shareSpread: spread)
    }
}
