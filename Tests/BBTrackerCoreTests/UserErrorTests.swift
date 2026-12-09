import Foundation
import Security
import Testing
@testable import BBTrackerCore

@Suite("Понятные ошибки", .language(.ru))
struct UserErrorTests {
    /// Текст для человека: без кодов HTTP, путей и слов из API; по-русски — с кириллицей,
    /// по-английски — без неё.
    func isHuman(_ e: UserError) -> Bool {
        let banned = ["HTTP", "/v1/", "URLError", "NSURL", "Keychain:", "{", "errSec", "widget", "null"]
        let ru = e.message(in: .ru), en = e.message(in: .en)
        return [ru, en].allSatisfy { text in !text.isEmpty && banned.allSatisfy { !text.contains($0) } }
            && ru.range(of: "[А-Яа-яЁё]", options: .regularExpression) != nil
            && en.range(of: "[А-Яа-яЁё]", options: .regularExpression) == nil
            && ru != en
    }

    @Test("Неверный логин или пароль; 429 — подождать", arguments: [(401, "логин или пароль"), (403, "логин или пароль"), (429, "Подождите")])
    func signIn(status: Int, phrase: String) {
        let e = UserError(MoMaError.signInFailed(status: status, detail: "/v1/auth/signin {username} → HTTP \(status) nope"))
        #expect(isHuman(e))
        #expect(e.message.contains(phrase))
        #expect(e.details?.contains("HTTP \(status)") == true)   // подробности сохранены
    }

    @Test("Ответы сервера MoMa", arguments: [
        (500, "не работает"), (503, "не работает"), (401, "доступ"), (403, "доступ"), (404, "не нашёл"), (429, "подождать"), (418, "ошибкой 418"),
    ])
    func http(status: Int, phrase: String) {
        let e = UserError(MoMaError.http(path: "виджет 53", status: status, body: "<html>"))
        #expect(isHuman(e))
        #expect(e.message.contains(phrase))
        #expect(!e.message.contains("<html>"))
    }

    @Test("Непонятный ответ и вход без токена")
    func badResponse() {
        #expect(isHuman(UserError(MoMaError.badResponse("виджет 53 без строк продаж"))))
        #expect(isHuman(UserError(MoMaError.noToken)))
    }

    @Test("Сеть", arguments: [
        (URLError.Code.notConnectedToInternet, "интернет"), (.timedOut, "вовремя"), (.cannotFindHost, "связаться"),
        (.serverCertificateUntrusted, "защищённое"), (.badServerResponse, "сети"),
    ])
    func network(code: URLError.Code, phrase: String) {
        let e = UserError(URLError(code))
        #expect(isHuman(e))
        #expect(e.message.contains(phrase))
        // То же через NSError (так ошибки приходят из части системных API).
        #expect(UserError(NSError(domain: NSURLErrorDomain, code: code.rawValue)).message == e.message)
    }

    @Test("Keychain: отказ в доступе, нет прав, другое", arguments: [
        (errSecUserCanceled, "Разрешите"), (errSecAuthFailed, "Разрешите"), (errSecInteractionNotAllowed, "Разрешите"),
        (errSecMissingEntitlement, "Переустановите"), (errSecDuplicateItem, "пароль"),
    ])
    func keychain(status: OSStatus, phrase: String) {
        let e = UserError(KeychainStore.KeychainError.unexpectedStatus(status))
        #expect(isHuman(e))
        #expect(e.message.contains(phrase))
        #expect(e.details?.contains("\(status)") == true)
    }

    @Test("Курсы ЕЦБ: не загрузились или нет валюты")
    func rates() {
        let notLoaded = UserError(RatesError.missing(currency: "CZK", ratesLoaded: false))
        let noCurrency = UserError(RatesError.missing(currency: "XYZ", ratesLoaded: true))
        #expect(isHuman(notLoaded) && notLoaded.message.contains("CZK"))
        #expect(isHuman(noCurrency) && noCurrency.message.contains("XYZ"))
    }

    @Test("Готовые тексты и неизвестная ошибка")
    func fixed() {
        #expect(isHuman(.noPassword))
        #expect(isHuman(.signInBlocked(UserError(L.Errors.wrongCredentials))))
        #expect(UserError(UserError.noPassword) == .noPassword)
        struct Strange: LocalizedError { var errorDescription: String? { "сломалось" } }
        let e = UserError(Strange())
        #expect(e.message.contains("сломалось"))
    }

    @Test("Текст показывается на текущем языке и переводится после смены языка")
    func followsLanguage() {
        let e = UserError(URLError(.notConnectedToInternet))
        #expect(e.message.contains("интернет"))
        Localization.$override.withValue(.en) {
            #expect(e.message.contains("internet"))
        }
    }

    @Test("Отказ во входе между запусками: на всех языках; прежние записи — как есть")
    func storedRejection() {
        let e = UserError(MoMaError.signInFailed(status: 401, detail: "x"))
        let restored = UserError(storedText: e.storedText)
        #expect(restored.phrase == e.phrase)
        #expect(restored.details == nil)
        #expect(restored.message(in: .en).contains("login or password"))
        let legacy = UserError(storedText: "Неверный пароль")
        #expect(legacy.message(in: .ru) == "Неверный пароль" && legacy.message(in: .en) == "Неверный пароль")
        let blocked = UserError.signInBlocked(restored)
        #expect(blocked.message(in: .en).contains("Auto-refresh"))
        #expect(blocked.message(in: .ru).contains("Автообновление"))
    }

    @Test("Пароль не попадает в текст ошибки входа")
    func noPasswordLeak() async {
        let server = StubServer { _ in .text("nope", status: 401) }
        let client = MoMaClient(username: "user", password: "TopSecret123", baseURL: server.baseURL, session: server.session)
        do { try await client.signIn() } catch {
            let e = UserError(error)
            #expect(!e.message.contains("TopSecret123"))
            #expect(e.details?.contains("TopSecret123") == false)
        }
    }
}
