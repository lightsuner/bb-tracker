import Foundation
import Security

/// Ошибка для человека: что случилось и что делать — без кодов и путей.
/// Текст хранится на всех языках (`Phrase`) и показывается на текущем: после смены языка
/// уже показанные ошибки тоже переводятся. Технические подробности (`details`) — под «Подробнее».
public struct UserError: Error, Equatable, Sendable {
    /// Что случилось и что делать — на всех языках.
    public var phrase: Phrase
    /// Технические подробности: коды, адреса, ответ сервера. Без паролей.
    public var details: String?

    /// Текст на текущем языке интерфейса.
    public var message: String { phrase() }

    public func message(in language: AppLanguage) -> String { phrase(language) }

    public init(_ phrase: Phrase, details: String? = nil) {
        self.phrase = phrase
        self.details = details
    }

    /// Готовый текст, одинаковый на всех языках (например, из системы).
    public init(message: String, details: String? = nil) {
        self.init(Phrase(verbatim: message), details: details)
    }

    /// Нет пароля точки в Keychain.
    public static let noPassword = UserError(L.Errors.noPassword)

    /// Отказ во входе, сохранённый с прошлых попыток: автообновление точки остановлено.
    public static func signInBlocked(_ reason: UserError) -> UserError {
        UserError(reason.phrase + L.Errors.autoRefreshStopped)
    }

    // MARK: - Отказ во входе между запусками

    /// Для `PointStore.setRejected`: текст на всех языках одной строкой (JSON).
    public var storedText: String {
        (try? JSONEncoder().encode(phrase)).flatMap { String(data: $0, encoding: .utf8) } ?? message
    }

    /// Обратно из `PointStore.rejectedSignIn`. Записи прежних версий — простой текст — показываются как есть.
    public init(storedText: String) {
        if let data = storedText.data(using: .utf8), let phrase = try? JSONDecoder().decode(Phrase.self, from: data) {
            self.init(phrase)
        } else {
            self.init(message: storedText)
        }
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
                self = UserError(L.Errors.unknown(error.localizedDescription), details: "\(ns.domain) \(ns.code)")
            }
        }
    }

    // MARK: - MoMa

    private static func describe(_ error: MoMaError) -> UserError {
        let details = error.errorDescription
        switch error {
        case .signInFailed(let status, _):
            if status == 429 {
                return UserError(L.Errors.tooManySignIns, details: details)
            }
            return UserError(L.Errors.wrongCredentials, details: details)
        case .noToken:
            return UserError(L.Errors.noToken, details: details)
        case .http(_, let status, _):
            switch status {
            case 401, 403:
                return UserError(L.Errors.noAccess, details: details)
            case 404:
                return UserError(L.Errors.notFound, details: details)
            case 429:
                return UserError(L.Errors.rateLimited, details: details)
            case 500...599:
                return UserError(L.Errors.serverDown(status), details: details)
            default:
                return UserError(L.Errors.httpError(status), details: details)
            }
        case .badResponse:
            return UserError(L.Errors.badResponse, details: details)
        }
    }

    // MARK: - Курсы

    private static func describe(_ error: RatesError) -> UserError {
        switch error {
        case .missing(let currency, false):
            return UserError(L.Errors.ratesNotLoaded(currency), details: L.ecbUnavailable)
        case .missing(let currency, true):
            return UserError(L.Errors.noRate(currency), details: L.ecbNoRate(currency))
        }
    }

    // MARK: - Keychain

    private static func describe(_ error: KeychainStore.KeychainError) -> UserError {
        switch error {
        case .unexpectedStatus(let status):
            let details = "Keychain: \(SecCopyErrorMessageString(status, nil) as String? ?? L.keychainCodeWord) (\(status))"
            switch status {
            case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed:
                return UserError(L.Errors.keychainDenied, details: details)
            case errSecMissingEntitlement:
                return UserError(L.Errors.keychainEntitlement, details: details)
            default:
                return UserError(L.Errors.keychainFailed, details: details)
            }
        }
    }

    // MARK: - Сеть

    private static func describe(_ error: URLError) -> UserError {
        let details = "URLError \(error.code.rawValue)\(error.failingURL.map { " — \($0.host ?? "")" } ?? "")"
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            return UserError(L.Errors.offline, details: details)
        case .timedOut:
            return UserError(L.Errors.timedOut, details: details)
        case .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost:
            return UserError(L.Errors.cannotConnect, details: details)
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected:
            return UserError(L.Errors.insecure, details: details)
        case .cancelled:
            return UserError(L.Errors.cancelled, details: details)
        default:
            return UserError(L.Errors.network, details: details)
        }
    }
}
