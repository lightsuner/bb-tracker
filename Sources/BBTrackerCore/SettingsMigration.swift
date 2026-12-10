import Foundation

/// Идентификаторы приложения: текущий и прежние (для переноса данных при первом запуске).
public enum AppIdentity {
    /// Bundle id Mac и iPhone; от него же — имена записей Keychain и группы (`<id>.passwords`, `<id>.shared`…).
    public static let id = "com.turretlabs.bbtracker"
    /// Прежний bundle id (до переименования в BB Tracker). Его записи Keychain и настройки переносятся.
    public static let legacyID = "com.turretlabs.bbbar"
    /// Ещё более ранний bundle id Mac.
    public static let olderLegacyID = "com.bestbarista.bbbar"
}

/// Mac: перенос настроек с прежних bundle id (`com.turretlabs.bbbar`, раньше — `com.bestbarista.bbbar`)
/// на текущий. Точки, коэффициент, отказы во входе, вариант входа, язык и окна копируются один раз;
/// старые настройки остаются как есть. Пароли переносит `PointStore` при первом чтении
/// (`KeychainStore.migrateLegacy`).
public enum SettingsMigration {
    /// Прежние домены настроек, от новых к старым: берётся первый, где есть точки.
    public static let legacyDomains = [AppIdentity.legacyID, AppIdentity.olderLegacyID]
    static func doneKey(_ domain: String) -> String { "migratedFrom.\(domain)" }
    /// Автозапуск привязан к bundle id: при первом запуске под новым id объект входа регистрируется заново.
    static let skippedKeys: Set<String> = ["launchAtLogin.initialized", "launchAtLogin.bundlePath"]

    /// `legacy` — старые настройки (`UserDefaults.persistentDomain(forName: domain)`).
    /// Возвращает `true`, если что-то перенесли. Ключи, которые уже есть в новых настройках, не трогает.
    @discardableResult
    public static func migrate(legacy: [String: Any]?, into defaults: UserDefaults, from domain: String = AppIdentity.legacyID) -> Bool {
        guard !defaults.bool(forKey: doneKey(domain)) else { return false }
        defaults.set(true, forKey: doneKey(domain))
        guard let legacy, defaults.object(forKey: PointStore.pointsKey) == nil else { return false }
        var copied = false
        for (key, value) in legacy where !skippedKeys.contains(key) && defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
            copied = true
        }
        return copied
    }

    /// Обычный запуск Mac-приложения: из прежних настроек в текущие (до создания `PointStore`).
    public static func migrateStandard() {
        let defaults = UserDefaults.standard
        guard let current = Bundle.main.bundleIdentifier, !legacyDomains.contains(current) else { return }
        for domain in legacyDomains {
            migrate(legacy: defaults.persistentDomain(forName: domain), into: defaults, from: domain)
        }
    }
}
