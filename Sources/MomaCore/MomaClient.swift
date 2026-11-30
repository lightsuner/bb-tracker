import Foundation

public enum MomaError: LocalizedError, Equatable {
    case signInFailed(String)
    case noToken
    case http(path: String, status: Int, body: String)
    case badResponse(String)

    public static let signInPrefix = "Не удалось войти в MOMA"

    public var errorDescription: String? {
        switch self {
        case .signInFailed(let detail): return "\(Self.signInPrefix):\n\(detail)"
        case .noToken: return "MOMA ответил на вход, но без токена"
        case .http(let path, let status, let body): return "\(path): HTTP \(status) \(body)"
        case .badResponse(let detail): return "Непонятный ответ MOMA: \(detail)"
        }
    }
}

public struct DashboardData: Sendable {
    public var machines: MachineStatus
    public var sales: SalesSummary
    public var entityId: Int?

    public init(machines: MachineStatus, sales: SalesSummary, entityId: Int?) {
        self.machines = machines
        self.sales = sales
        self.entityId = entityId
    }
}

/// Клиент Nayax MOMA для одного аккаунта. Протокол — ../moma/SPECIFICATION.md, раздел 6.
/// Токены живут только в памяти.
public actor MomaClient {
    public static let defaultBaseURL = URL(string: "https://moma-api.nayax.com")!
    /// Варианты входа по порядку. Основной путь из APK — /v1/auth/signin; имя поля в теле точно не известно.
    /// Удачный вариант запоминается, чтобы не слать лишних неудачных входов.
    static let signInRoutes: [(path: String, field: String)] = [
        ("/v1/auth/signin", "username"),
        ("/v1/auth/signin", "userName"),
        ("/v1/auth/signin", "email"),
        ("/v1/users/signin", "username"),
    ]
    static let widgetMachines = 43
    static let widgetSales = 53
    static let screenTypeId = 1

    private let baseURL: URL
    private let username: String
    private let password: String
    private let session: URLSession

    private var accessToken: String?
    private var refreshToken: String?
    private var expiresAt: Date?
    private var entityId: Int?
    /// Раскладка запрашивается один раз; два виджета, которые грузятся параллельно, ждут один и тот же запрос.
    private var layoutTask: Task<[Int: WidgetParsing.WidgetLayout], Never>?
    private var workingRoute: (path: String, field: String)?

    public init(username: String, password: String, baseURL: URL = MomaClient.defaultBaseURL, session: URLSession = .shared) {
        self.username = username
        self.password = password
        self.baseURL = baseURL
        self.session = session
    }

    /// Вход прошёл и токен есть.
    public var isSignedIn: Bool { !(accessToken ?? "").isEmpty }

    // MARK: - Сессия

    public func signIn() async throws {
        let routes = workingRoute.map { [$0] } ?? Self.signInRoutes
        var attempts: [String] = []
        for route in routes {
            let (status, data) = try await send("POST", route.path, body: [route.field: username, "password": password], authorized: false)
            if (200..<300).contains(status) {
                try applySession(from: data)
                workingRoute = route
                return
            }
            attempts.append("\(route.path) {\(route.field)} → HTTP \(status) \(Self.snippet(data, limit: 120))")
            // Сервер упал — дальше перебирать бессмысленно.
            if status >= 500 { break }
        }
        throw MomaError.signInFailed(attempts.joined(separator: "\n"))
    }

    private func renew() async -> Bool {
        guard let refreshToken else { return false }
        for field in ["refreshToken", "refresh_token", "token"] {
            guard let (status, data) = try? await send("POST", "/v1/users/renew-token", body: [field: refreshToken], authorized: true),
                  (200..<300).contains(status), (try? applySession(from: data)) != nil else { continue }
            return true
        }
        return false
    }

    private func ensureSession() async throws {
        if let accessToken, !accessToken.isEmpty {
            guard let expiresAt else { return }
            if Date() < expiresAt.addingTimeInterval(-60) { return }
            if await renew() { return }
        }
        try await signIn()
    }

    private func applySession(from data: Data) throws {
        let json = try? JSONSerialization.jsonObject(with: data)
        guard let token = Self.findString(in: json, keys: ["token", "accesstoken", "access_token"]) else {
            throw MomaError.noToken
        }
        accessToken = token
        if let refresh = Self.findString(in: json, keys: ["refreshtoken", "refresh_token"]) {
            refreshToken = refresh
        }
        let claims = Self.jwtClaims(token)
        if let exp = WidgetParsing.double(claims["exp"]) {
            expiresAt = Date(timeIntervalSince1970: exp)
        } else {
            expiresAt = nil
        }
        if entityId == nil {
            entityId = ["actor", "OperatorId", "operatorId"].lazy.compactMap { WidgetParsing.int(claims[$0]) }.first
        }
    }

    // MARK: - Данные

    public func fetchDashboard() async throws -> DashboardData {
        try await ensureSession()
        async let machinesJSON = fetchWidget(Self.widgetMachines)
        async let salesJSON = fetchWidget(Self.widgetSales)
        let (m, s) = try await (machinesJSON, salesJSON)
        guard let sales = WidgetParsing.salesSummary(from: s) else {
            throw MomaError.badResponse("виджет \(Self.widgetSales) без строк продаж")
        }
        return DashboardData(machines: WidgetParsing.machineStatus(from: m), sales: sales, entityId: entityId)
    }

    private func layout() async -> [Int: WidgetParsing.WidgetLayout] {
        if let layoutTask { return await layoutTask.value }
        let task = Task { await self.loadLayout() }
        layoutTask = task
        return await task.value
    }

    private func loadLayout() async -> [Int: WidgetParsing.WidgetLayout] {
        guard let (status, data) = try? await authorizedRequest("GET", "/v1/dashboard/widgets-layout", body: nil),
              (200..<300).contains(status), let json = try? JSONSerialization.jsonObject(with: data) else { return [:] }
        return WidgetParsing.layouts(from: json)
    }

    private func fetchWidget(_ type: Int) async throws -> Any {
        let layout = await layout()[type]
        let base: [String: Any] = [
            "screenTypeId": Self.screenTypeId,
            "entityId": entityId ?? 0,
            "widgetTypeId": type,
            "widgetOrder": layout?.order ?? (type == Self.widgetMachines ? 0 : 1),
        ]

        // Разные версии бэкенда принимают разный формат: массивы, JSON-строки или минимальный запрос.
        var variants: [[String: Any]] = []
        if let layout {
            let extras = [("filters", layout.filtersJSON), ("seriesProperties", layout.seriesPropertiesJSON), ("gridLines", layout.gridLinesJSON)]
            var asArrays = base
            var asStrings = base
            for (key, json) in extras {
                guard let json else { continue }
                asStrings[key] = json
                asArrays[key] = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) ?? json
            }
            if asArrays.count > base.count {
                variants.append(asArrays)
                variants.append(asStrings)
            }
        }
        variants.append(base)

        var last: (Int, Data)?
        for body in variants {
            let (status, data) = try await authorizedRequest("POST", "/v1/dashboard/get-widget-data", body: body)
            if (200..<300).contains(status) {
                guard let json = try? JSONSerialization.jsonObject(with: data) else {
                    throw MomaError.badResponse("виджет \(type) не JSON")
                }
                return json
            }
            last = (status, data)
        }
        throw MomaError.http(path: "виджет \(type)", status: last?.0 ?? 0, body: Self.snippet(last?.1 ?? Data()))
    }

    // MARK: - HTTP

    private func authorizedRequest(_ method: String, _ path: String, body: [String: Any]?) async throws -> (Int, Data) {
        try await ensureSession()
        let first = try await send(method, path, body: body, authorized: true)
        guard first.0 == 401 else { return first }
        if !(await renew()) { try await signIn() }
        return try await send(method, path, body: body, authorized: true)
    }

    private func send(_ method: String, _ path: String, body: [String: Any]?, authorized: Bool) async throws -> (Int, Data) {
        var request = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        if authorized, let accessToken {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    // MARK: - Вспомогательное

    static func snippet(_ data: Data, limit: Int = 200) -> String {
        String(String(data: data, encoding: .utf8)?.prefix(limit) ?? "")
            .replacingOccurrences(of: "\n", with: " ")
    }

    /// Ищет первое непустое строковое поле с одним из ключей (без учёта регистра) по всему дереву JSON.
    static func findString(in json: Any?, keys: Set<String>) -> String? {
        if let dict = json as? [String: Any] {
            for (key, value) in dict where keys.contains(key.lowercased()) {
                if let s = value as? String, !s.isEmpty { return s }
            }
            for value in dict.values {
                if let found = findString(in: value, keys: keys) { return found }
            }
        } else if let array = json as? [Any] {
            for item in array {
                if let found = findString(in: item, keys: keys) { return found }
            }
        }
        return nil
    }

    static func jwtClaims(_ token: String) -> [String: Any] {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return [:] }
        var body = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        body += String(repeating: "=", count: (4 - body.count % 4) % 4)
        guard let data = Data(base64Encoded: body),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return json
    }
}
