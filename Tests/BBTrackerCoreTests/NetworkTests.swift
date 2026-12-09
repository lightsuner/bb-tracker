import Foundation
import Testing
@testable import BBTrackerCore

@Suite("Клиент MoMa")
struct MoMaClientTests {
    @Test("Вход: перебор вариантов, удачный запоминается")
    func signInRouteIsRemembered() async throws {
        let server = StubServer { request in
            request.path == "/v1/auth/signin" && request.json["userName"] != nil
                ? .json(["data": ["token": makeJWT()]])
                : .text("bad", status: 400)
        }
        let client = MoMaClient(username: "user", password: "secret", baseURL: server.baseURL, session: server.session)
        try await client.signIn()
        #expect(server.requests.count == 2)  // username → 400, userName → 200
        try await client.signIn()
        #expect(server.requests.count == 3)  // сразу удачный вариант
        #expect(await client.isSignedIn)
    }

    @Test("Отказ во входе: все попытки в тексте ошибки, без пароля")
    func signInFailureLists() async {
        let server = StubServer { _ in .text("nope", status: 401) }
        let client = MoMaClient(username: "user", password: "TopSecret123", baseURL: server.baseURL, session: server.session)
        do {
            try await client.signIn()
            Issue.record("вход не должен пройти")
        } catch let MoMaError.signInFailed(status, detail) {
            #expect(status == 401)
            #expect(detail.components(separatedBy: "\n").count == MoMaClient.signInRoutes.count)
            #expect(!detail.contains("TopSecret123"))
        } catch {
            Issue.record("неожиданная ошибка \(error)")
        }
        #expect(server.requests.count == MoMaClient.signInRoutes.count)
    }

    @Test("Ошибка 5xx при входе: дальше не перебираем")
    func signInStopsOnServerError() async {
        let server = StubServer { _ in .text("down", status: 503) }
        let client = MoMaClient(username: "u", password: "p", baseURL: server.baseURL, session: server.session)
        // Сбой сервера — не отказ во входе: точку не блокируем.
        await #expect(throws: MoMaError.http(path: "/v1/auth/signin", status: 503, body: "down")) { try await client.signIn() }
        #expect(server.requests.count == 1)
    }

    @Test("Ответ без токена → noToken")
    func noToken() async {
        let server = StubServer { _ in .json(["ok": true]) }
        let client = MoMaClient(username: "u", password: "p", baseURL: server.baseURL, session: server.session)
        await #expect(throws: MoMaError.noToken) { try await client.signIn() }
    }

    @Test("Данные: entityId из JWT, токен в заголовке, раскладка один раз на оба виджета")
    func fetchDashboard() async throws {
        let server = StubServer(handler: momaHandler(revenueThisMonth: 12_000))
        let client = MoMaClient(username: "u", password: "p", baseURL: server.baseURL, session: server.session)
        let data = try await client.fetchDashboard()
        #expect(data.machines.total == 15)
        #expect(data.sales.byCurrency["EUR"]?[.thisMonth]?.amount == 12_000)
        #expect(data.entityId == 123)

        let widgets = server.requests(to: "/v1/dashboard/get-widget-data")
        #expect(widgets.count == 2)
        #expect(widgets.allSatisfy { ($0.json["entityId"] as? Int) == 123 })
        #expect(widgets.allSatisfy { $0.headers["Authorization"]?.hasPrefix("Bearer ") == true })
        #expect(server.requests(to: "/v1/dashboard/widgets-layout").count == 1)
        #expect(server.requests(to: "/v1/auth/signin").count == 1)

        _ = try await client.fetchDashboard()
        #expect(server.requests(to: "/v1/auth/signin").count == 1)  // сессия переиспользуется
    }

    @Test("401 на данных → обновление токена и повтор")
    func renewOn401() async throws {
        let base = momaHandler()
        let calls = Counter()
        let server = StubServer { request in
            if request.path == "/v1/dashboard/get-widget-data", calls.next() == 1 {
                return .text("expired", status: 401)
            }
            return base(request)
        }
        let client = MoMaClient(username: "u", password: "p", baseURL: server.baseURL, session: server.session)
        try await client.signIn()
        _ = try await client.fetchDashboard()
        #expect(server.requests(to: "/v1/users/renew-token").count == 0)  // refreshToken нет → новый вход
        #expect(server.requests(to: "/v1/auth/signin").count == 2)
    }

    @Test("Просроченный токен обновляется через renew-token")
    func expiredTokenRenews() async throws {
        let server = StubServer(handler: momaHandler(signIn: { request in
            request.path == "/v1/users/renew-token"
                ? .json(["token": makeJWT(), "refreshToken": "r2"])
                : .json(["token": makeJWT(exp: Date().addingTimeInterval(10)), "refreshToken": "r1"])
        }))
        let client = MoMaClient(username: "u", password: "p", baseURL: server.baseURL, session: server.session)
        try await client.signIn()
        _ = try await client.fetchDashboard()
        #expect(server.requests(to: "/v1/users/renew-token").count == 1)
        #expect(server.requests(to: "/v1/users/renew-token").first?.json["refreshToken"] as? String == "r1")
    }

    @Test("Виджет: если полный запрос отклонён — пробуется минимальный")
    func widgetFallback() async throws {
        let base = momaHandler()
        let server = StubServer { request in
            switch request.path {
            case "/v1/dashboard/widgets-layout":
                return .json(["layout": [["widgetTypeId": 43, "widgetOrder": 0, "filters": [1]], ["widgetTypeId": 53, "widgetOrder": 1, "filters": [1]]]])
            case "/v1/dashboard/get-widget-data" where request.json["filters"] != nil:
                return .text("bad", status: 400)
            default:
                return base(request)
            }
        }
        let client = MoMaClient(username: "u", password: "p", baseURL: server.baseURL, session: server.session)
        _ = try await client.fetchDashboard()
        // по 3 варианта на виджет: массивы, JSON-строки, минимальный
        #expect(server.requests(to: "/v1/dashboard/get-widget-data").count == 6)
    }

    @Test("Разбор JWT и поиск токена в JSON")
    func helpers() {
        let claims = MoMaClient.jwtClaims(makeJWT(actor: 77))
        #expect(WidgetParsing.int(claims["actor"]) == 77)
        #expect(MoMaClient.jwtClaims("garbage").isEmpty)
        #expect(MoMaClient.findString(in: ["a": ["b": ["AccessToken": "t"]]], keys: ["accesstoken"]) == "t")
    }
}

/// Потокобезопасный счётчик для обработчиков тестового сервера.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.withLock { value += 1; return value } }
}
