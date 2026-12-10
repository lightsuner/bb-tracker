import Foundation
import Security
import Testing
@testable import BBTrackerCore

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

@Suite("Общая с виджетом связка ключей")
@MainActor
struct SharedSummaryKeychainTests {
    func group(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return (result as? [String: Any])?[kSecAttrAccessGroup as String] as? String
    }

    @Test("Сводка: запись и чтение в общей группе")
    func sharedSummary() throws {
        let store = try #require(SharedSummaryStore.shared())
        let summary = SharedSummary(total: 42, totalScale: MoneyScale(min: -1, max: 1), points: [], pointCount: 0,
                                    updatedAt: Date(timeIntervalSince1970: 1_796_000_000))
        let before = store.load()
        defer { if let before { store.save(before) } else { store.clear() } }
        store.save(summary)
        #expect(store.load() == summary)
    }

    @Test("Основная группа приложения — первая: запись без группы попадает в неё, а не в общую")
    func defaultGroupIsPrivate() throws {
        let account = "tests-\(UUID().uuidString)"
        defer { try? KeychainStore.delete(account: account) }
        try KeychainStore.saveAll([UUID(): "secret"], account: account)
        let saved = try #require(group(service: KeychainStore.service, account: account))
        #expect(saved.hasSuffix(".com.turretlabs.bbtracker"))
    }

    @Test("Старая запись паролей переезжает в общую группу целиком, пароли не теряются")
    func passwordsMoveToSharedGroup() throws {
        let shared = try #require(SharedKeychain.group)
        let account = "tests-\(UUID().uuidString)"
        defer { try? KeychainStore.delete(account: account) }
        let point = CoffeePoint(name: "K", username: "k", sharePercent: 8)
        // Как сохраняло приложение до виджета с обновлением: основная группа.
        try KeychainStore.saveAll([point.id: "old-secret"], account: account)
        #expect(group(service: KeychainStore.service, account: account)?.hasSuffix(".com.turretlabs.bbtracker") == true)

        let store = PointStore(defaults: UserDefaults(suiteName: "bbbar.tests.\(UUID().uuidString)")!,
                               passwordStorage: .keychain(account: account, accessGroup: shared))
        #expect(try store.password(for: point.id) == "old-secret")
        #expect(group(service: KeychainStore.service, account: account) == shared)
        #expect(try KeychainStore.loadAll(account: account, accessGroup: shared) == [point.id: "old-secret"])

        // Новый пароль — тоже в общую группу, одной записью.
        try store.upsert(point, password: "new-secret")
        #expect(try KeychainStore.loadAll(account: account, accessGroup: shared) == [point.id: "new-secret"])
    }

    @Test("Перенос с прежнего bundle id: записи из старой общей группы — в новую, точки — в настройки")
    func phoneMigration() throws {
        let shared = try #require(SharedKeychain.group)
        let prefix = String(shared.split(separator: ".")[0])
        let legacyShared = "\(prefix).com.turretlabs.bbbar.shared"
        let tag = UUID().uuidString
        let passwords = PhoneMigration.Item(legacyService: "com.turretlabs.bbbar.tests.pw.\(tag)",
                                            service: "com.turretlabs.bbtracker.tests.pw.\(tag)", account: "credentials", alsoAppGroup: true)
        let settings = PhoneMigration.Item(legacyService: "com.turretlabs.bbbar.tests.ws.\(tag)",
                                           service: "com.turretlabs.bbtracker.tests.ws.\(tag)", account: "default")
        defer {
            for item in [passwords, settings] {
                try? KeychainStore.delete(service: item.service, account: item.account, accessGroup: shared)
                try? KeychainStore.delete(service: item.legacyService, account: item.account, accessGroup: legacyShared)
            }
        }
        let point = CoffeePoint(name: "K", username: "k", sharePercent: 8)
        try KeychainStore.saveAll([point.id: "old-secret"], service: passwords.legacyService, account: "credentials", accessGroup: legacyShared)
        SharedValue<WidgetSettings>.keychain(service: settings.legacyService, accessGroup: legacyShared, label: "tests")
            .save(WidgetSettings(points: [point], signInRoute: 0))

        let defaults = UserDefaults(suiteName: "bbtracker.tests.\(tag)")!
        #expect(PhoneMigration.run(group: shared, defaults: defaults, items: [passwords, settings],
                                   settingsService: settings.service, preferredLanguages: { ["en"] }))
        #expect(try KeychainStore.loadAll(service: passwords.service, account: "credentials", accessGroup: shared) == [point.id: "old-secret"])
        #expect(!KeychainStore.exists(service: passwords.legacyService, account: "credentials", accessGroup: legacyShared))
        #expect(PointStore(defaults: defaults, passwordStorage: .memory).points == [point])
        #expect(SignInRouteMemory(defaults: defaults).index(for: MoMaClient.defaultBaseURL) == 0)
        // Второй запуск ничего не делает.
        #expect(PhoneMigration.run(group: shared, defaults: defaults, items: [passwords, settings], settingsService: settings.service))
    }

    @Test("Отказы во входе — общая запись: другой экземпляр (виджет) видит их без перезапуска")
    func sharedRejections() throws {
        let shared = try #require(SharedKeychain.group)
        let value = SharedValue<[String: String]>.keychain(
            service: "com.turretlabs.bbtracker.tests.\(UUID().uuidString)", accessGroup: shared, label: "tests")
        defer { value.save(nil) }
        let defaults = UserDefaults(suiteName: "bbbar.tests.\(UUID().uuidString)")!
        let app = PointStore(defaults: defaults, passwordStorage: .memory, rejections: .shared(value))
        let widget = PointStore(defaults: defaults, passwordStorage: .memory, rejections: .shared(value))
        let id = UUID()
        widget.setRejected(id, message: "Неверный пароль")
        app.reloadRejections()
        #expect(app.rejectedSignIn[id] == "Неверный пароль")
    }
}
