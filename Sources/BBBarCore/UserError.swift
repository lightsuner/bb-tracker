import Foundation
import Security

/// Ошибка для человека: что случилось и что делать — по-русски, без кодов и путей.
/// Технические подробности (`details`) — под «Подробнее», для разбора проблемы.
public struct UserError: Error, Equatable, Sendable {
    /// Что случилось и что делать.
    public var message: String
    /// Технические подробности: коды, адреса, ответ сервера. Без паролей.
    public var details: String?

    public init(message: String, details: String? = nil) {
        self.message = message
        self.details = details
    }

    /// Нет пароля точки в Keychain.
    public static let noPassword = UserError(message: "Нет пароля для этой точки. Введите его в настройках точки.")

    /// Отказ во входе, сохранённый с прошлых попыток: автообновление точки остановлено.
    public static func signInBlocked(_ message: String) -> UserError {
        UserError(message: message + " Автообновление этой точки остановлено, чтобы MoMa не заблокировал аккаунт: исправьте пароль в настройках или обновите вручную.")
    }

    /// Запрос отменён (обновление прервали), а не сломался: такое не показываем как ошибку.
    public static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let error = error as? URLError { return error.code == .cancelled }
        let ns = error as NSError
        return ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled
    }

    public init(_ error: Error) {
        switch error {
        case let error as UserError:
            self = error
        case let error as MoMaError:
            self = Self.describe(error)
        case let error as RatesError:
            self = Self.describe(error)
        case let error as KeychainStore.KeychainError:
            self = Self.describe(error)
        case let error as URLError:
            self = Self.describe(error)
        default:
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain {
                self = Self.describe(URLError(URLError.Code(rawValue: ns.code)))
            } else {
                self = UserError(message: "Что-то пошло не так: \(error.localizedDescription)", details: "\(ns.domain) \(ns.code)")
            }
        }
    }

    // MARK: - MoMa

    private static func describe(_ error: MoMaError) -> UserError {
        let details = error.errorDescription
        switch error {
        case .signInFailed(let status, _):
            if status == 429 {
                return UserError(message: "MoMa временно не пускает: слишком много попыток входа. Подождите и попробуйте позже.", details: details)
            }
            return UserError(message: "MoMa не принял логин или пароль. Проверьте их в настройках точки.", details: details)
        case .noToken:
            return UserError(message: "MoMa ответил на вход, но не выдал доступ. Попробуйте позже.", details: details)
        case .http(_, let status, _):
            switch status {
            case 401, 403:
                return UserError(message: "MoMa не дал доступ к данным этой точки. Проверьте, что у аккаунта есть доступ к дашборду.", details: details)
            case 404:
                return UserError(message: "MoMa не нашёл данные: возможно, сервис изменился. Обновите BBBar или сообщите разработчику.", details: details)
            case 429:
                return UserError(message: "MoMa просит подождать: слишком много запросов. Данные обновятся позже сами.", details: details)
            case 500...599:
                return UserError(message: "Сервер MoMa сейчас не работает (ошибка \(status)). Данные обновятся сами, когда он заработает.", details: details)
            default:
                return UserError(message: "MoMa ответил ошибкой \(status). Попробуйте обновить позже.", details: details)
            }
        case .badResponse:
            return UserError(message: "MoMa прислал данные в непонятном виде. Попробуйте позже; если повторяется — сообщите разработчику.", details: details)
        }
    }

    // MARK: - Курсы

    private static func describe(_ error: RatesError) -> UserError {
        switch error {
        case .missing(let currency, false):
            return UserError(
                message: "Часть выручки в \(currency), а курсы ЕЦБ не загрузились — сумму в евро не посчитать. Попробуйте обновить позже.",
                details: "ecb.europa.eu недоступен")
        case .missing(let currency, true):
            return UserError(
                message: "В курсах ЕЦБ нет валюты \(currency) — эту выручку не перевести в евро.",
                details: "Нет курса \(currency) в eurofxref-daily.xml")
        }
    }

    // MARK: - Keychain

    private static func describe(_ error: KeychainStore.KeychainError) -> UserError {
        switch error {
        case .unexpectedStatus(let status):
            let details = "Keychain: \(SecCopyErrorMessageString(status, nil) as String? ?? "код") (\(status))"
            switch status {
            case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed:
                return UserError(message: "Нет доступа к паролям в Keychain. Разрешите доступ BBBar (лучше «Разрешать всегда») и обновите.", details: details)
            case errSecMissingEntitlement:
                return UserError(message: "У этой сборки BBBar нет права на Keychain. Переустановите приложение.", details: details)
            default:
                return UserError(message: "Не удалось прочитать или сохранить пароль в Keychain.", details: details)
            }
        }
    }

    // MARK: - Сеть

    private static func describe(_ error: URLError) -> UserError {
        let details = "URLError \(error.code.rawValue)\(error.failingURL.map { " — \($0.host ?? "")" } ?? "")"
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            return UserError(message: "Нет подключения к интернету. Данные обновятся, когда сеть появится.", details: details)
        case .timedOut:
            return UserError(message: "MoMa не ответил вовремя. Проверьте интернет; данные обновятся позже сами.", details: details)
        case .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost:
            return UserError(message: "Не удаётся связаться с сервером. Проверьте интернет или VPN.", details: details)
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected:
            return UserError(message: "Не удалось установить защищённое соединение. Проверьте дату и время на устройстве и сеть (публичный Wi-Fi, VPN).", details: details)
        case .cancelled:
            return UserError(message: "Запрос отменён.", details: details)
        default:
            return UserError(message: "Ошибка сети. Проверьте интернет и попробуйте обновить.", details: details)
        }
    }
}
