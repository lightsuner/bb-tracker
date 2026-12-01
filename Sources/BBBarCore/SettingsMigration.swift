import Foundation

/// Mac: перенос настроек со старого bundle id `com.bestbarista.bbbar` на `com.turretlabs.bbbar`.
/// Точки, коэффициент, отказы во входе, вариант входа и окна копируются один раз; старые
/// настройки остаются как есть (можно вернуться на старую сборку). Пароли не переносятся:
/// они в Keychain (`KeychainStore.service`), и запись та же.
public enum SettingsMigration {
    public static let legacyDomain = "com.bestbarista.bbbar"
    static let doneKey = "migratedFrom.com.bestbarista.bbbar"
    /// Автозапуск привязан к bundle id: при первом запуске под новым id объект входа регистрируется заново.
    static let skippedKeys: Set<String> = ["launchAtLogin.initialized", "launchAtLogin.bundlePath"]

    /// `legacy` — старые настройки (`UserDefaults.persistentDomain(forName: legacyDomain)`).
    /// Возвращает `true`, если что-то перенесли. Ключи, которые уже есть в новых настройках, не трогает.
    @discardableResult
    public static func migrate(legacy: [String: Any]?, into defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: doneKey) else { return false }
        defaults.set(true, forKey: doneKey)
        guard let legacy, defaults.object(forKey: PointStore.pointsKey) == nil else { return false }
        var copied = false
        for (key, value) in legacy where !skippedKeys.contains(key) && defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
            copied = true
        }
        return copied
    }

    /// Обычный запуск Mac-приложения: из старых настроек в текущие.
    public static func migrateStandard() {
        let defaults = UserDefaults.standard
        guard Bundle.main.bundleIdentifier != legacyDomain else { return }
        migrate(legacy: defaults.persistentDomain(forName: legacyDomain), into: defaults)
    }
}
