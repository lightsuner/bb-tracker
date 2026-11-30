import Foundation
import MomaCore

/// Список точек в UserDefaults (без паролей) + пароли в Keychain.
/// Пароли читаются из Keychain один раз за запуск и дальше берутся из памяти.
@MainActor
final class PointStore: ObservableObject {
    @Published private(set) var points: [CoffeePoint] = []
    /// Коэффициент прибыли с €1 выручки сверх порога (общий для всех точек).
    @Published var profitPerEuro: Double {
        didSet { defaults.set(profitPerEuro, forKey: coefficientKey) }
    }

    private let defaults: UserDefaults
    private let key = "points.v1"
    private let coefficientKey = "profitPerEuro"
    /// Пароли в памяти; `nil` — ещё не читали Keychain в этом запуске.
    private var passwords: [UUID: String]?
    /// Тестовый режим не трогает Keychain.
    private var usesKeychain = true
    /// Если доступ к Keychain отклонили, не спрашиваем снова до ручного «Обновить».
    private var keychainFailure: Error?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Self.migrateFromMomaBar(into: defaults)
        let saved = defaults.double(forKey: coefficientKey)
        profitPerEuro = saved > 0 ? saved : ProfitFormula.defaultProfitPerEuro
        load()
    }

    /// Первая версия называлась MomaBar (com.moma.bar). Переносим её точки и коэффициент один раз.
    private static func migrateFromMomaBar(into defaults: UserDefaults) {
        guard defaults === UserDefaults.standard,
              defaults.data(forKey: "points.v1") == nil,
              let old = UserDefaults(suiteName: "com.moma.bar") else { return }
        if let points = old.data(forKey: "points.v1") { defaults.set(points, forKey: "points.v1") }
        let coefficient = old.double(forKey: "profitPerEuro")
        if coefficient > 0 { defaults.set(coefficient, forKey: "profitPerEuro") }
    }

    private func load() {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([CoffeePoint].self, from: data) else { return }
        points = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(points) {
            defaults.set(data, forKey: key)
        }
    }

    // MARK: - Пароли

    /// Читает все пароли одной записью. Если записи ещё нет — переносит отдельные записи первой версии.
    private func loadedPasswords() throws -> [UUID: String] {
        if let passwords { return passwords }
        guard usesKeychain else { passwords = [:]; return [:] }
        if let keychainFailure { throw keychainFailure }
        do {
            return try readPasswordsFromKeychain()
        } catch {
            keychainFailure = error
            throw error
        }
    }

    /// По кнопке «Обновить»: снова спросить Keychain, если раньше доступ отклонили.
    func retryKeychainAccess() {
        keychainFailure = nil
    }

    private func readPasswordsFromKeychain() throws -> [UUID: String] {
        if let all = try KeychainStore.loadAll() {
            passwords = all
            return all
        }
        var migrated: [UUID: String] = [:]
        for point in points where KeychainStore.hasPassword(for: point.id) {
            if let value = try KeychainStore.password(for: point.id) { migrated[point.id] = value }
        }
        try KeychainStore.saveAll(migrated)
        for id in migrated.keys { try? KeychainStore.deletePassword(for: id) }
        passwords = migrated
        return migrated
    }

    private func storePasswords(_ updated: [UUID: String]) throws {
        if usesKeychain { try KeychainStore.saveAll(updated) }
        passwords = updated
    }

    func password(for id: UUID) throws -> String? {
        try loadedPasswords()[id]
    }

    func hasPassword(for id: UUID) -> Bool {
        ((try? loadedPasswords()[id]) ?? nil)?.isEmpty == false
    }

    /// Добавляет или обновляет точку. `password == nil` — оставить старый пароль.
    func upsert(_ point: CoffeePoint, password: String?) throws {
        if let password {
            var all = try loadedPasswords()
            all[point.id] = password
            try storePasswords(all)
        }
        if let index = points.firstIndex(where: { $0.id == point.id }) {
            points[index] = point
        } else {
            points.append(point)
        }
        save()
    }

    func delete(_ id: UUID) throws {
        var all = try loadedPasswords()
        all[id] = nil
        try storePasswords(all)
        points.removeAll { $0.id == id }
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        points.move(fromOffsets: source, toOffset: destination)
        save()
    }

    /// Хранилище для BBBAR_MOCK=1: условные точки в отдельных настройках, в памяти.
    /// `BBBAR_MOCK_COUNT` — сколько точек (по умолчанию 3).
    /// `withPasswords` — тестовые пароли в памяти (для проверки на локальном тестовом сервере).
    static func demo(withPasswords: Bool = false) -> PointStore {
        let defaults = UserDefaults(suiteName: "com.bestbarista.bbbar.mock") ?? .standard
        defaults.removeObject(forKey: "points.v1")
        defaults.removeObject(forKey: "profitPerEuro")
        let store = PointStore(defaults: defaults)
        store.usesKeychain = false
        let count = Int(ProcessInfo.processInfo.environment["BBBAR_MOCK_COUNT"] ?? "") ?? 3
        store.points = (1...max(count, 1)).map {
            CoffeePoint(name: "Тестовая точка \($0)", username: "demo\($0)", sharePercent: 10)
        }
        if withPasswords {
            store.passwords = Dictionary(uniqueKeysWithValues: store.points.map { ($0.id, "demo") })
        }
        return store
    }

}
