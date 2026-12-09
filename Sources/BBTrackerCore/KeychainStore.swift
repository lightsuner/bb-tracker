import Foundation
import Security

/// Пароли точек в Keychain (связка «Вход»).
///
/// Все пароли лежат **одной записью** (JSON `{id точки: пароль}`), и приложение читает её
/// один раз за запуск: macOS спрашивает доступ не чаще одного раза за запуск, а после
/// «Разрешать всегда» — только после пересборки (без Team ID запись привязана к cdhash сборки).
public enum KeychainStore {
    public static let service = "com.turretlabs.bbbar.passwords"
    /// Запись со всеми паролями.
    public static let credentialsAccount = "credentials"
    /// Название записи в «Связке ключей» (по-английски).
    public static let itemLabel = "BB Tracker: MoMa passwords"

    public enum KeychainError: LocalizedError {
        case unexpectedStatus(OSStatus)

        public var errorDescription: String? {
            switch self {
            case .unexpectedStatus(let status):
                let message = SecCopyErrorMessageString(status, nil) as String? ?? L.keychainCode(status)
                return "Keychain: \(message)"
            }
        }
    }

    // MARK: - Все пароли одной записью

    /// `nil` — записи ещё нет.
    public static func loadAll(service: String = service, account: String = credentialsAccount, accessGroup: String? = nil) throws -> [UUID: String]? {
        guard let data = try data(service: service, account: account, accessGroup: accessGroup) else { return nil }
        let raw = (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
        return Dictionary(uniqueKeysWithValues: raw.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
    }

    public static func saveAll(_ passwords: [UUID: String], service: String = service, account: String = credentialsAccount, accessGroup: String? = nil) throws {
        let raw = Dictionary(uniqueKeysWithValues: passwords.map { ($0.key.uuidString, $0.value) })
        try setData(try JSONEncoder().encode(raw), service: service, account: account, accessGroup: accessGroup)
    }

    /// Когда пароли можно читать. iPhone: после первой разблокировки после включения — иначе фоновое
    /// обновление при заблокированном экране их не прочитает. Mac: пока сеанс разблокирован.
    /// В обоих случаях — только на этом устройстве, без синхронизации.
    public static var passwordAccessibility: CFString {
        #if os(iOS)
        kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        #else
        kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #endif
    }

    /// iPhone: перевести старую запись (сохранённую до фонового обновления) на `passwordAccessibility`.
    /// Секрет не читается и не меняется. На Mac ничего не делает.
    public static func upgradeAccessibility(service: String = service, account: String = credentialsAccount, accessGroup: String? = nil) {
        #if os(iOS)
        SecItemUpdate(baseQuery(service, account, accessGroup) as CFDictionary,
                      [kSecAttrAccessible as String: passwordAccessibility] as CFDictionary)
        #endif
    }

    /// Доступ к Keychain временно невозможен (iPhone заблокирован после включения) — это не отказ,
    /// можно попробовать снова позже без ручного «Обновить».
    public static func isTransient(_ error: Error) -> Bool {
        if case KeychainError.unexpectedStatus(let status) = error { return status == errSecInteractionNotAllowed }
        return false
    }

    /// iPhone: перенести запись в общую с виджетом группу Keychain (виджет сам входит в MoMa).
    /// Запись переносится целиком одним `SecItemUpdate`: пароли не читаются, не удаляются
    /// и не пересоздаются. Если в общей группе запись уже есть — ничего не делает. На Mac групп нет.
    public static func moveToAccessGroup(_ accessGroup: String, service: String = service, account: String = credentialsAccount) {
        #if os(iOS)
        guard !exists(service: service, account: account, accessGroup: accessGroup) else { return }
        SecItemUpdate(baseQuery(service, account, nil) as CFDictionary,
                      [kSecAttrAccessGroup as String: accessGroup] as CFDictionary)
        #endif
    }

    // MARK: - Низкий уровень

    /// `accessGroup == nil` — все группы приложения при поиске, основная (первая) при добавлении.
    private static func baseQuery(_ service: String, _ account: String, _ accessGroup: String? = nil) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }

    public static func setData(_ data: Data, service: String = service, account: String, accessGroup: String? = nil) throws {
        var query = baseQuery(service, account, accessGroup)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeychainError.unexpectedStatus(status) }

        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = passwordAccessibility
        query[kSecAttrLabel as String] = itemLabel
        let addStatus = SecItemAdd(query as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw KeychainError.unexpectedStatus(addStatus) }
    }

    public static func data(service: String = service, account: String, accessGroup: String? = nil) throws -> Data? {
        var query = baseQuery(service, account, accessGroup)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainError.unexpectedStatus(status)
        }
        return data
    }

    /// Название записи, без чтения секрета (macOS не спрашивает доступ).
    public static func label(service: String = service, account: String = credentialsAccount, accessGroup: String? = nil) -> String? {
        var query = baseQuery(service, account, accessGroup)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let attributes = result as? [String: Any] else { return nil }
        return attributes[kSecAttrLabel as String] as? String
    }

    /// Пересоздаёт запись с теми же паролями, если у неё старое название
    /// (название попадает и в список доступа записи, поэтому его не переименовать на месте).
    public static func refreshLabelIfNeeded(_ passwords: [UUID: String], service: String = service, account: String = credentialsAccount, accessGroup: String? = nil) {
        guard let current = label(service: service, account: account, accessGroup: accessGroup), current != itemLabel else { return }
        guard (try? delete(service: service, account: account, accessGroup: accessGroup)) != nil else { return }
        try? saveAll(passwords, service: service, account: account, accessGroup: accessGroup)
    }

    /// Есть ли запись, без чтения секрета (macOS не спрашивает доступ).
    public static func exists(service: String = service, account: String, accessGroup: String? = nil) -> Bool {
        var query = baseQuery(service, account, accessGroup)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    public static func delete(service: String = service, account: String, accessGroup: String? = nil) throws {
        let status = SecItemDelete(baseQuery(service, account, accessGroup) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}
