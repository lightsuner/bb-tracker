import Combine
import Foundation

/// Выручку не в евро не пересчитать: курсы ЕЦБ не загрузились (`ratesLoaded == false`) или в них нет валюты.
public enum RatesError: Error, Equatable, Sendable {
    case missing(currency: String, ratesLoaded: Bool)
}

/// Выручка Credit Card и число продаж (≈ чашек) за период.
public struct PeriodSales: Equatable, Sendable {
    public var revenue: Double
    public var cups: Int

    public init(revenue: Double, cups: Int) {
        self.revenue = revenue
        self.cups = cups
    }
}

/// Снимок по одной точке после обновления.
public struct PointSnapshot: Equatable, Sendable {
    public var machines: MachineStatus
    /// Все периоды виджета 53 в евро.
    public var periods: [SalesPeriod: PeriodSales]
    /// Валюты выручки (если не только EUR — подпись «пересчитано по ЕЦБ»).
    public var currencies: [String]
    public var estimate: ProfitEstimate
    /// Прирост прибыли за сегодня: выручка за сегодня × коэффициент (× ваш %); `nil`, если MoMa не дал «сегодня».
    public var todayGain: ProfitGain?

    public var today: PeriodSales? { periods[.today] }
    public var thisMonth: PeriodSales? { periods[.thisMonth] }

    /// Собирает снимок из ответа MoMa: суммы всех валют в евро, прибыль по формуле.
    public static func make(
        point: CoffeePoint,
        data: DashboardData,
        rates: ExchangeRates?,
        coefficient: Double? = nil
    ) throws -> PointSnapshot {
        var periods: [SalesPeriod: PeriodSales] = [:]
        for period in SalesPeriod.allCases {
            let revenue = try data.sales.totalEUR(period) { amount, currency in
                if currency == "EUR" { return amount }
                guard let rates else { throw RatesError.missing(currency: currency, ratesLoaded: false) }
                guard let value = rates.toEUR(amount, currency: currency) else {
                    throw RatesError.missing(currency: currency, ratesLoaded: true)
                }
                return value
            }
            if let revenue {
                periods[period] = PeriodSales(revenue: revenue, cups: data.sales.transactions(period))
            }
        }

        let thisMonth = periods[.thisMonth]?.revenue ?? 0
        let coefficient = coefficient ?? point.coefficient
        return PointSnapshot(
            machines: data.machines,
            periods: periods,
            currencies: data.sales.currencies,
            estimate: ProfitEstimator.estimate(
                revenueThisMonth: thisMonth,
                threshold: point.threshold,
                sharePercent: point.sharePercent,
                coefficient: coefficient
            ),
            todayGain: periods[.today].map {
                ProfitFormula.dayGain(revenue: $0.revenue, coefficient: coefficient, percent: point.sharePercent)
            }
        )
    }
}

public enum PointState: Equatable, Sendable {
    case loading
    case ok(PointSnapshot)
    /// Ошибка для человека (`UserError.message`) и подробности под «Подробнее».
    case failed(UserError)
}

/// Состояние входа для индикатора в настройках.
public enum AuthStatus: Equatable, Sendable {
    /// Нет логина или пароля.
    case noCredentials
    /// Ещё не проверяли (или нет сети).
    case unknown
    case ok
    case rejected(UserError)
}

/// Обновляет все точки раз в 5 минут и считает итог.
@MainActor
public final class Dashboard: ObservableObject {
    public struct Configuration: Sendable {
        public var refreshInterval: TimeInterval
        public var baseURL: URL
        public var session: URLSession
        public var ratesURL: URL
        /// Запускать таймер и первое обновление сразу (в тестах — нет).
        public var autoRefresh: Bool
        public var logTiming: Bool
        /// Где помнить рабочий вариант входа в MoMa (в тестах — свои настройки).
        public var routes: SignInRouteMemory
        /// Язык из `BBTRACKER_LANGUAGE` (en, ru) — только в тестовых режимах: снимки экрана и UI-тесты.
        public var language: AppLanguage?
        /// Доля месяца для тестовых данных (`BBTRACKER_MOCK_DAY`) — для снимков экрана в любой день месяца; `nil` — как сейчас.
        public var mockMonthFraction: Double?
        /// «Сейчас» для тестовых данных и истории (`BBTRACKER_MOCK_DAY` — конец этого дня); `nil` — как сейчас.
        public var mockNow: Date?
        /// Период аналитики для снимка экрана (`BBTRACKER_ANALYTICS_PERIOD`) — только в тестовых режимах.
        public var analyticsPreset: AnalyticsPreset?

        public init(
            refreshInterval: TimeInterval = 300,
            baseURL: URL = MoMaClient.defaultBaseURL,
            session: URLSession = Dashboard.makeSession(),
            ratesURL: URL = ExchangeRateService.url,
            autoRefresh: Bool = true,
            logTiming: Bool = false,
            routes: SignInRouteMemory = .shared,
            language: AppLanguage? = nil,
            mockMonthFraction: Double? = nil,
            mockNow: Date? = nil,
            analyticsPreset: AnalyticsPreset? = nil
        ) {
            self.refreshInterval = refreshInterval
            self.baseURL = baseURL
            self.session = session
            self.ratesURL = ratesURL
            self.autoRefresh = autoRefresh
            self.logTiming = logTiming
            self.routes = routes
            self.language = language
            self.mockMonthFraction = mockMonthFraction
            self.mockNow = mockNow
            self.analyticsPreset = analyticsPreset
        }

        /// Из переменных окружения (только для проверок):
        /// `BBTRACKER_BASE_URL` — тестовый сервер, только на этом компьютере (127.0.0.1, localhost, ::1);
        /// `BBTRACKER_REFRESH_SECONDS` — работает только вместе с тестовым сервером или `BBTRACKER_MOCK=1`;
        /// `BBTRACKER_LOG_TIMING=1`; `BBTRACKER_LANGUAGE` — язык интерфейса, только в тестовых режимах;
        /// `BBTRACKER_MOCK_DAY` — день текущего месяца для тестовых данных, только с `BBTRACKER_MOCK=1`. Чужой адрес или частое обновление настоящего MoMa так не подставить.
        public static func fromEnvironment(_ env: [String: String] = ProcessInfo.processInfo.environment) -> Configuration {
            let testServer = testServerURL(env)
            let testMode = testServer != nil || env["BBTRACKER_MOCK"] == "1"
            let mockDay = env["BBTRACKER_MOCK"] == "1" ? env["BBTRACKER_MOCK_DAY"].flatMap(Int.init) : nil
            let interval = testMode ? env["BBTRACKER_REFRESH_SECONDS"].flatMap(TimeInterval.init).flatMap { $0 > 0 ? $0 : nil } : nil
            return Configuration(
                refreshInterval: interval ?? 300,
                baseURL: testServer ?? MoMaClient.defaultBaseURL,
                logTiming: env["BBTRACKER_LOG_TIMING"] == "1",
                language: testMode ? env["BBTRACKER_LANGUAGE"].flatMap(AppLanguage.init(rawValue:)) : nil,
                mockMonthFraction: mockDay.flatMap { mockMonthFraction(day: $0) },
                mockNow: mockDay.flatMap { mockNow(day: $0) },
                analyticsPreset: testMode ? env["BBTRACKER_ANALYTICS_PERIOD"].flatMap(AnalyticsPreset.init(rawValue:)) : nil
            )
        }

        /// Доля текущего месяца к концу дня `day` (1…число дней в месяце), иначе `nil`.
        public static func mockMonthFraction(day: Int, now: Date = Date(), calendar: Calendar = .current) -> Double? {
            guard let days = calendar.range(of: .day, in: .month, for: now)?.count, (1...days).contains(day) else { return nil }
            return Double(day) / Double(days)
        }

        /// Вечер дня `day` текущего месяца (20:00) — «сейчас» для тестовых данных; другой день — `nil`.
        public static func mockNow(day: Int, now: Date = Date(), calendar: Calendar = .current) -> Date? {
            guard mockMonthFraction(day: day, now: now, calendar: calendar) != nil else { return nil }
            var components = calendar.dateComponents([.year, .month], from: now)
            components.day = day
            components.hour = 20
            return calendar.date(from: components)
        }

        /// Адрес тестового сервера из `BBTRACKER_BASE_URL`, только если он на этом компьютере; иначе `nil`.
        public static func testServerURL(_ env: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
            guard let raw = env["BBTRACKER_BASE_URL"], let url = URL(string: raw),
                  let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
                  let host = url.host?.lowercased(), ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host) else { return nil }
            return url
        }
    }

    /// Своя сессия без кэша ответов на диске и в памяти: данные всегда свежие, память не растёт.
    public nonisolated static func makeSession(requestTimeout: TimeInterval = 20, resourceTimeout: TimeInterval = 60) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = resourceTimeout
        configuration.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: configuration)
    }

    @Published public private(set) var states: [UUID: PointState] = [:]
    @Published public private(set) var lastSnapshots: [UUID: PointSnapshot] = [:]
    @Published public private(set) var auth: [UUID: AuthStatus] = [:]
    @Published public private(set) var isRefreshing = false
    @Published public private(set) var lastRefresh: Date?
    /// Дата курса ЕЦБ, если выручка не только в евро.
    @Published public private(set) var ratesDate: String?
    /// «Курс ЕЦБ на …» на текущем языке.
    public var ratesNote: String? { ratesDate.map { L.ecbRate(date: $0) } }

    public let store: PointStore
    /// История по дням и месяцам (в виджете — нет).
    public let history: HistoryStore?
    /// Обычный день каждой точки для прогноза (`ForecastModel`): из истории, а в виджете — готовые из `WidgetSettings`.
    public private(set) var forecastModels: [UUID: ForecastModel]
    public let isMock: Bool
    public let configuration: Configuration
    private let rates: ExchangeRateService
    private var clients: [UUID: (signature: String, client: MoMaClient)] = [:]
    /// Когда получен снимок точки: прогнозу нужно время продаж, а не «сейчас».
    private var snapshotDates: [UUID: Date] = [:]
    /// Когда последний раз просили продажи по часам (и неудачно тоже — не долбим сервер).
    private var hourlyRequests: [UUID: Date] = [:]
    /// Последние модели прогноза и данные, по которым они посчитаны.
    private var forecastCache: [UUID: (inputs: ForecastInputs, model: ForecastModel?)] = [:]
    /// В какой день последний раз просили продажи по дням.
    private var dailyRequests: [UUID: DayKey] = [:]
    private var refreshAgain = false
    private var timer: Timer?
    /// Пауза, пока Mac спит или экран выключен: не ходим в сеть впустую.
    public private(set) var isPaused = false
    private var storeObserver: AnyCancellable?
    private var recalculateObserver: AnyCancellable?

    public init(store: PointStore, isMock: Bool = false, configuration: Configuration = .fromEnvironment(), history: HistoryStore? = nil,
                forecastModels: [UUID: ForecastModel] = [:]) {
        self.store = store
        self.history = history
        self.forecastModels = forecastModels
        self.isMock = isMock
        self.configuration = configuration
        self.rates = ExchangeRateService(url: configuration.ratesURL, session: configuration.session)
        updateForecastModels()
        // Поменяли коэффициент, порог или % точки — сразу пересчитываем без запросов к MoMa.
        recalculateObserver = store.$points
            .dropFirst()
            .sink { [weak self] points in self?.recalculate(points) }
        guard configuration.autoRefresh else { return }
        // Изменили точки в настройках — обновляем. Не вручную: правка порога или порядка
        // не должна снимать отказ во входе (новый пароль или логин снимает его в `PointStore.upsert`).
        storeObserver = store.$points
            .dropFirst()
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in Task { await self?.refresh(manual: false) } }
        let timer = Timer(timeInterval: configuration.refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.isPaused else { return }
                await self.refresh(manual: false)
            }
        }
        // Допуск 10%: macOS объединяет пробуждения с другими задачами и экономит энергию.
        timer.tolerance = configuration.refreshInterval * 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Запуск — автоматическое обновление: точки с отказом во входе (`PointStore.rejectedSignIn`)
        // не трогаем, пока пользователь не нажмёт «Обновить» или не сменит пароль.
        Task { await refresh(manual: false) }
    }

    /// «Сейчас» для истории и аналитики (в тестовом режиме с `BBTRACKER_MOCK_DAY` — заданный день).
    public var now: Date { configuration.mockNow ?? Date() }

    // MARK: - Сон и пробуждение

    /// Mac засыпает или гаснет экран: автообновление на паузе.
    public func pause() {
        isPaused = true
    }

    /// Mac проснулся: снимаем паузу и обновляем, если данные устарели.
    public func resume() {
        guard isPaused else { return }
        isPaused = false
        let stale = lastRefresh.map { Date().timeIntervalSince($0) >= configuration.refreshInterval } ?? true
        if stale { Task { await refresh(manual: false) } }
    }

    // MARK: - Итоги

    /// Снимки текущих точек: свежий, а если последнее обновление упало — предыдущий удачный.
    public var snapshots: [(CoffeePoint, PointSnapshot)] {
        store.points.compactMap { point in lastSnapshots[point.id].map { (point, $0) } }
    }

    /// Ваша прибыль по всем точкам на текущий момент, с минусами: сумма уже округлённых сумм точек.
    /// Округление до центов убирает хвост сложения (`804,9999…` вместо `805,00`).
    public var totalShare: Double? {
        let s = snapshots
        return s.isEmpty ? nil : ProfitFormula.cents(s.reduce(0) { $0 + $1.1.estimate.share })
    }

    /// Прирост вашей прибыли за сегодня по всем точкам: сумма уже округлённых приростов точек.
    public var totalTodayGain: Double? {
        let gains = snapshots.compactMap { $0.1.todayGain?.share }
        return gains.isEmpty ? nil : ProfitFormula.cents(gains.reduce(0, +))
    }

    /// Прогноз вашей прибыли точки на конец месяца (`Forecast`); `nil` — нет данных или истории для прогноза.
    public func forecast(for point: CoffeePoint) -> ProfitForecast? {
        guard let snapshot = lastSnapshots[point.id] else { return nil }
        return Forecast.point(
            model: forecastModels[point.id],
            monthRevenue: snapshot.estimate.revenue,
            todayRevenue: snapshot.today?.revenue,
            lastMonthRevenue: snapshot.periods[.lastMonth]?.revenue,
            params: ProfitParams(point),
            holidays: HolidayCountry(currencies: snapshot.currencies),
            now: now,
            asOf: snapshotDates[point.id]
        )
    }

    /// Прогноз по всем точкам; `nil`, если хоть у одной точки с данными прогноза нет (неполный итог обманул бы).
    public var totalForecast: ProfitForecast? {
        let forecasts = snapshots.map { forecast(for: $0.0) }
        guard !forecasts.isEmpty, forecasts.allSatisfy({ $0 != nil }) else { return nil }
        return Forecast.total(forecasts.compactMap { $0 })
    }

    private struct ForecastInputs: Equatable {
        var days: [DayKey: DayRecord]
        var hours: [DayKey: DayHours]
        var monthCups: [MonthKey: Int]
        var today: DayKey
        var holidays: HolidayCountry?
    }

    /// Модели прогноза из истории (без истории — остаются готовые, переданные в `init`).
    /// Праздники — по стране точки из валюты её выручки (`snapshots`, до публикации — новые снимки).
    private func updateForecastModels(snapshots: [UUID: PointSnapshot]? = nil) {
        let snapshots = snapshots ?? lastSnapshots
        guard let history else { return }
        let today = DayKey(now)
        var models: [UUID: ForecastModel] = [:]
        for point in store.points {
            guard let past = history.history.points[point.id] else { continue }
            // Модель зависит только от прошлых дней, а обновления идут весь день: без новых данных не пересчитываем.
            let inputs = ForecastInputs(days: past.days.filter { $0.key < today }, hours: past.hours, monthCups: past.monthCups, today: today,
                                        holidays: snapshots[point.id].flatMap { HolidayCountry(currencies: $0.currencies) })
            if forecastCache[point.id]?.inputs != inputs {
                let model = ForecastModel.make(days: inputs.days, hours: inputs.hours, monthCups: inputs.monthCups, today: today,
                                               holidays: inputs.holidays)
                forecastCache[point.id] = (inputs, model)
            }
            models[point.id] = forecastCache[point.id]?.model
        }
        forecastModels = models
    }

    /// Шкала цвета итога: суммы минимумов и максимумов всех точек.
    public var totalScale: MoneyScale { MoneyScale.total(store.points) }

    private func recalculate(_ points: [CoffeePoint]) {
        var newSnapshots = lastSnapshots
        var newStates = states
        for point in points {
            guard var snapshot = newSnapshots[point.id] else { continue }
            snapshot.estimate = ProfitEstimator.estimate(
                revenueThisMonth: snapshot.estimate.revenue,
                threshold: point.threshold,
                sharePercent: point.sharePercent,
                coefficient: point.coefficient
            )
            snapshot.todayGain = snapshot.today.map {
                ProfitFormula.dayGain(revenue: $0.revenue, coefficient: point.coefficient, percent: point.sharePercent)
            }
            newSnapshots[point.id] = snapshot
            if case .ok = newStates[point.id] { newStates[point.id] = .ok(snapshot) }
        }
        if newSnapshots != lastSnapshots { lastSnapshots = newSnapshots }
        if newStates != states { states = newStates }
    }

    public func authStatus(for point: CoffeePoint) -> AuthStatus {
        if isMock { return .ok }
        if point.username.isEmpty || !store.hasPassword(for: point.id) {
            return .noCredentials
        }
        return auth[point.id] ?? .unknown
    }

    // MARK: - Обновление

    /// `manual` — по кнопке или после изменения точек: снимает блокировку после отказа во входе.
    /// Таймер, запуск, пробуждение и (на iPhone) открытие приложения — не ручные.
    public func refresh(manual: Bool = true) async {
        // Отдельная задача: если вызвавшую задачу отменят (на iPhone SwiftUI отменяет «потянуть вниз»,
        // когда экран перерисовывается), запросы к MoMa не обрываются на полпути.
        await Task { await self.performRefresh(manual: manual) }.value
    }

    /// Фоновое обновление на iPhone: автоматическое (отказы во входе не трогает) и ждёт конца,
    /// даже если обновление уже шло — чтобы iOS не усыпила приложение на полпути.
    public func refreshAndWait() async {
        await refresh(manual: false)
        while isRefreshing {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private func performRefresh(manual: Bool) async {
        guard !isRefreshing else {
            // Точку добавили во время обновления — обновим ещё раз сразу после.
            refreshAgain = true
            return
        }
        isRefreshing = true
        let started = Date()
        // На iPhone отказ во входе мог записать виджет (хранилище общее).
        store.reloadRejections()
        if manual {
            store.clearRejections()
            store.retryKeychainAccess()
        }
        await refreshOnce()
        while refreshAgain {
            refreshAgain = false
            await refreshOnce()
        }
        isRefreshing = false
        lastRefresh = Date()
        if configuration.logTiming {
            FileHandle.standardError.write(Data("refresh \(String(format: "%.3f", Date().timeIntervalSince(started)))s\n".utf8))
        }
    }

    private struct FetchResult: Sendable {
        var point: CoffeePoint
        var data: Result<DashboardData, FetchError>
        var auth: AuthStatus
    }

    private struct FetchError: Error, Sendable {
        var error: UserError
        /// Запрос отменён — не ошибка: оставляем прошлое состояние точки.
        var cancelled = false
    }

    private func refreshOnce() async {
        let points = store.points
        let ids = Set(points.map(\.id))
        states = states.filter { ids.contains($0.key) }
        lastSnapshots = lastSnapshots.filter { ids.contains($0.key) }
        auth = auth.filter { ids.contains($0.key) }
        clients = clients.filter { ids.contains($0.key) }
        for point in points where lastSnapshots[point.id] == nil {
            states[point.id] = .loading
        }

        // 1. Данные всех точек параллельно.
        var fetched: [FetchResult] = []
        await withTaskGroup(of: FetchResult.self) { group in
            for point in points {
                if let stored = store.rejectedSignIn[point.id] {
                    states[point.id] = .failed(.signInBlocked(UserError(storedText: stored)))
                    continue
                }
                let client: MoMaClient?
                do {
                    client = isMock ? nil : try self.client(for: point)
                } catch {
                    // Keychain не отдал пароль (доступ отклонён и т. п.) — это не «нет пароля».
                    fetched.append(FetchResult(point: point, data: .failure(FetchError(error: UserError(error))), auth: .unknown))
                    continue
                }
                let mock: Double?? = isMock ? .some(configuration.mockMonthFraction) : nil
                group.addTask { await Self.fetch(point: point, client: client, mock: mock) }
            }
            for await result in group { fetched.append(result) }
        }

        // 2. Курсы ЕЦБ — только если есть выручка не в евро.
        let needsRates = fetched.contains { result in
            guard case .success(let data) = result.data else { return false }
            return data.sales.currencies.contains { $0 != "EUR" }
        }
        let fx = needsRates ? try? await rates.latest() : nil
        let newRatesDate = fx.map(\.date)
        if newRatesDate != ratesDate { ratesDate = newRatesDate }

        // 3. Снимки и публикация одним изменением: интерфейс перерисовывается один раз за обновление.
        // Настройки точки берём текущие: за время запроса их могли поменять.
        let currentPoints = Dictionary(uniqueKeysWithValues: store.points.map { ($0.id, $0) })
        var newStates = states
        var newSnapshots = lastSnapshots
        var newAuth = auth
        var fresh: [(CoffeePoint, PointSnapshot)] = []
        for result in fetched {
            let id = result.point.id
            switch result.data {
            case .success(let data):
                do {
                    let point = currentPoints[id] ?? result.point
                    let snapshot = try PointSnapshot.make(point: point, data: data, rates: fx)
                    newStates[id] = .ok(snapshot)
                    newSnapshots[id] = snapshot
                    snapshotDates[id] = now
                    fresh.append((point, snapshot))
                } catch {
                    newStates[id] = .failed(UserError(error))
                }
            case .failure(let error) where error.cancelled:
                if case .loading? = newStates[id] { newStates[id] = nil }
                continue
            case .failure(let error):
                newStates[id] = .failed(error.error)
            }
            if result.auth != .unknown || newAuth[id] == nil { newAuth[id] = result.auth }
            if case .rejected(let error) = result.auth { store.setRejected(id, message: error.storedText) }
        }
        // История — только из удачных ответов этого обновления: прошлый снимок после ошибки
        // мог остаться со вчера и записался бы не в тот день. До публикации: прогноз берёт из неё вчерашний день.
        if let history, !fresh.isEmpty { history.record(fresh, now: now) }
        updateForecastModels(snapshots: newSnapshots)
        // Публикуем только изменившееся: если данные те же (например, ночью без продаж),
        // интерфейс не перерисовывается.
        if newStates != states { states = newStates }
        if newSnapshots != lastSnapshots { lastSnapshots = newSnapshots }
        if newAuth != auth { auth = newAuth }
        await collectDetails(for: fresh.map(\.0))
    }

    /// Дополнительные данные для истории и прогноза, после обычного обновления и только у точек, где оно удалось:
    /// - продажи по часам (виджет 23) — раз в `hourlyInterval`;
    /// - продажи по дням (виджет 193) — при запуске и раз в день: дописать дни, когда приложение не работало;
    /// - итоги месяцев за этот и прошлый год (он же) — один раз и потом раз в месяц: сезоны для прогноза.
    /// Ошибка не показывается: всё остальное считается и без них. В виджете iPhone истории нет — и запросов нет.
    private func collectDetails(for points: [CoffeePoint]) async {
        guard let history, !isMock else { return }
        let time = now
        let today = DayKey(time)
        var loaded: [Details] = []
        await withTaskGroup(of: Details.self) { group in
            for point in points {
                let hours = hourlyRequests[point.id].map { time.timeIntervalSince($0) >= Self.hourlyInterval } ?? true
                let days = dailyRequests[point.id] != today
                guard hours || days, let client = clients[point.id]?.client else { continue }
                if hours { hourlyRequests[point.id] = time }
                if days { dailyRequests[point.id] = today }
                let lastMonth = history.history.points[point.id]?.needsLastMonth(today: today) ?? false
                let years = history.history.points[point.id]?.missingMonthTotals(today: today) ?? []
                group.addTask {
                    var details = Details(point: point)
                    if hours { details.hourly = (try? await client.fetchHourlySales()) ?? [] }
                    if days, let sales = try? await client.fetchDailySales(.last30Days) {
                        details.daily = sales
                        if lastMonth, let more = try? await client.fetchDailySales(.lastMonth) {
                            // Общие дни — из месяца: первый день «последних 30» сервер мог отдать не целиком.
                            let known = Set(more.map(\.day))
                            details.daily = more + sales.filter { !known.contains($0.day) }
                        }
                    }
                    if days {
                        for year in years { details.months += (try? await client.fetchDailySales(year)) ?? [] }
                    }
                    return details
                }
            }
            for await details in group { loaded.append(details) }
        }
        guard loaded.contains(where: { !$0.hourly.isEmpty || !$0.daily.isEmpty || !$0.months.isEmpty }) else { return }
        let needsRates = loaded.contains { details in
            details.hourly.contains { $0.currency != "EUR" && $0.amount != 0 } || details.daily.contains { $0.currency != "EUR" && $0.amount != 0 }
        }
        let fx = needsRates ? try? await rates.latest() : nil
        let convert: (Double, String) -> Double? = { amount, currency in
            currency == "EUR" ? amount : fx?.toEUR(amount, currency: currency)
        }
        for details in loaded {
            history.record(hourly: details.hourly, for: details.point, now: time, convert: convert)
            history.record(monthTotals: details.months, for: details.point, now: time)
            history.repair(details.daily, for: details.point, now: time, convert: convert)
        }
        updateForecastModels()
    }

    private struct Details: Sendable {
        var point: CoffeePoint
        var hourly: [HourlySales] = []
        var daily: [DailyCardSales] = []
        var months: [DailyCardSales] = []
    }

    /// Виджет 23 отдаёт последние 24 часа, поэтому раз в 3 часа хватает с запасом на сон Mac.
    static let hourlyInterval: TimeInterval = 3 * 3600

    /// Клиент пересоздаётся, если поменялся логин или пароль.
    private func client(for point: CoffeePoint) throws -> MoMaClient? {
        guard let password = try store.password(for: point.id), !password.isEmpty else { return nil }
        let signature = "\(point.username)\u{0}\(password.hashValue)"
        if let cached = clients[point.id], cached.signature == signature { return cached.client }
        auth[point.id] = nil
        let client = MoMaClient(username: point.username, password: password, baseURL: configuration.baseURL, session: configuration.session, routes: configuration.routes)
        clients[point.id] = (signature, client)
        return client
    }

    /// `mock` — тестовый режим (`.some`) с долей месяца для тестовых данных (`nil` внутри — как сейчас).
    private nonisolated static func fetch(point: CoffeePoint, client: MoMaClient?, mock: Double??) async -> FetchResult {
        if case .some(let fraction) = mock {
            return FetchResult(point: point, data: .success(MockData.dashboard(for: point, monthFraction: fraction)), auth: .ok)
        }
        guard let client else {
            return FetchResult(point: point, data: .failure(FetchError(error: .noPassword)), auth: .noCredentials)
        }
        do {
            return FetchResult(point: point, data: .success(try await client.fetchDashboard()), auth: .ok)
        } catch {
            if UserError.isCancellation(error) {
                return FetchResult(point: point, data: .failure(FetchError(error: UserError(error), cancelled: true)), auth: .unknown)
            }
            let userError = UserError(error)
            let auth: AuthStatus
            switch error as? MoMaError {
            case .signInFailed?, .noToken?: auth = .rejected(userError)
            default: auth = await client.isSignedIn ? .ok : .unknown
            }
            return FetchResult(point: point, data: .failure(FetchError(error: userError)), auth: auth)
        }
    }
}

/// Тестовые данные для запуска без логинов: BBTRACKER_MOCK=1.
public enum MockData {
    /// `monthFraction` — какая часть месяца прошла (по умолчанию — по текущей дате).
    public static func dashboard(for point: CoffeePoint, monthFraction: Double? = nil) -> DashboardData {
        let seed = Double(point.name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 7)
        let f = monthFraction ?? ProfitEstimator.monthFraction(now: Date())
        let monthly = 8_000 + seed * 1_000
        let day = monthly / 30
        func sales(_ amount: Double) -> CardSales { CardSales(amount: amount, transactions: Int(amount / 2.6)) }
        return DashboardData(
            machines: MachineStatus(total: 15, connected: 13 - Int(seed) % 3, silent1to24: 1, silentOver24: 1 + Int(seed) % 3),
            sales: SalesSummary(byCurrency: ["EUR": [
                .today: sales(day * 0.7),
                .yesterday: sales(day * 1.1),
                .thisWeek: sales(day * 1.8),
                .lastWeek: sales(day * 7.2),
                .thisMonth: sales(monthly * f),
                .lastMonth: sales(monthly * 1.08),
            ]]),
            entityId: nil
        )
    }
}
