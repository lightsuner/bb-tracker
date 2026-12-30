import Foundation

public enum MoMaError: LocalizedError, Equatable {
    /// MoMa отклонил вход: `status` — код последней попытки (401, 403, 429…), `detail` — все попытки.
    case signInFailed(status: Int, detail: String)
    case noToken
    case http(path: String, status: Int, body: String)
    case badResponse(String)

    public static var signInPrefix: String { L.moMaSignInFailed }

    public var errorDescription: String? {
        switch self {
        case .signInFailed(_, let detail): return "\(Self.signInPrefix):\n\(detail)"
        case .noToken: return L.moMaNoToken
        case .http(let path, let status, let body): return "\(path): HTTP \(status) \(body)"
        case .badResponse(let detail): return L.moMaBadResponse(detail)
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

/// Какой вариант входа сработал на сервере (номер в `MoMaClient.signInRoutes`). Общий для всех аккаунтов
/// и запусков: перебор вариантов нужен один раз, дальше неверный пароль — ровно одна неудачная попытка.
public final class SignInRouteMemory: @unchecked Sendable {
    public static let shared = SignInRouteMemory(defaults: .standard)

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func key(_ baseURL: URL) -> String { "moma.signInRoute.\(baseURL.host ?? baseURL.absoluteString)" }

    public func index(for baseURL: URL) -> Int? {
        lock.withLock {
            guard let i = defaults.object(forKey: key(baseURL)) as? Int, MoMaClient.signInRoutes.indices.contains(i) else { return nil }
            return i
        }
    }

    public func set(_ index: Int?, for baseURL: URL) {
        lock.withLock {
            if let index { defaults.set(index, forKey: key(baseURL)) } else { defaults.removeObject(forKey: key(baseURL)) }
        }
    }
}

/// Клиент MoMa для одного аккаунта. Протокол — docs/moma/tui-spec.md, раздел 6.
/// Токены живут только в памяти.
public actor MoMaClient {
    public static let defaultBaseURL = URL(string: "https://moma-api.nayax.com")!
    /// Варианты входа по порядку. Основной путь из APK — /v1/auth/signin; имя поля в теле точно не известно.
    /// Удачный вариант запоминается (`SignInRouteMemory`), чтобы не слать лишних неудачных входов.
    static let signInRoutes: [(path: String, field: String)] = [
        ("/v1/auth/signin", "username"),
        ("/v1/auth/signin", "userName"),
        ("/v1/auth/signin", "email"),
        ("/v1/users/signin", "username"),
    ]
    static let widgetMachines = 43
    static let widgetSales = 53
    static let widgetHourly = 23
    static let widgetByPeriod = 193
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
    private let routes: SignInRouteMemory
    /// Вход или обновление токена, который уже идёт: параллельные запросы ждут его, а не входят каждый сам.
    private var authTask: Task<Void, Error>?

    public init(
        username: String,
        password: String,
        baseURL: URL = MoMaClient.defaultBaseURL,
        session: URLSession = .shared,
        routes: SignInRouteMemory = .shared
    ) {
        self.username = username
        self.password = password
        self.baseURL = baseURL
        self.session = session
        self.routes = routes
    }

    /// Вход прошёл и токен есть.
    public var isSignedIn: Bool { !(accessToken ?? "").isEmpty }

    // MARK: - Сессия

    public func signIn() async throws {
        try await reauthenticate(renewFirst: false)
    }

    /// Один вход (или обновление токена) за раз: кто пришёл, пока он идёт, ждёт его результата.
    private func reauthenticate(renewFirst: Bool) async throws {
        if let authTask {
            try await authTask.value
            return
        }
        let task = Task {
            if renewFirst, await self.renew() { return }
            try await self.performSignIn()
        }
        authTask = task
        defer { authTask = nil }
        try await task.value
    }

    /// Правила, чтобы MoMa не заблокировал аккаунт:
    /// - вариант входа известен → одна попытка; 401/403 — это отказ, дальше не пробуем;
    /// - вариант не известен (самый первый вход на сервер) → перебор, пока сервер не скажет «не тот запрос»;
    /// - 429 «слишком много попыток» и 5xx — сразу стоп;
    /// - известный вариант ответил 400/404/422 (сервер изменился) — забываем его и перебираем заново.
    private func performSignIn() async throws {
        let known = routes.index(for: baseURL)
        let order = known.map { [$0] } ?? Array(Self.signInRoutes.indices)
        var attempts: [String] = []
        var lastStatus = 0
        accessToken = nil
        for index in order {
            let route = Self.signInRoutes[index]
            let (status, data) = try await send("POST", route.path, body: [route.field: username, "password": password], authorized: false)
            if (200..<300).contains(status) {
                try applySession(from: data)
                routes.set(index, for: baseURL)
                return
            }
            // Сервер упал — это не отказ во входе: точку не блокируем, автообновление попробует позже.
            if status >= 500 { throw MoMaError.http(path: route.path, status: status, body: redactedSnippet(data)) }
            lastStatus = status
            attempts.append("\(route.path) {\(route.field)} → HTTP \(status) \(redactedSnippet(data, limit: 120))")
            if status == 429 { break }
            if known != nil {
                if [400, 404, 405, 422].contains(status) {
                    routes.set(nil, for: baseURL)
                    return try await performSignIn()
                }
                break
            }
        }
        throw MoMaError.signInFailed(status: lastStatus, detail: attempts.joined(separator: "\n"))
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
            try await reauthenticate(renewFirst: true)
            return
        }
        try await reauthenticate(renewFirst: false)
    }

    private func applySession(from data: Data) throws {
        let json = try? JSONSerialization.jsonObject(with: data)
        guard let token = Self.findString(in: json, keys: ["token", "accesstoken", "access_token"]) else {
            throw MoMaError.noToken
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
            throw MoMaError.badResponse(L.moMaWidgetNoSales(Self.widgetSales))
        }
        return DashboardData(machines: WidgetParsing.machineStatus(from: m), sales: sales, entityId: entityId)
    }

    /// Продажи за последние 24 часа по часам (виджет 23).
    public func fetchHourlySales() async throws -> [HourlySales] {
        guard let sales = WidgetParsing.hourlySales(from: try await fetchWidget(Self.widgetHourly)) else {
            throw MoMaError.badResponse(L.moMaWidget(Self.widgetHourly))
        }
        return sales
    }

    /// Продажи Credit Card по дням, а за год — по месяцам (виджет 193).
    public func fetchDailySales(_ period: SalesHistoryPeriod) async throws -> [DailyCardSales] {
        try await ensureSession()
        let filters: [[String: Any]] = [
            ["name": "with_cash", "value": "0", "type": "bit", "caption": ""],
            ["name": "is_split_payment", "value": "1", "type": "bit", "caption": ""],
            ["name": "time_period", "value": String(period.rawValue), "type": "int", "caption": "Time Period:\(period.caption)"],
        ]
        let body: [String: Any] = [
            "screenTypeId": Self.screenTypeId,
            "entityId": entityId ?? 0,
            "widgetTypeId": Self.widgetByPeriod,
            "widgetOrder": await layout()[Self.widgetByPeriod]?.order ?? 5,
            "seriesProperties": [Any](),
            "gridLines": [Any](),
            "filters": filters,
        ]
        let (status, data) = try await authorizedRequest("POST", "/v1/dashboard/get-widget-data", body: body)
        guard (200..<300).contains(status) else {
            throw MoMaError.http(path: L.moMaWidget(Self.widgetByPeriod), status: status, body: redactedSnippet(data))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data), let sales = WidgetParsing.dailySales(from: json) else {
            throw MoMaError.badResponse(L.moMaWidget(Self.widgetByPeriod))
        }
        return sales
    }

    private func layout() async -> [Int: WidgetParsing.WidgetLayout] {
        if let layoutTask { return await layoutTask.value }
        let task = Task { await self.loadLayout() }
        layoutTask = task
        let layout = await task.value
        // Не загрузилась — не запоминаем пустую навсегда, попробуем при следующем обновлении.
        if layout.isEmpty { layoutTask = nil }
        return layout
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
                    throw MoMaError.badResponse(L.moMaWidgetNotJSON(type))
                }
                return json
            }
            last = (status, data)
        }
        throw MoMaError.http(path: L.moMaWidget(type), status: last?.0 ?? 0, body: redactedSnippet(last?.1 ?? Data()))
    }

    // MARK: - HTTP

    private func authorizedRequest(_ method: String, _ path: String, body: [String: Any]?) async throws -> (Int, Data) {
        try await ensureSession()
        let tokenUsed = accessToken
        let first = try await send(method, path, body: body, authorized: true)
        guard first.0 == 401 else { return first }
        // Токен уже обновил параллельный запрос — просто повторяем с новым.
        if accessToken == tokenUsed { try await reauthenticate(renewFirst: true) }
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

    /// Начало ответа сервера для «Подробнее» — без логина и пароля, даже если сервер их повторил.
    func redactedSnippet(_ data: Data, limit: Int = 200) -> String {
        var text = Self.snippet(data, limit: 2_000)
        for secret in [password, username] where secret.count >= 2 {
            text = text.replacingOccurrences(of: secret, with: "•••")
        }
        return String(text.prefix(limit))
    }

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
