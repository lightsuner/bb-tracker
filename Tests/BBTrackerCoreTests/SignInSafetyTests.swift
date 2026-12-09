import Foundation
import Testing
@testable import BBTrackerCore

/// Защита аккаунта MoMa от блокировки: как можно меньше неудачных входов.
@Suite("Вход в MoMa без лишних попыток")
struct SignInSafetyTests {
    func memory() -> SignInRouteMemory { SignInRouteMemory(defaults: makeDefaults()) }

    /// Сервер, который принимает вход только по полю `userName` (второй вариант) и только с паролем `good`.
    func server(rateLimited: Bool = false) -> StubServer {
        StubServer { request in
            guard request.path.hasSuffix("signin") else { return momaHandler()(request) }
            if rateLimited { return .text("too many", status: 429) }
            guard request.path == "/v1/auth/signin", request.json["userName"] != nil else { return .text("bad field", status: 400) }
            return (request.json["password"] as? String) == "good" ? .json(["data": ["token": makeJWT()]]) : .text("wrong", status: 401)
        }
    }

    func signIns(_ server: StubServer) -> Int { server.requests.filter { $0.path.hasSuffix("signin") }.count }

    @Test("Рабочий вариант входа запоминается для всех клиентов и запусков")
    func routeSharedAcrossClients() async throws {
        let server = server(), memory = memory()
        try await MoMaClient(username: "a", password: "good", baseURL: server.baseURL, session: server.session, routes: memory).signIn()
        #expect(signIns(server) == 2)                       // username → 400, userName → 200
        try await MoMaClient(username: "b", password: "good", baseURL: server.baseURL, session: server.session, routes: memory).signIn()
        #expect(signIns(server) == 3)                       // новый клиент — сразу нужный вариант
    }

    @Test("Неверный пароль при известном варианте — ровно одна попытка")
    func wrongPasswordOneAttempt() async throws {
        let server = server(), memory = memory()
        try await MoMaClient(username: "a", password: "good", baseURL: server.baseURL, session: server.session, routes: memory).signIn()
        let before = signIns(server)
        let bad = MoMaClient(username: "a", password: "bad", baseURL: server.baseURL, session: server.session, routes: memory)
        await #expect(throws: MoMaError.self) { try await bad.signIn() }
        #expect(signIns(server) == before + 1)
        #expect(await !bad.isSignedIn)
    }

    @Test("429 «слишком много попыток» — сразу стоп")
    func rateLimitStops() async {
        let server = server(rateLimited: true)
        let client = MoMaClient(username: "a", password: "good", baseURL: server.baseURL, session: server.session, routes: memory())
        do {
            try await client.signIn()
            Issue.record("вход не должен пройти")
        } catch let MoMaError.signInFailed(status, _) {
            #expect(status == 429)
        } catch {
            Issue.record("неожиданная ошибка \(error)")
        }
        #expect(signIns(server) == 1)
    }

    @Test("Запомненный вариант пропал (404) — забываем и перебираем заново")
    func staleRouteIsForgotten() async throws {
        let memory = memory()
        let server = server()
        memory.set(3, for: server.baseURL)                  // /v1/users/signin — на этом сервере 400
        try await MoMaClient(username: "a", password: "good", baseURL: server.baseURL, session: server.session, routes: memory).signIn()
        #expect(memory.index(for: server.baseURL) == 1)
    }

    @Test("Сессия истекла во время обновления — один повторный вход на все параллельные запросы")
    func oneReauthForParallelRequests() async throws {
        let counter = Counter()
        let server = StubServer { request in
            if request.path.hasSuffix("signin") {
                return .json(["data": ["token": makeJWT(actor: counter.next())]])
            }
            if request.path == "/v1/users/renew-token" { return .text("no", status: 401) }
            // Первый токен (actor 1) сервер уже не принимает.
            let token = (request.headers["Authorization"] ?? "").replacingOccurrences(of: "Bearer ", with: "")
            if WidgetParsing.int(MoMaClient.jwtClaims(token)["actor"]) == 1 { return .text("expired", status: 401) }
            return momaHandler()(request)
        }
        let client = MoMaClient(username: "a", password: "good", baseURL: server.baseURL, session: server.session, routes: memory())
        _ = try await client.fetchDashboard()
        #expect(signIns(server) == 2)                       // первый вход + один повторный, а не по одному на запрос
    }

    @Test("Сервер повторил логин и пароль в ответе — в «Подробнее» их нет")
    func echoedCredentialsAreRedacted() async {
        let server = StubServer { request in
            .text("invalid credentials for \(request.json["username"] ?? request.json["userName"] ?? "") / \(request.json["password"] ?? "")", status: 401)
        }
        let client = MoMaClient(username: "barista42", password: "TopSecret123", baseURL: server.baseURL, session: server.session, routes: memory())
        do { try await client.signIn() } catch {
            let e = UserError(error)
            for secret in ["barista42", "TopSecret123"] {
                #expect(e.details?.contains(secret) == false)
                #expect(!e.message.contains(secret))
            }
            #expect(e.details?.contains("•••") == true)
        }
    }
}
