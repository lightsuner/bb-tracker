import Foundation

// Тексты BBTrackerCore: ошибки, заголовок итога, подписи данных. Английский — запасной язык.

extension AppLanguage {
    /// Название на самом языке — в выборе языка.
    public var nativeName: String {
        switch self {
        case .en: return "English"
        case .ru: return "Русский"
        }
    }
}

extension L {
    /// «Ваша прибыль за» перед месяцем.
    public static let profitTitlePrefix = Phrase(en: "Your profit for", ru: "Ваша прибыль за")

    /// Примечание о курсе: «Курс ЕЦБ на 2026-11-30».
    public static func ecbRate(date: String) -> String {
        tr(en: "ECB rate as of \(date)", ru: "Курс ЕЦБ на \(date)")
    }

    /// Имя тестовой точки (BBTRACKER_MOCK=1).
    public static func mockPointName(_ number: Int) -> String {
        tr(en: "Test point \(number)", ru: "Тестовая точка \(number)")
    }

    // MARK: - Подробности ошибок (для разбора, под «Подробнее»)

    public static var moMaSignInFailed: String { tr(en: "Could not sign in to MoMa", ru: "Не удалось войти в MoMa") }
    public static var moMaNoToken: String { tr(en: "MoMa answered the sign-in without a token", ru: "MoMa ответил на вход, но без токена") }
    public static func moMaBadResponse(_ detail: String) -> String {
        tr(en: "Unexpected MoMa response: \(detail)", ru: "Непонятный ответ MoMa: \(detail)")
    }
    public static func moMaWidget(_ type: Int) -> String { tr(en: "widget \(type)", ru: "виджет \(type)") }
    public static func moMaWidgetNoSales(_ type: Int) -> String {
        tr(en: "widget \(type) has no sales rows", ru: "виджет \(type) без строк продаж")
    }
    public static func moMaWidgetNotJSON(_ type: Int) -> String {
        tr(en: "widget \(type) is not JSON", ru: "виджет \(type) не JSON")
    }
    public static func keychainCode(_ status: Int32) -> String { tr(en: "code \(status)", ru: "код \(status)") }
    public static var keychainCodeWord: String { tr(en: "code", ru: "код") }
    public static var ecbUnavailable: String { tr(en: "ecb.europa.eu is unavailable", ru: "ecb.europa.eu недоступен") }
    public static func ecbNoRate(_ currency: String) -> String {
        tr(en: "No \(currency) rate in eurofxref-daily.xml", ru: "Нет курса \(currency) в eurofxref-daily.xml")
    }
}

/// Тексты ошибок для человека: что случилось и что делать.
extension L {
    public enum Errors {
        public static let noPassword = Phrase(
            en: "There is no password for this point. Enter it in the point settings.",
            ru: "Нет пароля для этой точки. Введите его в настройках точки.")
        public static let autoRefreshStopped = Phrase(
            en: " Auto-refresh for this point is stopped so that MoMa does not lock the account: fix the password in settings or refresh manually.",
            ru: " Автообновление этой точки остановлено, чтобы MoMa не заблокировал аккаунт: исправьте пароль в настройках или обновите вручную.")
        public static func unknown(_ description: String) -> Phrase {
            Phrase(en: "Something went wrong: \(description)", ru: "Что-то пошло не так: \(description)")
        }

        // MoMa
        public static let tooManySignIns = Phrase(
            en: "MoMa is temporarily refusing sign-in: too many attempts. Wait and try again later.",
            ru: "MoMa временно не пускает: слишком много попыток входа. Подождите и попробуйте позже.")
        public static let wrongCredentials = Phrase(
            en: "MoMa did not accept the login or password. Check them in the point settings.",
            ru: "MoMa не принял логин или пароль. Проверьте их в настройках точки.")
        public static let noToken = Phrase(
            en: "MoMa answered the sign-in but did not grant access. Try again later.",
            ru: "MoMa ответил на вход, но не выдал доступ. Попробуйте позже.")
        public static let noAccess = Phrase(
            en: "MoMa did not give access to this point's data. Check that the account has access to the dashboard.",
            ru: "MoMa не дал доступ к данным этой точки. Проверьте, что у аккаунта есть доступ к дашборду.")
        public static let notFound = Phrase(
            en: "MoMa did not find the data: the service may have changed. Update BB Tracker or tell the developer.",
            ru: "MoMa не нашёл данные: возможно, сервис изменился. Обновите BB Tracker или сообщите разработчику.")
        public static let rateLimited = Phrase(
            en: "MoMa asks to wait: too many requests. The data will refresh later on its own.",
            ru: "MoMa просит подождать: слишком много запросов. Данные обновятся позже сами.")
        public static func serverDown(_ status: Int) -> Phrase {
            Phrase(en: "The MoMa server is down right now (error \(status)). The data will refresh on its own when it is back.",
                   ru: "Сервер MoMa сейчас не работает (ошибка \(status)). Данные обновятся сами, когда он заработает.")
        }
        public static func httpError(_ status: Int) -> Phrase {
            Phrase(en: "MoMa replied with error \(status). Try refreshing later.",
                   ru: "MoMa ответил ошибкой \(status). Попробуйте обновить позже.")
        }
        public static let badResponse = Phrase(
            en: "MoMa sent data in an unexpected form. Try again later; if it keeps happening, tell the developer.",
            ru: "MoMa прислал данные в непонятном виде. Попробуйте позже; если повторяется — сообщите разработчику.")

        // Курсы
        public static func ratesNotLoaded(_ currency: String) -> Phrase {
            Phrase(en: "Part of the revenue is in \(currency), but the ECB rates did not load, so the euro total cannot be calculated. Try refreshing later.",
                   ru: "Часть выручки в \(currency), а курсы ЕЦБ не загрузились — сумму в евро не посчитать. Попробуйте обновить позже.")
        }
        public static func noRate(_ currency: String) -> Phrase {
            Phrase(en: "The ECB rates have no \(currency), so this revenue cannot be converted to euros.",
                   ru: "В курсах ЕЦБ нет валюты \(currency) — эту выручку не перевести в евро.")
        }

        // Keychain
        public static let keychainDenied = Phrase(
            en: "No access to the passwords in the Keychain. Allow BB Tracker access (preferably “Always Allow”) and refresh.",
            ru: "Нет доступа к паролям в Keychain. Разрешите доступ BB Tracker (лучше «Разрешать всегда») и обновите.")
        public static let keychainEntitlement = Phrase(
            en: "This BB Tracker build has no Keychain entitlement. Reinstall the app.",
            ru: "У этой сборки BB Tracker нет права на Keychain. Переустановите приложение.")
        public static let keychainFailed = Phrase(
            en: "Could not read or save the password in the Keychain.",
            ru: "Не удалось прочитать или сохранить пароль в Keychain.")

        // Сеть
        public static let offline = Phrase(
            en: "No internet connection. The data will refresh when the network is back.",
            ru: "Нет подключения к интернету. Данные обновятся, когда сеть появится.")
        public static let timedOut = Phrase(
            en: "MoMa did not answer in time. Check the internet; the data will refresh later on its own.",
            ru: "MoMa не ответил вовремя. Проверьте интернет; данные обновятся позже сами.")
        public static let cannotConnect = Phrase(
            en: "Cannot reach the server. Check the internet or VPN.",
            ru: "Не удаётся связаться с сервером. Проверьте интернет или VPN.")
        public static let insecure = Phrase(
            en: "Could not establish a secure connection. Check the date and time on the device and the network (public Wi-Fi, VPN).",
            ru: "Не удалось установить защищённое соединение. Проверьте дату и время на устройстве и сеть (публичный Wi-Fi, VPN).")
        public static let cancelled = Phrase(en: "The request was cancelled.", ru: "Запрос отменён.")
        public static let network = Phrase(
            en: "Network error. Check the internet and try refreshing.",
            ru: "Ошибка сети. Проверьте интернет и попробуйте обновить.")
    }
}
