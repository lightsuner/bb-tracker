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
    /// Коэффициент прибыли точки: сколько прибыли даёт €1 выручки сверх порога.
    public var coefficient: Double

    public init(
        id: UUID = UUID(),
        name: String,
        username: String,
        threshold: Double = ProfitFormula.defaultThreshold,
        sharePercent: Double,
        coefficient: Double = ProfitFormula.defaultProfitPerEuro
    ) {
        self.id = id
        self.name = name
        self.username = username
        self.threshold = threshold
        self.sharePercent = sharePercent
        self.coefficient = coefficient
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, username, threshold, sharePercent, coefficient
    }

    /// Точки, сохранённые до появления коэффициента у точки, получают коэффициент по умолчанию.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        username = try c.decode(String.self, forKey: .username)
        threshold = try c.decode(Double.self, forKey: .threshold)
        sharePercent = try c.decode(Double.self, forKey: .sharePercent)
        let saved = try c.decodeIfPresent(Double.self, forKey: .coefficient)
        coefficient = saved.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? ProfitFormula.defaultProfitPerEuro
    }
}
