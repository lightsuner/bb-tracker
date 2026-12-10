import Combine
import Foundation

/// Список точек в UserDefaults (без паролей) + пароли в Keychain.
/// Пароли читаются из Keychain один раз за запуск и дальше берутся из памяти.
@MainActor
public final class PointStore: ObservableObject {
    /// Где хранить пароли.
    public enum PasswordStorage: Sendable {
        /// Keychain, одна запись. Для тестов — своя запись (`account`).
        /// `accessGroup` — группа Keychain (iPhone: общая с виджетом, чтобы виджет сам обновлял данные).
        /// `legacyService` — запись прежних версий: переносится в эту при первом чтении (`nil` — не искать).
        case keychain(service: String = KeychainStore.service, account: String = KeychainStore.credentialsAccount, accessGroup: String? = nil,
                      legacyService: String? = KeychainStore.legacyService)
        /// Только в памяти (тестовый режим и тесты).
        case memory
    }

    @Published public private(set) var points: [CoffeePoint] = []

    /// Точки, где MoMa отклонил вход: id → текст ошибки. Хранится между запусками,
    /// чтобы автообновление (и запуск приложения) не входило снова с тем же неверным паролем
    /// и MoMa не заблокировал аккаунт. Снимается ручным обновлением, новым паролем или логином.
    public private(set) var rejectedSignIn: [UUID: String] = [:]

    /// Где хранить отказы во входе. По умолчанию — в настройках приложения; на iPhone — в общей
    /// с виджетом записи Keychain, чтобы и приложение, и виджет видели отказ друг друга.
    public struct RejectionStorage {
        let load: () -> [UUID: String]
        let save: ([UUID: String]) -> Void

        public init(load: @escaping () -> [UUID: String], save: @escaping ([UUID: String]) -> Void) {
            self.load = load
            self.save = save
        }

        public static func defaults(_ defaults: UserDefaults) -> RejectionStorage {
            RejectionStorage(
                load: { decode(defaults.dictionary(forKey: PointStore.rejectedKey) as? [String: String]) },
                save: { rejected in
                    if rejected.isEmpty {
                        defaults.removeObject(forKey: PointStore.rejectedKey)
                    } else {
                        defaults.set(encode(rejected), forKey: PointStore.rejectedKey)
                    }
                }
            )
        }

        /// Общая запись (`SharedValue`).
        public static func shared(_ value: SharedValue<[String: String]>) -> RejectionStorage {
            RejectionStorage(
                load: { decode(value.load()) },
                save: { rejected in value.save(rejected.isEmpty ? nil : encode(rejected)) }
            )
        }

        static func decode(_ raw: [String: String]?) -> [UUID: String] {
            Dictionary(uniqueKeysWithValues: (raw ?? [:]).compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
        }

        static func encode(_ rejected: [UUID: String]) -> [String: String] {
            Dictionary(uniqueKeysWithValues: rejected.map { ($0.key.uuidString, $0.value) })
        }
    }

    nonisolated static let pointsKey = "points.v1"
    /// Общий коэффициент старых версий; больше не используется (коэффициент у каждой точки).
    static let coefficientKey = "profitPerEuro"
    nonisolated static let rejectedKey = "rejectedSignIn.v1"

    private let defaults: UserDefaults
    private let storage: PasswordStorage
    private let rejections: RejectionStorage
    /// Пароли в памяти; `nil` — ещё не читали Keychain в этом запуске.
    private var passwords: [UUID: String]?
    /// Если доступ к Keychain отклонили, не спрашиваем снова до ручного «Обновить».
    private var keychainFailure: Error?

    /// `rejections == nil` — отказы во входе в `defaults`. Если передано другое хранилище, старые отказы
    /// из `defaults` переносятся в него (iPhone: из настроек приложения в общую с виджетом запись).
    public init(defaults: UserDefaults = .standard, passwordStorage: PasswordStorage = .keychain(), rejections: RejectionStorage? = nil) {
        self.defaults = defaults
        self.storage = passwordStorage
        self.rejections = rejections ?? .defaults(defaults)
        if let rejections, let legacy = defaults.dictionary(forKey: Self.rejectedKey) as? [String: String] {
            rejections.save(rejections.load().merging(RejectionStorage.decode(legacy)) { current, _ in current })
            defaults.removeObject(forKey: Self.rejectedKey)
        }
        load()
    }

    private func load() {
        rejectedSignIn = rejections.load()
        guard let data = defaults.data(forKey: Self.pointsKey),
              let decoded = try? JSONDecoder().decode([CoffeePoint].self, from: data) else { return }
        points = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(points) {
            defaults.set(data, forKey: Self.pointsKey)
        }
    }

    // MARK: - Отказ во входе

    /// Перечитать отказы: их мог записать виджет (на iPhone хранилище общее).
    public func reloadRejections() {
        rejectedSignIn = rejections.load()
    }

    /// `message == nil` — снять отказ.
    public func setRejected(_ id: UUID, message: String?) {
        reloadRejections()
        guard rejectedSignIn[id] != message else { return }
        rejectedSignIn[id] = message
        saveRejected()
    }

    /// Ручное «Обновить»: пробуем войти во все точки снова.
    public func clearRejections() {
        guard !rejectedSignIn.isEmpty else { return }
        rejectedSignIn.removeAll()
        saveRejected()
    }

    private func saveRejected() {
        rejections.save(rejectedSignIn)
    }

    // MARK: - Пароли

    /// Читает все пароли одной записью (один раз за запуск).
    private func loadedPasswords() throws -> [UUID: String] {
        if let passwords { return passwords }
        guard case .keychain(let service, let account, let group, let legacyService) = storage else {
            passwords = [:]
            return [:]
        }
        if let keychainFailure { throw keychainFailure }
        do {
            // Mac: пароли прежних версий (до смены bundle id) — в текущую запись, один запрос доступа.
            // iPhone переносит свои записи раньше, при запуске (`PhoneMigration`).
            if let legacyService, group == nil { try KeychainStore.migrateLegacy(from: legacyService, to: service, account: account) }
            // iPhone: запись, сохранённую до виджета с обновлением, переносим в общую группу.
            if let group { KeychainStore.moveToAccessGroup(group, service: service, account: account) }
            // Если перенос не удался — читаем старую запись, чтобы пароли не «пропали»; новые сохранятся в общую.
            let all = try KeychainStore.loadAll(service: service, account: account, accessGroup: group)
                ?? (group != nil ? KeychainStore.loadAll(service: service, account: account) : nil)
                ?? [:]
            if !all.isEmpty {
                KeychainStore.refreshLabelIfNeeded(all, service: service, account: account, accessGroup: group)
                KeychainStore.upgradeAccessibility(service: service, account: account, accessGroup: group)
            }
            passwords = all
            return all
        } catch {
            // Телефон ещё не разблокировали после включения — попробуем при следующем обновлении сами.
            if !KeychainStore.isTransient(error) { keychainFailure = error }
            throw error
        }
    }

    /// По кнопке «Обновить»: снова спросить Keychain, если раньше доступ отклонили.
    public func retryKeychainAccess() {
        keychainFailure = nil
    }

    private func storePasswords(_ updated: [UUID: String]) throws {
        if case .keychain(let service, let account, let group, _) = storage {
            try KeychainStore.saveAll(updated, service: service, account: account, accessGroup: group)
        }
        passwords = updated
    }

    public func password(for id: UUID) throws -> String? {
        try loadedPasswords()[id]
    }

    public func hasPassword(for id: UUID) -> Bool {
        ((try? loadedPasswords()[id]) ?? nil)?.isEmpty == false
    }

    /// Добавляет или обновляет точку. `password == nil` — оставить старый пароль.
    public func upsert(_ point: CoffeePoint, password: String?) throws {
        if let password {
            var all = try loadedPasswords()
            all[point.id] = password
            try storePasswords(all)
        }
        let old = points.first { $0.id == point.id }
        if password != nil || (old != nil && old?.username != point.username) {
            setRejected(point.id, message: nil)
        }
        if let index = points.firstIndex(where: { $0.id == point.id }) {
            points[index] = point
        } else {
            points.append(point)
        }
        save()
    }

    public func delete(_ id: UUID) throws {
        var all = try loadedPasswords()
        all[id] = nil
        try storePasswords(all)
        points.removeAll { $0.id == id }
        setRejected(id, message: nil)
        save()
    }

    /// Перенос точек в списке (как `Array.move(fromOffsets:toOffset:)` в SwiftUI).
    public func move(from source: IndexSet, to destination: Int) {
        var items = points
        let moving = source.map { items[$0] }
        for index in source.reversed() { items.remove(at: index) }
        let target = destination - source.filter { $0 < destination }.count
        items.insert(contentsOf: moving, at: max(0, min(target, items.count)))
        points = items
        save()
    }

    /// Копия точек приложения для виджета: точки (с коэффициентами) из `WidgetSettings`
    /// (виджет не видит настроек приложения), пароли и отказы — из общих записей Keychain.
    public static func mirror(
        _ settings: WidgetSettings,
        defaults: UserDefaults,
        passwordStorage: PasswordStorage,
        rejections: RejectionStorage
    ) -> PointStore {
        if let data = try? JSONEncoder().encode(settings.points) { defaults.set(data, forKey: pointsKey) }
        return PointStore(defaults: defaults, passwordStorage: passwordStorage, rejections: rejections)
    }

    /// Отдельные настройки тестовых режимов (BBTRACKER_MOCK, тестовый сервер): ваши точки и выбор языка не трогаются.
    public static var demoDefaults: UserDefaults { UserDefaults(suiteName: "com.turretlabs.bbtracker.mock") ?? .standard }

    /// Хранилище для BBTRACKER_MOCK=1: условные точки в отдельных настройках, пароли в памяти.
    /// `BBTRACKER_MOCK_COUNT` — сколько точек (по умолчанию 3).
    /// `withPasswords` — тестовые пароли (для проверки на локальном тестовом сервере).
    public static func demo(withPasswords: Bool = false, count: Int? = nil) -> PointStore {
        let defaults = demoDefaults
        defaults.removeObject(forKey: pointsKey)
        defaults.removeObject(forKey: coefficientKey)
        defaults.removeObject(forKey: rejectedKey)
        let store = PointStore(defaults: defaults, passwordStorage: .memory)
        let count = count ?? Int(ProcessInfo.processInfo.environment["BBTRACKER_MOCK_COUNT"] ?? "") ?? 3
        store.points = (1...max(count, 1)).map {
            CoffeePoint(name: L.mockPointName($0), username: "demo\($0)", sharePercent: 10)
        }
        if withPasswords {
            store.passwords = Dictionary(uniqueKeysWithValues: store.points.map { ($0.id, "demo") })
        }
        return store
    }
}
