import Foundation
import Testing
import Security
@testable import BBTrackerCore

/// JSON из APK MoMa (Tests/BBTrackerCoreTests/Fixtures).
func fixture(_ name: String) throws -> Any {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try JSONSerialization.jsonObject(with: Data(contentsOf: url))
}

func near(_ a: Double, _ b: Double, _ eps: Double = 0.005) -> Bool { abs(a - b) < eps }

/// JWT без подписи: `exp` и `actor`, как у MoMa.
func makeJWT(exp: Date = Date().addingTimeInterval(3600), actor: Int = 123) -> String {
    func b64(_ object: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object)
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    return b64(["alg": "none"]) + "." + b64(["exp": Int(exp.timeIntervalSince1970), "actor": actor]) + ".sig"
}

/// Записанный запрос к тестовому серверу.
struct StubRequest: Sendable {
    var method: String
    var path: String
    var headers: [String: String]
    var body: Data

    var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
}

struct StubResponse: Sendable {
    var status: Int
    var body: Data

    static func json(_ object: Any, status: Int = 200) -> StubResponse {
        StubResponse(status: status, body: try! JSONSerialization.data(withJSONObject: object))
    }

    static func text(_ text: String, status: Int = 200) -> StubResponse {
        StubResponse(status: status, body: Data(text.utf8))
    }
}

/// Тестовый HTTP-сервер в памяти. У каждого сервера свой хост, поэтому тесты могут идти параллельно.
final class StubServer: @unchecked Sendable {
    typealias Handler = @Sendable (StubRequest) -> StubResponse

    let host = "stub-\(UUID().uuidString.lowercased()).test"
    var baseURL: URL { URL(string: "https://\(host)")! }
    let session: URLSession

    private let lock = NSLock()
    private var handler: Handler
    private var recorded: [StubRequest] = []

    init(handler: @escaping Handler) {
        self.handler = handler
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: configuration)
        StubURLProtocol.register(self)
    }

    deinit { StubURLProtocol.unregister(host) }

    var requests: [StubRequest] { lock.withLock { recorded } }

    func requests(to path: String) -> [StubRequest] { requests.filter { $0.path == path } }

    func setHandler(_ handler: @escaping Handler) { lock.withLock { self.handler = handler } }

    fileprivate func respond(to request: StubRequest) -> StubResponse {
        let handler: Handler = lock.withLock {
            recorded.append(request)
            return self.handler
        }
        return handler(request)
    }
}

final class StubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var servers: [String: StubServer] = [:]

    static func register(_ server: StubServer) { lock.withLock { servers[server.host] = server } }
    static func unregister(_ host: String) { lock.withLock { _ = servers.removeValue(forKey: host) } }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host else { return false }
        return lock.withLock { servers[host] != nil }
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host,
              let server = Self.lock.withLock({ Self.servers[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                body.append(buffer, count: read)
            }
            stream.close()
        }
        let stub = StubRequest(
            method: request.httpMethod ?? "GET",
            path: url.path,
            headers: request.allHTTPHeaderFields ?? [:],
            body: body
        )
        let response = server.respond(to: stub)
        let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// Ответы «нормального» сервера MoMa: вход, виджеты 43 и 53 (EUR), раскладки нет, курсы ЕЦБ.
func momaHandler(
    revenueThisMonth: Double = 12_000,
    signIn: @escaping @Sendable (StubRequest) -> StubResponse = { _ in .json(["data": ["token": makeJWT()]]) }
) -> StubServer.Handler {
    { request in
        switch request.path {
        case "/v1/auth/signin", "/v1/users/signin", "/v1/users/renew-token":
            return signIn(request)
        case "/v1/dashboard/get-widget-data":
            if (request.json["widgetTypeId"] as? Int) == 43 {
                return .json(["data": [[["ACTIVE_MACHINES": 15, "KEEP_ALIVE_LAST_HOUR": 13, "NO_KEEP_ALIVE_LAST_HOUR": 1, "NO_KEEP_ALIVE_LAST_24_HOURS": 1]]]])
            }
            func row(_ period: Int, _ amount: Double, _ tx: Int) -> [String: Any] {
                ["time_period_value": period, "currency_descr": "EUR", "s_1_name": "Credit Card", "t_1_name": "Credit Card", "s_1": amount, "t_1": tx]
            }
            return .json(["data": [[], [row(41, 300, 115), row(46, revenueThisMonth, 4_600), row(47, 14_000, 5_400)]]])
        case "/ecb.xml":
            return .text("<Cube><Cube time='2026-11-27'><Cube currency='CZK' rate='25.0'/></Cube></Cube>")
        default:
            return .text("not found", status: 404)
        }
    }
}

/// Доступен ли Keychain тестам. В симуляторе iOS тесты пакета идут без приложения-хозяина,
/// и Keychain отвечает `errSecMissingEntitlement` (-34018). Такие тесты там пропускаются
/// и проверяются в тестах iOS-приложения (docs/ios-plan.md, этап 4).
let keychainAvailable: Bool = {
    let account = "tests-probe-\(UUID().uuidString)"
    defer { try? KeychainStore.delete(account: account) }
    do {
        try KeychainStore.setData(Data("probe".utf8), account: account)
        return true
    } catch KeychainStore.KeychainError.unexpectedStatus(let status) where status == errSecMissingEntitlement {
        return false
    } catch {
        return true   // другая ошибка — пусть тест упадёт и покажет её
    }
}()

/// Язык интерфейса на время теста (`Localization.$override`): общий язык процесса не меняется,
/// поэтому тесты с разными языками идут параллельно. На набор — для каждого его теста.
struct LanguageTrait: SuiteTrait, TestTrait, TestScoping {
    let language: AppLanguage
    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        try await Localization.$override.withValue(language) { try await function() }
    }
}

extension Trait where Self == LanguageTrait {
    static func language(_ language: AppLanguage) -> Self { LanguageTrait(language: language) }
}
