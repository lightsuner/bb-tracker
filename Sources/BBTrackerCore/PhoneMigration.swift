import Foundation

/// iPhone: перенос данных приложения прежних версий (bundle id `com.turretlabs.bbbar`) при первом запуске.
///
/// Для iOS новое имя — новое приложение со своей песочницей: настроек старого оно не видит. Но всё
/// нужное лежит в записях Keychain прежней общей группы (`<Team ID>.com.turretlabs.bbbar.shared`,
/// она есть в правах приложения): пароли, отказы во входе, `WidgetSettings` (точки, вариант входа,
/// язык) и сводка виджета. Записи переносятся целиком (`SecItemUpdate`: имя и группа, секрет не
/// читается) — заодно старое приложение и его виджет перестают входить в MoMa параллельно с новым.
/// Затем точки, вариант входа и язык из `WidgetSettings` пишутся в настройки приложения.
/// Готово — только если все шаги прошли (заблокированный телефон — повтор при следующем запуске).
public enum PhoneMigration {
    public struct Item: Sendable {
        let legacyService: String
        let service: String
        let account: String
        /// Искать и в группе по умолчанию старого приложения (пароли до появления виджета).
        let alsoAppGroup: Bool

        public init(legacyService: String, service: String, account: String, alsoAppGroup: Bool = false) {
            self.legacyService = legacyService
            self.service = service
            self.account = account
            self.alsoAppGroup = alsoAppGroup
        }
    }

    public static let items: [Item] = [
        Item(legacyService: KeychainStore.legacyService, service: KeychainStore.service,
             account: KeychainStore.credentialsAccount, alsoAppGroup: true),
        Item(legacyService: "\(AppIdentity.legacyID).sign-in-rejections", service: SharedKeychain.rejectionsService, account: "default"),
        Item(legacyService: "\(AppIdentity.legacyID).widget-settings", service: WidgetSettings.service, account: "default"),
        Item(legacyService: "\(AppIdentity.legacyID).widget-summary", service: SharedSummaryStore.service, account: "summary"),
    ]

    static let doneKey = "migratedFrom.\(AppIdentity.legacyID)"

    /// `group` — текущая общая группа (`SharedKeychain.group`). Возвращает `true`, если перенос завершён
    /// (в том числе если переносить было нечего). Тесты передают свои `items`, `settingsService` и `defaults`.
    @MainActor @discardableResult
    public static func run(group: String, defaults: UserDefaults = .standard, items: [Item] = items,
                           settingsService: String = WidgetSettings.service,
                           preferredLanguages: () -> [String] = { Locale.preferredLanguages }) -> Bool {
        guard !defaults.bool(forKey: doneKey) else { return true }
        guard let prefix = group.split(separator: ".").first.map(String.init) else { return false }
        let legacyShared = "\(prefix).\(AppIdentity.legacyID).shared"
        let legacyApp = "\(prefix).\(AppIdentity.legacyID)"
        do {
            for item in items {
                try KeychainStore.migrateLegacy(from: item.legacyService, to: item.service, account: item.account,
                                                accessGroup: group,
                                                legacyAccessGroups: item.alsoAppGroup ? [legacyShared, legacyApp] : [legacyShared])
            }
            let settingsData = try SharedKeychainItem(service: settingsService, account: "default", accessGroup: group).read()
            if let settingsData, let settings = try? JSONDecoder().decode(WidgetSettings.self, from: settingsData) {
                restore(settings, into: defaults, preferredLanguages: preferredLanguages())
            }
        } catch {
            return false
        }
        defaults.set(true, forKey: doneKey)
        return true
    }

    /// Точки, вариант входа и язык — в настройки приложения, если там ещё нет точек.
    @MainActor static func restore(_ settings: WidgetSettings, into defaults: UserDefaults, preferredLanguages: [String]) {
        guard defaults.object(forKey: PointStore.pointsKey) == nil, !settings.points.isEmpty,
              let data = try? JSONEncoder().encode(settings.points) else { return }
        defaults.set(data, forKey: PointStore.pointsKey)
        if let route = settings.signInRoute {
            SignInRouteMemory(defaults: defaults).set(route, for: MoMaClient.defaultBaseURL)
        }
        // В `WidgetSettings` — язык, на котором был интерфейс. Выбором его сохраняем, только если он
        // не совпадает с языком системы (иначе «как в системе» осталось бы и так).
        if let language = settings.language, defaults.string(forKey: LanguageSettings.defaultsKey) == nil,
           AppLanguage.resolve(preference: nil, preferred: preferredLanguages) != language {
            defaults.set(language.rawValue, forKey: LanguageSettings.defaultsKey)
        }
    }
}
