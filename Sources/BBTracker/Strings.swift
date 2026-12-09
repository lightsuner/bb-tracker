import BBTrackerCore

// Тексты приложения для Mac (строка меню, окно, настройки). Общие с iPhone — в BBTrackerUI/Strings.swift.

extension L {
    /// Название приложения на экране (Dock, окна, меню); внутри проекта оно по-прежнему BBTracker.
    static let appName = "BB Tracker"
    static var settingsWindowTitle: String { tr(en: "\(appName) Settings", ru: "Настройки \(appName)") }
    static var settingsIntro: String {
        tr(en: "Passwords are stored in this Mac's Keychain. Formula: (monthly revenue − threshold) × point coefficient × your %.",
           ru: "Пароли хранятся в Keychain этого Mac. Формула: (выручка за месяц − порог) × коэффициент точки × ваш %.")
    }
    static var launchAtLogin: String { tr(en: "Open \(appName) at login", ru: "Запускать \(appName) при входе в систему") }
    static var launchAtLoginNeedsApproval: String {
        tr(en: "macOS is waiting for approval in Login Items.", ru: "macOS ждёт подтверждения в «Объектах входа».")
    }
    static var openSystemSettings: String { tr(en: "Open Settings", ru: "Открыть настройки") }
    static func launchAtLoginFailed(enabling: Bool, _ description: String) -> Phrase {
        enabling
            ? Phrase(en: "Could not turn on open at login: \(description)", ru: "Не удалось включить автозапуск: \(description)")
            : Phrase(en: "Could not turn off open at login: \(description)", ru: "Не удалось выключить автозапуск: \(description)")
    }
    static var edit: String { tr(en: "Edit", ru: "Изменить") }
    static var deletePoint: String { tr(en: "Delete point", ru: "Удалить точку") }
    static var legendSignedIn: String { tr(en: "signed in", ru: "вход прошёл") }
    static var legendRejected: String { tr(en: "sign-in rejected", ru: "вход отклонён") }
    static var legendUnknown: String { tr(en: "no login/password or not checked", ru: "нет логина/пароля или не проверено") }
    static func pointTitle(_ name: String) -> String { tr(en: "Point “\(name)”", ru: "Точка «\(name)»") }
    static var howToCalculate: String { tr(en: "How to calculate?", ru: "Как посчитать?") }
    static var checkSignInAndSave: String { tr(en: "Check sign-in and save", ru: "Проверить вход и сохранить") }
    static var settingsFootnote: String {
        tr(en: " The coefficient and threshold are in the point settings.", ru: " Коэффициент и порог — в настройках точки.")
    }
    static var openApp: String { tr(en: "Open app", ru: "Открыть приложение") }
    static var quit: String { tr(en: "Quit", ru: "Выйти") }
}
