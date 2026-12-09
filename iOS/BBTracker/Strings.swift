import BBTrackerCore

// Тексты приложения для iPhone. Общие с Mac — в Sources/BBTrackerUI/Strings.swift.

extension L {
    static var settingsFooter: String {
        tr(en: "Passwords are stored in this iPhone's Keychain. Dot: green — signed in, red — rejected, gray — not checked.",
           ru: "Пароли хранятся в Keychain этого iPhone. Точка: зелёная — вход прошёл, красная — отклонён, серая — не проверено.")
    }
    static var done: String { tr(en: "Done", ru: "Готово") }
    static var moMaSignIn: String { tr(en: "MoMa sign-in", ru: "Вход в MoMa") }
    static var moMaPasswordKeep: String { tr(en: "MoMa password (keep current)", ru: "Пароль MoMa (оставить прежний)") }
    static var thresholdAndCoefficient: String { tr(en: "Threshold and coefficient", ru: "Порог и коэффициент") }
    static var howToCalculate: String {
        tr(en: "How to calculate the threshold and coefficient", ru: "Как посчитать порог и коэффициент")
    }
    static var checkAndSave: String { tr(en: "Check and save", ru: "Проверить и сохранить") }
    static func allPointsUpdated(_ time: String) -> String {
        tr(en: "all points, updated \(time)", ru: "по всем точкам, обновлено \(time)")
    }
    static var allPoints: String { tr(en: "all points", ru: "по всем точкам") }
    static var pointDeleted: String { tr(en: "Point deleted", ru: "Точка удалена") }
}
