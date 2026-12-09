import Foundation

/// Черновик точки в форме «Новая точка» / «Изменить точку» (Mac и iPhone).
/// Сохраняет только после успешного входа в MoMa, если вход нужно проверить.
public struct PointDraft: Equatable, Sendable {
    /// Как проверять вход: логин, пароль → ошибка, если MoMa не пустил.
    public typealias SignIn = @Sendable (_ username: String, _ password: String) async throws -> Void

    public let existing: CoffeePoint?
    public var name = ""
    public var username = ""
    /// Пустой у существующей точки — оставить прежний пароль.
    public var password = ""
    public var threshold = ProfitFormula.defaultThreshold
    public var sharePercent: Double?
    /// Коэффициент прибыли точки (по умолчанию 0,56).
    public var coefficient: Double? = ProfitFormula.defaultProfitPerEuro

    public init(existing: CoffeePoint? = nil) {
        self.existing = existing
        guard let existing else { return }
        name = existing.name
        username = existing.username
        threshold = existing.threshold
        sharePercent = existing.sharePercent
        coefficient = existing.coefficient
    }

    public var isNew: Bool { existing == nil }
    public var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    public var trimmedUsername: String { username.trimmingCharacters(in: .whitespaces) }

    /// Все поля заполнены: название, логин, пароль (для новой точки), порог ≥ 0, доля 0–100%,
    /// коэффициент 0,01–1.
    public var isValid: Bool {
        !trimmedName.isEmpty && !trimmedUsername.isEmpty && (!isNew || !password.isEmpty)
            && threshold >= 0 && threshold.isFinite
            && sharePercent.map { (0...100).contains($0) } == true
            && coefficient.map { ProfitFormula.coefficientRange.contains($0) } == true
    }

    /// Вход проверяем для новой точки и при смене логина или пароля.
    public var needsLoginCheck: Bool {
        isNew || !password.isEmpty || trimmedUsername != existing?.username
    }

    /// Точка, которая будет сохранена (у новой — каждый раз новый id).
    public var point: CoffeePoint {
        CoffeePoint(
            id: existing?.id ?? UUID(),
            name: trimmedName,
            username: trimmedUsername,
            threshold: threshold,
            sharePercent: sharePercent ?? 0,
            coefficient: coefficient ?? ProfitFormula.defaultProfitPerEuro
        )
    }

    /// Проверяет вход (если нужно) и сохраняет точку. `signIn == nil` — без проверки (тестовый режим).
    /// Ошибка входа — точка не сохраняется.
    @MainActor
    @discardableResult
    public func save(to store: PointStore, signIn: SignIn?) async throws -> CoffeePoint {
        let point = self.point
        if needsLoginCheck, let signIn {
            let pass = password.isEmpty ? (try store.password(for: point.id) ?? "") : password
            try await signIn(point.username, pass)
        }
        try store.upsert(point, password: password.isEmpty ? nil : password)
        return point
    }

    /// Проверка входа настоящим клиентом MoMa.
    public static func moMaSignIn(baseURL: URL = MoMaClient.defaultBaseURL, session: URLSession = Dashboard.makeSession()) -> SignIn {
        { username, password in
            try await MoMaClient(username: username, password: password, baseURL: baseURL, session: session).signIn()
        }
    }
}
