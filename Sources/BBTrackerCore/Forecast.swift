import Foundation

/// Чего ждать от точки в обычный день: средняя выручка по дням недели за последние 8 недель
/// истории (без праздников) и разброс дней вокруг неё, а в праздник — какая доля обычного дня. Строится из истории приложения (`ForecastModel.make`);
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

    /// Сколько последних дней истории смотреть.
    public static let windowDays = 56
    /// Меньше дней с данными — модели нет, прогноз берёт среднее за месяц.
    public static let minDays = 7
    /// Сколько дней одного дня недели нужно, чтобы верить его среднему: меньше — среднее
    /// подтягивается к общему среднему за окно.
    static let weekdayWeight = 3.0
    /// В праздник, пока в истории праздников нет, ждём столько от обычного дня: точки почти ничего не продают.
    public static let defaultHolidayFactor = 0.1
    /// Праздников в истории смотрим за этот срок (их мало, окна в 8 недель не хватает).
    static let holidayWindowDays = 400

    public init(weekdayRevenue: [Double], daySpread: Double, sampleCount: Int, holidayFactor: Double? = nil) {
        self.weekdayRevenue = weekdayRevenue
        self.daySpread = daySpread
        self.sampleCount = sampleCount
        self.holidayFactor = holidayFactor
    }

    /// Модель по дням до `today` (сам сегодняшний день не полный — не берём). `nil` — мало истории.
    /// Праздники `holidays` в средние дней недели не идут: по ним считается `holidayFactor`.
    public static func make(days: [DayKey: DayRecord], today: DayKey, holidays: HolidayCountry? = nil,
                            calendar: Calendar = .current) -> ForecastModel? {
        let start = today.adding(days: -windowDays, calendar: calendar)
        let isHoliday = { (day: DayKey) in holidays?.isHoliday(day, calendar: calendar) ?? false }
        let samples = days.filter { $0.key >= start && $0.key < today && !isHoliday($0.key) }
            .map { (weekday: calendar.component(.weekday, from: $0.key.date(calendar)), revenue: $0.value.revenue) }
        guard samples.count >= minDays else { return nil }
        let mean = samples.reduce(0) { $0 + $1.revenue } / Double(samples.count)
        var weekday = [Double](repeating: mean, count: 7)
        for index in 0..<7 {
            let values = samples.filter { $0.weekday == index + 1 }.map(\.revenue)
            // Мало дней — доверяем им частично: недостающие «дни» — общее среднее.
            let missing = max(0, weekdayWeight - Double(values.count))
            weekday[index] = (values.reduce(0, +) + mean * missing) / (Double(values.count) + missing)
        }
        let squares = samples.reduce(0) { sum, sample in
            let delta = sample.revenue - weekday[sample.weekday - 1]
            return sum + delta * delta
        }
        let spread = (squares / Double(samples.count - 1)).squareRoot()
        var model = ForecastModel(weekdayRevenue: weekday, daySpread: spread, sampleCount: samples.count)
        // Доля праздника: выручка в прошедшие праздники ÷ обычная для их дня недели.
        let holidayStart = today.adding(days: -holidayWindowDays, calendar: calendar)
        let ratios = days.filter { $0.key >= holidayStart && $0.key < today && isHoliday($0.key) }
            .compactMap { day, record -> Double? in
                let usual = model.weekdayExpected(on: day, calendar: calendar)
                return usual > 0 ? record.revenue / usual : nil
            }
        if !ratios.isEmpty {
            model.holidayFactor = min(max(ratios.reduce(0, +) / Double(ratios.count), 0), 1.5)
        }
        return model
    }

    /// Обычная выручка этого дня недели (без поправки на праздник).
    func weekdayExpected(on day: DayKey, calendar: Calendar) -> Double {
        weekdayRevenue[(calendar.component(.weekday, from: day.date(calendar)) - 1) % 7]
    }

    /// Ожидаемая выручка дня: в праздник страны `holidays` — доля обычного дня.
    public func expectedRevenue(on day: DayKey, holidays: HolidayCountry? = nil, calendar: Calendar = .current) -> Double {
        let usual = weekdayExpected(on: day, calendar: calendar)
        guard let holidays, holidays.isHoliday(day, calendar: calendar) else { return usual }
        return usual * (holidayFactor ?? Self.defaultHolidayFactor)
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
}

/// Прогноз вашей прибыли на конец месяца.
///
///     выручка к концу месяца = выручка за месяц на сейчас
///                            + сколько ещё ждём сегодня (обычный такой день недели − уже за сегодня, не меньше 0)
///                            + обычная выручка каждого оставшегося дня (по его дню недели)
///     прибыль = по той же формуле с порогом (`ProfitFormula`)
///
/// Обычный день — из `ForecastModel` (8 недель истории). Пока истории мало — средняя выручка дня
/// за прошедшие дни этого месяца, а в первые дни месяца — за прошлый месяц.
/// Праздники Чехии и Словакии (`HolidayCountry`, по валюте точки) — малая доля обычного дня
/// (по прошедшим праздникам в истории, пока их нет — 10%), и в средних они считаются этой долей дня.
/// Разброс выручки к концу месяца складывается из трёх частей: дни случайно выше или ниже обычного,
/// неточное «обычно» (мало дней в истории) и сдвиги, которых модель не видит (праздники, погода) — 5% оставшейся выручки.
/// Формула линейна по выручке, поэтому разброс прибыли = разброс выручки × коэффициент × ваш %.
public enum Forecast {
    /// Без модели среднее за месяц берём, когда прошло хотя бы столько полных дней.
    static let minMonthDays = 3
    /// Без модели разброс дня — такая доля средней выручки дня.
    static let fallbackSpread = 0.3
    /// Сдвиг, которого модель не видит, — доля ожидаемой оставшейся выручки.
    static let driftShare = 0.05

    public static func point(
        model: ForecastModel?,
        monthRevenue: Double,
        todayRevenue: Double?,
        lastMonthRevenue: Double?,
        params: ProfitParams,
        holidays: HolidayCountry? = nil,
        now: Date,
        calendar: Calendar = .current
    ) -> ProfitForecast? {
        let today = DayKey(now, calendar: calendar)
        let lastDay = today.monthKey.lastDay(calendar)
        let daysLeft = today.days(to: lastDay, calendar: calendar)
        let todayRevenue = max(todayRevenue ?? 0, 0)

        let expected: (DayKey) -> Double
        let spread: Double
        let samples: Int
        // Сколько «обычных дней» в днях: праздник — только доля дня.
        let holidayFactor = model?.holidayFactor ?? ForecastModel.defaultHolidayFactor
        let weight = { (day: DayKey) -> Double in
            (holidays?.isHoliday(day, calendar: calendar) ?? false) ? holidayFactor : 1
        }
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

        let restToday = max(expected(today) - todayRevenue, 0)
        var rest = restToday
        var day = today
        for _ in 0..<max(daysLeft, 0) {
            day = day.adding(days: 1, calendar: calendar)
            rest += expected(day)
        }
        let revenue = monthRevenue + rest
        // Неизвестных дней: оставшиеся целиком и половина сегодняшнего, если он ещё идёт.
        let unknownDays = Double(max(daysLeft, 0)) + (restToday > 0 ? 0.5 : 0)
        let daily = spread * spread * unknownDays
        let mean = spread * unknownDays / Double(max(samples, 1)).squareRoot()
        let drift = driftShare * rest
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
