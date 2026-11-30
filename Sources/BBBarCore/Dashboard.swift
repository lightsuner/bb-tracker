import Combine
import Foundation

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

    public var today: PeriodSales? { periods[.today] }
    public var thisMonth: PeriodSales? { periods[.thisMonth] }

    /// Собирает снимок из ответа MoMa: суммы всех валют в евро, прибыль по формуле.
    public static func make(
        point: CoffeePoint,
        data: DashboardData,
        rates: ExchangeRates?,
        coefficient: Double
    ) throws -> PointSnapshot {
        var periods: [SalesPeriod: PeriodSales] = [:]
        for period in SalesPeriod.allCases {
            let revenue = try data.sales.totalEUR(period) { amount, currency in
                if currency == "EUR" { return amount }
                guard let rates else { throw MoMaError.badResponse("выручка в \(currency), а курс ЕЦБ не загрузился") }
                guard let value = rates.toEUR(amount, currency: currency) else {
                    throw MoMaError.badResponse("нет курса ЕЦБ для \(currency)")
                }
                return value
            }
            if let revenue {
                periods[period] = PeriodSales(revenue: revenue, cups: data.sales.transactions(period))
            }
        }

        let thisMonth = periods[.thisMonth]?.revenue ?? 0
        return PointSnapshot(
            machines: data.machines,
            periods: periods,
            currencies: data.sales.currencies,
            estimate: ProfitEstimator.estimate(
                revenueThisMonth: thisMonth,
                threshold: point.threshold,
                sharePercent: point.sharePercent,
                coefficient: coefficient
            )
        )
    }
}

public enum PointState: Equatable, Sendable {
    case loading
    case ok(PointSnapshot)
    case failed(String)
}

/// Состояние входа для индикатора в настройках.
public enum AuthStatus: Equatable, Sendable {
    /// Нет логина или пароля.
    case noCredentials
    /// Ещё не проверяли (или нет сети).
    case unknown
    case ok
    case rejected(String)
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

        public init(
            refreshInterval: TimeInterval = 300,
            baseURL: URL = MoMaClient.defaultBaseURL,
            session: URLSession = Dashboard.makeSession(),
            ratesURL: URL = ExchangeRateService.url,
            autoRefresh: Bool = true,
            logTiming: Bool = false
        ) {
            self.refreshInterval = refreshInterval
            self.baseURL = baseURL
            self.session = session
            self.ratesURL = ratesURL
            self.autoRefresh = autoRefresh
            self.logTiming = logTiming
        }

        /// Из переменных окружения (только для проверок):
        /// `BBBAR_REFRESH_SECONDS`, `BBBAR_BASE_URL`, `BBBAR_LOG_TIMING=1`.
        public static func fromEnvironment(_ env: [String: String] = ProcessInfo.processInfo.environment) -> Configuration {
            Configuration(
                refreshInterval: env["BBBAR_REFRESH_SECONDS"].flatMap(TimeInterval.init) ?? 300,
                baseURL: env["BBBAR_BASE_URL"].flatMap(URL.init(string:)) ?? MoMaClient.defaultBaseURL,
                logTiming: env["BBBAR_LOG_TIMING"] == "1"
            )
        }
    }

    /// Своя сессия без кэша ответов на диске и в памяти: данные всегда свежие, память не растёт.
    public nonisolated static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: configuration)
    }

    @Published public private(set) var states: [UUID: PointState] = [:]
    @Published public private(set) var lastSnapshots: [UUID: PointSnapshot] = [:]
    @Published public private(set) var auth: [UUID: AuthStatus] = [:]
    @Published public private(set) var isRefreshing = false
    @Published public private(set) var lastRefresh: Date?
    @Published public private(set) var ratesNote: String?

    public let store: PointStore
    public let isMock: Bool
    public let configuration: Configuration
    private let rates: ExchangeRateService
    private var clients: [UUID: (signature: String, client: MoMaClient)] = [:]
    /// Точки, где MoMa отклонил вход: по таймеру их не трогаем, чтобы не заблокировать аккаунт.
    /// Снимается кнопкой «Обновить» или изменением логина/пароля.
    private var rejectedSignIn: [UUID: String] = [:]
    private var refreshAgain = false
    private var timer: Timer?
    /// Пауза, пока Mac спит или экран выключен: не ходим в сеть впустую.
    public private(set) var isPaused = false
    private var storeObserver: AnyCancellable?
    private var coefficientObserver: AnyCancellable?

    public init(store: PointStore, isMock: Bool = false, configuration: Configuration = .fromEnvironment()) {
        self.store = store
        self.isMock = isMock
        self.configuration = configuration
        self.rates = ExchangeRateService(url: configuration.ratesURL, session: configuration.session)
        // Поменяли коэффициент — пересчитываем без запросов к MoMa.
        coefficientObserver = store.$profitPerEuro
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] value in self?.recalculate(coefficient: value) }
        guard configuration.autoRefresh else { return }
        // Изменили точки в настройках — обновляем.
        storeObserver = store.$points
            .dropFirst()
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in Task { await self?.refresh() } }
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
        Task { await refresh() }
    }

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

    /// Ваша доля по всем точкам на текущий момент, с минусами.
    public var totalShare: Double? {
        let s = snapshots
        return s.isEmpty ? nil : s.reduce(0) { $0 + $1.1.estimate.share }
    }

    /// Шкала цвета итога: суммы минимумов и максимумов всех точек.
    public var totalScale: MoneyScale { MoneyScale.total(store.points) }

    private func recalculate(coefficient: Double) {
        for point in store.points {
            guard var snapshot = lastSnapshots[point.id] else { continue }
            snapshot.estimate = ProfitEstimator.estimate(
                revenueThisMonth: snapshot.estimate.revenue,
                threshold: point.threshold,
                sharePercent: point.sharePercent,
                coefficient: coefficient
            )
            lastSnapshots[point.id] = snapshot
            if case .ok = states[point.id] { states[point.id] = .ok(snapshot) }
        }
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
    public func refresh(manual: Bool = true) async {
        guard !isRefreshing else {
            // Точку добавили во время обновления — обновим ещё раз сразу после.
            refreshAgain = true
            return
        }
        isRefreshing = true
        let started = Date()
        if manual {
            rejectedSignIn.removeAll()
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
        var message: String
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
                if let message = rejectedSignIn[point.id] {
                    states[point.id] = .failed(message + "\nАвтообновление остановлено — исправьте пароль или нажмите «Обновить».")
                    continue
                }
                let client = isMock ? nil : client(for: point)
                group.addTask { [isMock] in await Self.fetch(point: point, client: client, mock: isMock) }
            }
            for await result in group { fetched.append(result) }
        }

        // 2. Курсы ЕЦБ — только если есть выручка не в евро.
        let needsRates = fetched.contains { result in
            guard case .success(let data) = result.data else { return false }
            return data.sales.currencies.contains { $0 != "EUR" }
        }
        let fx = needsRates ? try? await rates.latest() : nil
        ratesNote = fx.map { "Курс ЕЦБ на \($0.date)" }

        // 3. Снимки и публикация одним изменением: интерфейс перерисовывается один раз за обновление.
        let coefficient = store.profitPerEuro
        var newStates = states
        var newSnapshots = lastSnapshots
        var newAuth = auth
        for result in fetched {
            let id = result.point.id
            switch result.data {
            case .success(let data):
                do {
                    let snapshot = try PointSnapshot.make(point: result.point, data: data, rates: fx, coefficient: coefficient)
                    newStates[id] = .ok(snapshot)
                    newSnapshots[id] = snapshot
                } catch {
                    newStates[id] = .failed(error.localizedDescription)
                }
            case .failure(let error):
                newStates[id] = .failed(error.message)
            }
            if result.auth != .unknown || newAuth[id] == nil { newAuth[id] = result.auth }
            if case .rejected(let message) = result.auth { rejectedSignIn[id] = message }
        }
        // Публикуем только изменившееся: если данные те же (например, ночью без продаж),
        // интерфейс не перерисовывается.
        if newStates != states { states = newStates }
        if newSnapshots != lastSnapshots { lastSnapshots = newSnapshots }
        if newAuth != auth { auth = newAuth }
    }

    /// Клиент пересоздаётся, если поменялся логин или пароль.
    private func client(for point: CoffeePoint) -> MoMaClient? {
        guard let password = ((try? store.password(for: point.id)) ?? nil), !password.isEmpty else { return nil }
        let signature = "\(point.username)\u{0}\(password.hashValue)"
        if let cached = clients[point.id], cached.signature == signature { return cached.client }
        rejectedSignIn[point.id] = nil
        auth[point.id] = nil
        let client = MoMaClient(username: point.username, password: password, baseURL: configuration.baseURL, session: configuration.session)
        clients[point.id] = (signature, client)
        return client
    }

    private nonisolated static func fetch(point: CoffeePoint, client: MoMaClient?, mock: Bool) async -> FetchResult {
        if mock {
            return FetchResult(point: point, data: .success(MockData.dashboard(for: point)), auth: .ok)
        }
        guard let client else {
            return FetchResult(point: point, data: .failure(FetchError(message: "Нет пароля в Keychain — откройте настройки точки")), auth: .noCredentials)
        }
        do {
            return FetchResult(point: point, data: .success(try await client.fetchDashboard()), auth: .ok)
        } catch {
            let message = error.localizedDescription
            let auth: AuthStatus
            switch error as? MoMaError {
            case .signInFailed?, .noToken?: auth = .rejected(message)
            default: auth = await client.isSignedIn ? .ok : .unknown
            }
            return FetchResult(point: point, data: .failure(FetchError(message: message)), auth: auth)
        }
    }
}

/// Тестовые данные для запуска без логинов: BBBAR_MOCK=1.
public enum MockData {
    public static func dashboard(for point: CoffeePoint) -> DashboardData {
        let seed = Double(point.name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 7)
        let f = ProfitEstimator.monthFraction(now: Date())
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
