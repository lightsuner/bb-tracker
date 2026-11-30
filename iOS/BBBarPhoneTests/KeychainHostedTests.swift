import Foundation
import Security
import Testing
@testable import BBBarCore

/// Тесты Keychain внутри приложения: у тестов пакета в симуляторе нет прав на Keychain (-34018),
/// здесь приложение-хозяин даёт им права. Запись `tests-<uuid>` удаляется; пароли пользователя не трогаются.
@Suite("Keychain на iPhone")
@MainActor
struct KeychainHostedTests {
    func makeDefaults() -> UserDefaults {
        let name = "bbbar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("Пароли: одна запись, читаются после «перезапуска», удаляются вместе с точкой")
    func passwords() throws {
        let account = "tests-\(UUID().uuidString)"
        defer { try? KeychainStore.delete(account: account) }
        let defaults = makeDefaults()
        let point = CoffeePoint(name: "K", username: "k", sharePercent: 8)
        let store = PointStore(defaults: defaults, passwordStorage: .keychain(account: account))
        try store.upsert(point, password: "kc-secret")
        #expect(try KeychainStore.loadAll(account: account) == [point.id: "kc-secret"])

        let relaunched = PointStore(defaults: defaults, passwordStorage: .keychain(account: account))
        #expect(try relaunched.password(for: point.id) == "kc-secret")
        try relaunched.delete(point.id)
        #expect(try KeychainStore.loadAll(account: account) == [:])
    }

    @Test("Старая запись паролей становится доступной после первой разблокировки (для фона)")
    func accessibilityUpgrade() throws {
        let account = "tests-\(UUID().uuidString)"
        defer { try? KeychainStore.delete(account: account) }
        let id = UUID()
        // Как сохраняли раньше: только при разблокированном экране.
        let raw = try JSONEncoder().encode([id.uuidString: "old"])
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainStore.service,
            kSecAttrAccount as String: account,
            kSecValueData as String: raw,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        #expect(SecItemAdd(add as CFDictionary, nil) == errSecSuccess)

        let store = PointStore(defaults: makeDefaults(), passwordStorage: .keychain(account: account))
        #expect(try store.password(for: id) == "old")

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainStore.service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        #expect(SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess)
        let accessible = (result as? [String: Any])?[kSecAttrAccessible as String] as? String
        #expect(accessible == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        #expect(try KeychainStore.loadAll(account: account) == [id: "old"])   // пароль не потерялся
    }

    @Test("Отказ во входе и пароль переживают перезапуск")
    func rejectionSurvivesRelaunch() throws {
        let account = "tests-\(UUID().uuidString)"
        defer { try? KeychainStore.delete(account: account) }
        let defaults = makeDefaults()
        let point = CoffeePoint(name: "K", username: "k", sharePercent: 8)
        let store = PointStore(defaults: defaults, passwordStorage: .keychain(account: account))
        try store.upsert(point, password: "bad")
        store.setRejected(point.id, message: "Неверный пароль")

        let relaunched = PointStore(defaults: defaults, passwordStorage: .keychain(account: account))
        #expect(relaunched.rejectedSignIn[point.id] == "Неверный пароль")
        #expect(relaunched.hasPassword(for: point.id))
        try relaunched.upsert(point, password: "good")
        #expect(relaunched.rejectedSignIn[point.id] == nil)
    }
}

@Suite("Сводка виджета в общей связке ключей")
@MainActor
struct SharedSummaryKeychainTests {
    @Test("Общая группа: запись и чтение; пароли туда не попадают")
    func sharedGroup() throws {
        let store = try #require(SharedSummaryStore.shared())
        let summary = SharedSummary(total: 42, totalScale: MoneyScale(min: -1, max: 1), points: [], pointCount: 0,
                                    updatedAt: Date(timeIntervalSince1970: 1_796_000_000))
        let before = store.load()
        defer { if let before { store.save(before) } else { store.clear() } }
        store.save(summary)
        #expect(store.load() == summary)

        // Пароли сохраняются в основной группе приложения, не в общей с виджетом.
        let account = "tests-\(UUID().uuidString)"
        defer { try? KeychainStore.delete(account: account) }
        try KeychainStore.saveAll([UUID(): "secret"], account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainStore.service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        #expect(SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess)
        let group = try #require((result as? [String: Any])?[kSecAttrAccessGroup as String] as? String)
        #expect(group.hasSuffix(".com.turretlabs.bbbar"))
        #expect(!group.hasSuffix(SharedSummaryStore.sharedGroupSuffix))
    }
}
