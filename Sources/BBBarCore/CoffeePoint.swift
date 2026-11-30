import Foundation

/// Кофе-точка = один аккаунт MoMa = одна инвест-группа.
/// Пароль здесь не хранится: он лежит в Keychain под ключом `id`.
public struct CoffeePoint: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var username: String
    /// Месячная выручка (с НДС, €), при которой прибыль точки = 0.
    public var threshold: Double
    /// Ваша доля прибыли, в процентах (8 = 8%).
    public var sharePercent: Double

    public init(
        id: UUID = UUID(),
        name: String,
        username: String,
        threshold: Double = ProfitFormula.defaultThreshold,
        sharePercent: Double
    ) {
        self.id = id
        self.name = name
        self.username = username
        self.threshold = threshold
        self.sharePercent = sharePercent
    }
}
