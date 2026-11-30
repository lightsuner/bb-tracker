import Combine
import Foundation
import BBBarCore

/// Выручка Credit Card и число продаж (≈ чашек) за период.
struct PeriodSales {
    var revenue: Double
    var cups: Int
}

/// Снимок по одной точке после обновления.
struct PointSnapshot {
    var machines: MachineStatus
    /// Все периоды виджета 53 в евро.
    var periods: [SalesPeriod: PeriodSales]
    /// Валюты выручки (если не только EUR — подпись «пересчитано по ЕЦБ»).
    var currencies: [String]
    var estimate: ProfitEstimate
    var updatedAt: Date

    var today: PeriodSales? { periods[.today] }
    var thisMonth: PeriodSales? { periods[.thisMonth] }
}

enum PointState {
    case loading
    case ok(PointSnapshot)
    case failed(String)
}

/// Состояние входа для индикатора в настройках.
enum AuthStatus: Equatable {
    /// Нет логина или пароля.
    case noCredentials
    /// Ещё не проверяли (или нет сети).
    case unknown
    case ok
    case rejected(String)
}

/// Обновляет все точки раз в 5 минут и считает итог.
@MainActor
final class Dashboard: ObservableObject {
    /// Интервал обновления; `BBBAR_REFRESH_SECONDS` — только для нагрузочной проверки.
    static let refreshInterval: TimeInterval =
        TimeInterval(ProcessInfo.processInfo.environment["BBBAR_REFRESH_SECONDS"] ?? "") ?? 300
    /// Адрес сервера MoMa; `BBBAR_BASE_URL` — только для проверки на локальном тестовом сервере.
    static let baseURL: URL =
        ProcessInfo.processInfo.environment["BBBAR_BASE_URL"].flatMap(URL.init(string:)) ?? MoMaClient.defaultBaseURL

    @Published private(set) var states: [UUID: PointState] = [:]
    @Published private(set) var lastSnapshots: [UUID: PointSnapshot] = [:]
    @Published private(set) var auth: [UUID: AuthStatus] = [:]
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var ratesNote: String?

    let store: PointStore
    let isMock: Bool
    private let rates = ExchangeRateService()
    private var clients: [UUID: (signature: String, client: MoMaClient)] = [:]
    /// Точки, где MoMa отклонил вход: по таймеру их не трогаем, чтобы не заблокировать аккаунт.
    /// Снимается кнопкой «Обновить» или изменением логина/пароля.
    private var rejectedSignIn: [UUID: String] = [:]
    private var refreshAgain = false
    private var timer: Timer?
    private var storeObserver: AnyCancellable?
    private var coefficientObserver: AnyCancellable?

    init(store: PointStore, isMock: Bool = ProcessInfo.processInfo.environment["BBBAR_MOCK"] == "1") {
        self.store = store
        self.isMock = isMock
        // Изменили точки в настройках — обновляем.
        storeObserver = store.$points
            .dropFirst()
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in Task { await self?.refresh() } }
        // Поменяли коэффициент — пересчитываем без запросов к MoMa.
        coefficientObserver = store.$profitPerEuro
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] value in self?.recalculate(coefficient: value) }
        timer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            Task { await self?.refresh(manual: false) }
        }
        Task { await refresh() }
    }

    // MARK: - Итоги

    /// Снимки текущих точек: свежий, а если последнее обновление упало — предыдущий удачный.
    var snapshots: [(CoffeePoint, PointSnapshot)] {
        store.points.compactMap { point in lastSnapshots[point.id].map { (point, $0) } }
    }

    /// Ваша доля по всем точкам на текущий момент, с минусами.
    var totalShare: Double? {
        let s = snapshots
        return s.isEmpty ? nil : s.reduce(0) { $0 + $1.1.estimate.share }
    }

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

    /// Шкала цвета итога: суммы минимумов и максимумов всех точек.
    var totalScale: MoneyScale { MoneyScale.total(store.points) }

    func authStatus(for point: CoffeePoint) -> AuthStatus {
        if isMock { return .ok }
        if point.username.isEmpty || !store.hasPassword(for: point.id) {
            return .noCredentials
        }
        return auth[point.id] ?? .unknown
    }

    // MARK: - Обновление

    /// `manual` — по кнопке или после изменения точек: снимает блокировку после отказа во входе.
    func refresh(manual: Bool = true) async {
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
        if Self.logTiming {
            FileHandle.standardError.write(Data("refresh \(String(format: "%.3f", Date().timeIntervalSince(started)))s\n".utf8))
        }
    }

    /// `BBBAR_LOG_TIMING=1` — печатать длительность обновлений (для проверки производительности).
    private static let logTiming = ProcessInfo.processInfo.environment["BBBAR_LOG_TIMING"] == "1"

    private struct LoadResult: Sendable {
        var id: UUID
        var state: PointState
        var auth: AuthStatus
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

        let fx = try? await rates.latest()
        ratesNote = fx.map { "Курс ЕЦБ на \($0.date)" }

        await withTaskGroup(of: LoadResult.self) { group in
            for point in points {
                if let message = rejectedSignIn[point.id] {
                    states[point.id] = .failed(message + "\nАвтообновление остановлено — исправьте пароль или нажмите «Обновить».")
                    continue
                }
                let client = isMock ? nil : client(for: point)
                let coefficient = store.profitPerEuro
                group.addTask { [isMock] in
                    await Self.load(point: point, client: client, rates: fx, coefficient: coefficient, mock: isMock)
                }
            }
            // Собираем результаты и публикуем одним изменением: интерфейс перерисовывается
            // один раз за обновление, а не по разу на каждую точку.
            var newStates = states
            var newSnapshots = lastSnapshots
            var newAuth = auth
            for await result in group {
                newStates[result.id] = result.state
                if case .ok(let snapshot) = result.state { newSnapshots[result.id] = snapshot }
                if result.auth != .unknown || newAuth[result.id] == nil { newAuth[result.id] = result.auth }
                if case .rejected(let message) = result.auth { rejectedSignIn[result.id] = message }
            }
            states = newStates
            lastSnapshots = newSnapshots
            auth = newAuth
        }
    }

    /// Клиент пересоздаётся, если поменялся логин или пароль.
    private func client(for point: CoffeePoint) -> MoMaClient? {
        guard let password = ((try? store.password(for: point.id)) ?? nil), !password.isEmpty else { return nil }
        let signature = "\(point.username)\u{0}\(password.hashValue)"
        if let cached = clients[point.id], cached.signature == signature { return cached.client }
        rejectedSignIn[point.id] = nil
        auth[point.id] = nil
        let client = MoMaClient(username: point.username, password: password, baseURL: Self.baseURL)
        clients[point.id] = (signature, client)
        return client
    }

    private nonisolated static func load(point: CoffeePoint, client: MoMaClient?, rates: ExchangeRates?, coefficient: Double, mock: Bool) async -> LoadResult {
        if mock {
            let state: PointState
            do { state = .ok(try snapshot(point: point, data: MockData.dashboard(for: point), rates: rates, coefficient: coefficient)) } catch {
                state = .failed(error.localizedDescription)
            }
            return LoadResult(id: point.id, state: state, auth: .ok)
        }
        guard let client else {
            return LoadResult(id: point.id, state: .failed("Нет пароля в Keychain — откройте настройки точки"), auth: .noCredentials)
        }
        do {
            let data = try await client.fetchDashboard()
            return LoadResult(id: point.id, state: .ok(try snapshot(point: point, data: data, rates: rates, coefficient: coefficient)), auth: .ok)
        } catch {
            let message = error.localizedDescription
            let auth: AuthStatus
            switch error as? MoMaError {
            case .signInFailed?, .noToken?: auth = .rejected(message)
            default: auth = await client.isSignedIn ? .ok : .unknown
            }
            return LoadResult(id: point.id, state: .failed(message), auth: auth)
        }
    }

    private nonisolated static func snapshot(point: CoffeePoint, data: DashboardData, rates: ExchangeRates?, coefficient: Double) throws -> PointSnapshot {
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
            ),
            updatedAt: Date()
        )
    }
}

/// Тестовые данные для запуска без логинов: BBBAR_MOCK=1.
enum MockData {
    static func dashboard(for point: CoffeePoint) -> DashboardData {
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
