import Foundation
import Security

/// Сводка для виджета iPhone: приложение сохраняет её после каждого обновления в
/// общую с виджетом запись Keychain (`SharedSummaryStore`), виджет только читает. Без паролей и логинов — только названия и суммы.
public struct SharedSummary: Codable, Equatable, Sendable {
    public struct Point: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        /// Ваша прибыль по точке (с минусом ниже порога).
        public var profit: Double
        public var scale: MoneyScale
        public var revenue: Double
        public var threshold: Double
        public var todayRevenue: Double
        public var todayCups: Int
        /// Последнее обновление точки упало (показываем прошлый удачный снимок).
        public var hasError: Bool
        /// Прогноз на конец месяца; `nil` — нет (или сводка прежней версии).
        public var forecast: ProfitForecast?

        public init(id: UUID, name: String, profit: Double, scale: MoneyScale, revenue: Double, threshold: Double,
                    todayRevenue: Double, todayCups: Int, hasError: Bool, forecast: ProfitForecast? = nil) {
            self.forecast = forecast
            self.id = id
            self.name = name
            self.profit = profit
            self.scale = scale
            self.revenue = revenue
            self.threshold = threshold
            self.todayRevenue = todayRevenue
            self.todayCups = todayCups
            self.hasError = hasError
        }
    }

    /// Ваша прибыль по всем точкам; `nil` — данных ещё нет.
    public var total: Double?
    public var totalScale: MoneyScale
    public var points: [Point]
    /// Сколько точек настроено (точки без данных в `points` не попадают).
    public var pointCount: Int
    public var updatedAt: Date
    public var isMock: Bool
    /// Прогноз по всем точкам на конец месяца.
    public var totalForecast: ProfitForecast?

    /// Старше — виджет показывает сумму серой и время обновления.
    public static let staleAfter: TimeInterval = 2 * 3600

    public init(total: Double?, totalScale: MoneyScale, points: [Point], pointCount: Int, updatedAt: Date, isMock: Bool = false,
                totalForecast: ProfitForecast? = nil) {
        self.totalForecast = totalForecast
        self.total = total
        self.totalScale = totalScale
        self.points = points
        self.pointCount = pointCount
        self.updatedAt = updatedAt
        self.isMock = isMock
    }

    /// Из текущего состояния приложения: точки в порядке из настроек.
    @MainActor
    public init(dashboard: Dashboard, now: Date = Date()) {
        let points: [Point] = dashboard.store.points.compactMap { point in
            guard let snapshot = dashboard.lastSnapshots[point.id] else { return nil }
            let failed: Bool
            if case .failed? = dashboard.states[point.id] { failed = true } else { failed = false }
            return Point(
                id: point.id,
                name: point.name,
                profit: snapshot.estimate.share,
                scale: .point(point),
                revenue: snapshot.estimate.revenue,
                threshold: snapshot.estimate.threshold,
                todayRevenue: snapshot.today?.revenue ?? 0,
                todayCups: snapshot.today?.cups ?? 0,
                hasError: failed,
                forecast: dashboard.forecast(for: point)
            )
        }
        self.init(
            total: dashboard.totalShare,
            totalScale: dashboard.totalScale,
            points: points,
            pointCount: dashboard.store.points.count,
            updatedAt: dashboard.lastRefresh ?? now,
            isMock: dashboard.isMock,
            totalForecast: dashboard.totalForecast
        )
    }

    public func isStale(now: Date = Date()) -> Bool {
        now.timeIntervalSince(updatedAt) > Self.staleAfter
    }

    /// Точки для виджета на всю ширину: не больше `limit`, в порядке из настроек.
    public func widgetPoints(limit: Int) -> [Point] {
        Array(points.prefix(max(0, limit)))
    }

    /// Сколько точек не поместилось.
    public func hiddenPointCount(limit: Int) -> Int {
        max(0, pointCount - widgetPoints(limit: limit).count)
    }
}

/// Где лежит сводка для виджета.
///
/// На iPhone — отдельная запись Keychain в общей группе приложения и виджета
/// (`<Team ID>.com.turretlabs.bbtracker.shared`): App Group бесплатному Apple ID недоступна, а общая связка ключей — да.
/// В той же группе — пароли (виджет сам входит в MoMa), отказы во входе и `WidgetSettings`.
/// В тестах — `UserDefaults`.
public struct SharedSummaryStore {
    public static let service = "\(AppIdentity.id).widget-summary"
    public static let sharedGroupSuffix = "\(AppIdentity.id).shared"
    static let key = "sharedSummary.v1"

    private let read: () -> Data?
    private let write: (Data?) -> Void

    /// Для тестов.
    public init(defaults: UserDefaults) {
        read = { defaults.data(forKey: Self.key) }
        write = { data in
            if let data { defaults.set(data, forKey: Self.key) } else { defaults.removeObject(forKey: Self.key) }
        }
    }

    /// Запись Keychain. `accessGroup == nil` — группа по умолчанию (на Mac групп нет).
    public static func keychain(accessGroup: String?, account: String = "summary") -> SharedSummaryStore {
        SharedSummaryStore(
            read: { try? SharedKeychainItem(service: service, account: account, accessGroup: accessGroup).read() },
            write: { data in
                let item = SharedKeychainItem(service: service, account: account, accessGroup: accessGroup)
                if let data { try? item.write(data) } else { item.delete() }
            }
        )
    }

    /// Общая запись приложения и виджета; `nil`, если не удалось узнать Team ID (нет прав на Keychain).
    public static func shared() -> SharedSummaryStore? {
        SharedKeychain.group.map { keychain(accessGroup: $0) }
    }

    private init(read: @escaping () -> Data?, write: @escaping (Data?) -> Void) {
        self.read = read
        self.write = write
    }

    public func save(_ summary: SharedSummary) {
        guard let data = try? JSONEncoder().encode(summary) else { return }
        write(data)
    }

    public func load() -> SharedSummary? {
        guard let data = read() else { return nil }
        return try? JSONDecoder().decode(SharedSummary.self, from: data)
    }

    public func clear() {
        write(nil)
    }
}

/// Не секретная запись Keychain с общей группой доступа: читается и при заблокированном
/// экране (после первой разблокировки), только на этом устройстве, без синхронизации.
struct SharedKeychainItem {
    let service: String
    let account: String
    let accessGroup: String?
    var label = "BB Tracker: widget summary"

    private var query: [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
        return q
    }

    func read() throws -> Data? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainStore.KeychainError.unexpectedStatus(status) }
        return result as? Data
    }

    func write(_ data: Data) throws {
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeychainStore.KeychainError.unexpectedStatus(status) }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        q[kSecAttrLabel as String] = label
        let add = SecItemAdd(q as CFDictionary, nil)
        guard add == errSecSuccess else { throw KeychainStore.KeychainError.unexpectedStatus(add) }
    }

    func delete() {
        SecItemDelete(query as CFDictionary)
    }

    /// Team ID (префикс групп Keychain): из группы по умолчанию временной записи.
    /// На Mac (связка «Вход» без групп) — `nil`.
    static func appIdentifierPrefix() -> String? {
        let probe: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(AppIdentity.id).probe",
            kSecAttrAccount as String: "probe",
        ]
        SecItemDelete(probe as CFDictionary)
        var add = probe
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        add[kSecReturnAttributes as String] = true
        var result: AnyObject?
        let status = SecItemAdd(add as CFDictionary, &result)
        defer { SecItemDelete(probe as CFDictionary) }
        guard status == errSecSuccess,
              let group = (result as? [String: Any])?[kSecAttrAccessGroup as String] as? String,
              let prefix = group.split(separator: ".").first, group.contains(".") else { return nil }
        return String(prefix)
    }
}
