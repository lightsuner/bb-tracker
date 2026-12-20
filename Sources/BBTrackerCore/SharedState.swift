import Foundation

/// Общая группа Keychain приложения и виджета на iPhone: `<Team ID>.com.turretlabs.bbtracker.shared`
/// App Group бесплатному Apple ID недоступна, поэтому всё общее — записи Keychain в этой группе:
/// пароли, отказы во входе, `WidgetSettings` и `SharedSummary`.
public enum SharedKeychain {
    public static let groupSuffix = SharedSummaryStore.sharedGroupSuffix

    /// Полное имя группы; `nil` на Mac и без прав на Keychain. Узнаётся один раз за запуск.
    public static let group: String? = SharedKeychainItem.appIdentifierPrefix().map { "\($0).\(groupSuffix)" }

    public static let rejectionsService = "\(AppIdentity.id).sign-in-rejections"

    /// Отказы во входе — одна запись на приложение и виджет.
    public static func rejections(accessGroup: String) -> SharedValue<[String: String]> {
        .keychain(service: rejectionsService, accessGroup: accessGroup,
                  label: "BB Tracker: sign-in rejections")
    }
}

/// Небольшое значение в JSON: в общей записи Keychain (iPhone) или в `UserDefaults` (тесты).
public struct SharedValue<Value: Codable> {
    private let read: () -> Data?
    private let write: (Data?) -> Void

    public init(defaults: UserDefaults, key: String) {
        read = { defaults.data(forKey: key) }
        write = { data in
            if let data { defaults.set(data, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }

    public static func keychain(service: String, account: String = "default", accessGroup: String?, label: String) -> SharedValue {
        let item = SharedKeychainItem(service: service, account: account, accessGroup: accessGroup, label: label)
        return SharedValue(read: { try? item.read() }, write: { data in
            if let data { try? item.write(data) } else { item.delete() }
        })
    }

    private init(read: @escaping () -> Data?, write: @escaping (Data?) -> Void) {
        self.read = read
        self.write = write
    }

    public func load() -> Value? {
        read().flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    /// `nil` — удалить.
    public func save(_ value: Value?) {
        write(value.flatMap { try? JSONEncoder().encode($0) })
    }
}

/// Что виджету нужно, чтобы самому обновить данные: точки с коэффициентами (без паролей — они в своей
/// записи) и рабочий вариант входа в MoMa, чтобы виджет не перебирал варианты.
/// Приложение сохраняет их при каждом изменении (`WidgetBridge`).
public struct WidgetSettings: Codable, Equatable, Sendable {
    public var points: [CoffeePoint]
    public var signInRoute: Int?
    /// Язык приложения: виджет показывает тексты на нём же. `nil` (записи прежних версий) — язык системы.
    public var language: AppLanguage?
    /// Обычный день каждой точки для прогноза (история есть только у приложения). `nil` — записи прежних версий.
    public var forecastModels: [UUID: ForecastModel]?

    public init(points: [CoffeePoint], signInRoute: Int?, language: AppLanguage? = nil,
                forecastModels: [UUID: ForecastModel]? = nil) {
        self.points = points
        self.signInRoute = signInRoute
        self.language = language
        self.forecastModels = forecastModels
    }

    @MainActor
    public init(store: PointStore, baseURL: URL = MoMaClient.defaultBaseURL, routes: SignInRouteMemory = .shared,
                language: AppLanguage? = nil, forecastModels: [UUID: ForecastModel]? = nil) {
        self.init(points: store.points, signInRoute: routes.index(for: baseURL), language: language,
                  forecastModels: forecastModels)
    }

    public static let service = "\(AppIdentity.id).widget-settings"

    public static func keychain(accessGroup: String) -> SharedValue<WidgetSettings> {
        .keychain(service: service, accessGroup: accessGroup,
                  label: "BB Tracker: widget settings")
    }
}

/// Обновление данных самим виджетом (iPhone). iOS будит виджет примерно раз в `reloadInterval`;
/// он входит в MoMa так же, как приложение (`Dashboard`, автоматическое обновление: точки с отказом
/// во входе не трогаются, свой отказ виджет записывает в общее хранилище).
@MainActor
public enum WidgetRefresh {
    /// Сводка свежее этого — в сеть не ходим (приложение только что обновило и перезагрузило виджет).
    public static let freshFor: TimeInterval = 10 * 60
    /// Через сколько просить iOS разбудить виджет снова.
    public static let reloadInterval: TimeInterval = 30 * 60

    /// Короткие тайм-ауты: у виджета мало времени.
    public static func makeSession() -> URLSession {
        Dashboard.makeSession(requestTimeout: 10, resourceTimeout: 25)
    }

    /// Обновление, которое уже идёт: два виджета (маленький и большой) просят данные одновременно —
    /// входим в MoMa один раз, второй ждёт результат первого.
    private static var inFlight: Task<SharedSummary?, Never>?

    /// Новая сводка или `nil` — показывать сохранённую. Сводку заменяем, только если все точки
    /// обновились: у виджета нет прошлых данных точек, и частичный итог был бы неверным.
    public static func refresh(
        settings: WidgetSettings?,
        saved: SharedSummary?,
        makeStore: @escaping (WidgetSettings) -> PointStore,
        configuration: Dashboard.Configuration,
        now: Date = Date()
    ) async -> SharedSummary? {
        if let inFlight { return await inFlight.value }
        let task = Task { await perform(settings: settings, saved: saved, makeStore: makeStore, configuration: configuration, now: now) }
        inFlight = task
        let result = await task.value
        inFlight = nil
        return result
    }

    private static func perform(
        settings: WidgetSettings?,
        saved: SharedSummary?,
        makeStore: (WidgetSettings) -> PointStore,
        configuration: Dashboard.Configuration,
        now: Date
    ) async -> SharedSummary? {
        if let saved, now.timeIntervalSince(saved.updatedAt) < freshFor { return nil }
        guard let settings, !settings.points.isEmpty else { return nil }
        let store = makeStore(settings)
        // Точка с отказом во входе или без пароля не обновится, а без неё сводку не заменить —
        // не входим и в остальные точки впустую.
        guard store.points.allSatisfy({ store.rejectedSignIn[$0.id] == nil && store.hasPassword(for: $0.id) }) else { return nil }
        if let route = settings.signInRoute { configuration.routes.set(route, for: configuration.baseURL) }
        var configuration = configuration
        configuration.autoRefresh = false
        let dashboard = Dashboard(store: store, configuration: configuration, forecastModels: settings.forecastModels ?? [:])
        await dashboard.refreshAndWait()
        let allOK = store.points.allSatisfy { point in
            if case .ok? = dashboard.states[point.id] { return true }
            return false
        }
        return allOK ? SharedSummary(dashboard: dashboard, now: now) : nil
    }
}
