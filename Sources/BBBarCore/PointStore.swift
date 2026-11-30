import Combine
import Foundation

/// Список точек в UserDefaults (без паролей) + пароли в Keychain.
/// Пароли читаются из Keychain один раз за запуск и дальше берутся из памяти.
@MainActor
public final class PointStore: ObservableObject {
    /// Где хранить пароли.
    public enum PasswordStorage: Sendable {
        /// Keychain, одна запись. Для тестов — своя запись (`account`).
        case keychain(service: String = KeychainStore.service, account: String = KeychainStore.credentialsAccount)
        /// Только в памяти (тестовый режим и тесты).
        case memory
    }

    @Published public private(set) var points: [CoffeePoint] = []
    /// Коэффициент прибыли с €1 выручки сверх порога (общий для всех точек).
    @Published public var profitPerEuro: Double {
        didSet { defaults.set(profitPerEuro, forKey: Self.coefficientKey) }
    }

    /// Точки, где MoMa отклонил вход: id → текст ошибки. Хранится между запусками,
    /// чтобы автообновление (и запуск приложения) не входило снова с тем же неверным паролем
    /// и MoMa не заблокировал аккаунт. Снимается ручным обновлением, новым паролем или логином.
    public private(set) var rejectedSignIn: [UUID: String] = [:]

    static let pointsKey = "points.v1"
    static let coefficientKey = "profitPerEuro"
    static let rejectedKey = "rejectedSignIn.v1"

    private let defaults: UserDefaults
    private let storage: PasswordStorage
    /// Пароли в памяти; `nil` — ещё не читали Keychain в этом запуске.
    private var passwords: [UUID: String]?
    /// Если доступ к Keychain отклонили, не спрашиваем снова до ручного «Обновить».
    private var keychainFailure: Error?

    public init(defaults: UserDefaults = .standard, passwordStorage: PasswordStorage = .keychain()) {
        self.defaults = defaults
        self.storage = passwordStorage
        let saved = defaults.double(forKey: Self.coefficientKey)
        profitPerEuro = saved > 0 ? saved : ProfitFormula.defaultProfitPerEuro
        load()
    }

    private func load() {
        let rejected = defaults.dictionary(forKey: Self.rejectedKey) as? [String: String] ?? [:]
        rejectedSignIn = Dictionary(uniqueKeysWithValues: rejected.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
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

    /// `message == nil` — снять отказ.
    public func setRejected(_ id: UUID, message: String?) {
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
        if rejectedSignIn.isEmpty {
            defaults.removeObject(forKey: Self.rejectedKey)
        } else {
            defaults.set(Dictionary(uniqueKeysWithValues: rejectedSignIn.map { ($0.key.uuidString, $0.value) }), forKey: Self.rejectedKey)
        }
    }

    // MARK: - Пароли

    /// Читает все пароли одной записью (один раз за запуск).
    private func loadedPasswords() throws -> [UUID: String] {
        if let passwords { return passwords }
        guard case .keychain(let service, let account) = storage else {
            passwords = [:]
            return [:]
        }
        if let keychainFailure { throw keychainFailure }
        do {
            let all = try KeychainStore.loadAll(service: service, account: account) ?? [:]
            if !all.isEmpty {
                KeychainStore.refreshLabelIfNeeded(all, service: service, account: account)
                KeychainStore.upgradeAccessibility(service: service, account: account)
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
        if case .keychain(let service, let account) = storage {
            try KeychainStore.saveAll(updated, service: service, account: account)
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

    /// Хранилище для BBBAR_MOCK=1: условные точки в отдельных настройках, пароли в памяти.
    /// `BBBAR_MOCK_COUNT` — сколько точек (по умолчанию 3).
    /// `withPasswords` — тестовые пароли (для проверки на локальном тестовом сервере).
    public static func demo(withPasswords: Bool = false, count: Int? = nil) -> PointStore {
        let defaults = UserDefaults(suiteName: "com.bestbarista.bbbar.mock") ?? .standard
        defaults.removeObject(forKey: pointsKey)
        defaults.removeObject(forKey: coefficientKey)
        defaults.removeObject(forKey: rejectedKey)
        let store = PointStore(defaults: defaults, passwordStorage: .memory)
        let count = count ?? Int(ProcessInfo.processInfo.environment["BBBAR_MOCK_COUNT"] ?? "") ?? 3
        store.points = (1...max(count, 1)).map {
            CoffeePoint(name: "Тестовая точка \($0)", username: "demo\($0)", sharePercent: 10)
        }
        if withPasswords {
            store.passwords = Dictionary(uniqueKeysWithValues: store.points.map { ($0.id, "demo") })
        }
        return store
    }
}
