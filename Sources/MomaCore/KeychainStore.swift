import Foundation
import Security

/// Пароли точек в Keychain (связка «Вход»).
///
/// Все пароли лежат **одной записью** (JSON `{id точки: пароль}`), и приложение читает её
/// один раз за запуск. Поэтому macOS спрашивает доступ не чаще одного раза — и не спрашивает
/// вовсе после «Разрешать всегда», пока подпись приложения не меняется.
public enum KeychainStore {
    /// Имя осталось от первой версии (MomaBar), чтобы сохранённые пароли не потерялись.
    public static let service = "com.moma.bar.point-password"
    /// Запись со всеми паролями.
    public static let credentialsAccount = "credentials.v2"

    public enum KeychainError: LocalizedError {
        case unexpectedStatus(OSStatus)

        public var errorDescription: String? {
            switch self {
            case .unexpectedStatus(let status):
                let message = SecCopyErrorMessageString(status, nil) as String? ?? "код \(status)"
                return "Keychain: \(message)"
            }
        }
    }

    // MARK: - Все пароли одной записью

    /// `nil` — записи ещё нет (первый запуск или старая версия с отдельными записями).
    public static func loadAll(account: String = credentialsAccount) throws -> [UUID: String]? {
        guard let data = try data(account: account) else { return nil }
        let raw = (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
        return Dictionary(uniqueKeysWithValues: raw.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
    }

    public static func saveAll(_ passwords: [UUID: String], account: String = credentialsAccount) throws {
        let raw = Dictionary(uniqueKeysWithValues: passwords.map { ($0.key.uuidString, $0.value) })
        try setData(try JSONEncoder().encode(raw), account: account)
    }

    // MARK: - Отдельные записи (первые версии: одна запись на точку)

    public static func setPassword(_ password: String, for id: UUID) throws {
        try setData(Data(password.utf8), account: id.uuidString)
    }

    public static func password(for id: UUID) throws -> String? {
        try data(account: id.uuidString).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Есть ли запись, без чтения секрета (macOS не спрашивает доступ).
    public static func hasPassword(for id: UUID) -> Bool {
        exists(account: id.uuidString)
    }

    public static func deletePassword(for id: UUID) throws {
        try delete(account: id.uuidString)
    }

    // MARK: - Низкий уровень

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    public static func setData(_ data: Data, account: String) throws {
        var query = baseQuery(account)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeychainError.unexpectedStatus(status) }

        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        query[kSecAttrLabel as String] = "BBBar: пароли MOMA"
        let addStatus = SecItemAdd(query as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw KeychainError.unexpectedStatus(addStatus) }
    }

    public static func data(account: String) throws -> Data? {
        var query = baseQuery(account)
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

    public static func exists(account: String) -> Bool {
        var query = baseQuery(account)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    public static func delete(account: String) throws {
        let status = SecItemDelete(baseQuery(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}
