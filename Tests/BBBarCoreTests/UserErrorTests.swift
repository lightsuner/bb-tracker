import Foundation
import Security
import Testing
@testable import BBBarCore

@Suite("Понятные ошибки")
struct UserErrorTests {
    /// Текст для человека: по-русски, без кодов HTTP, путей и английских слов из API.
    func isHuman(_ e: UserError) -> Bool {
        let banned = ["HTTP", "/v1/", "URLError", "NSURL", "Keychain:", "{", "errSec", "widget", "null"]
        return !e.message.isEmpty && banned.allSatisfy { !e.message.contains($0) }
            && e.message.range(of: "[А-Яа-яЁё]", options: .regularExpression) != nil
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
        #expect(isHuman(.signInBlocked("MoMa не принял логин или пароль.")))
        #expect(UserError(UserError.noPassword) == .noPassword)
        struct Strange: LocalizedError { var errorDescription: String? { "сломалось" } }
        let e = UserError(Strange())
        #expect(e.message.contains("сломалось"))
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
