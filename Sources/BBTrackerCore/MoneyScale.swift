import Foundation

/// Шкала для окраски денег: от «всё плохо» до «отлично».
///
/// - Для точки: минимум = −порог × доля, максимум = 20 000 × доля (то есть «200 × процент»).
/// - Для итога: суммы минимумов и максимумов по всем точкам.
///   Пример: пороги 10 600 / 9 500 / 10 350 при долях 8 / 8 / 2% → итог от −1 815 € до +3 600 €.
///
/// Положение суммы на шкале (−1…1) делится на 15 уровней: 6 в минусе, около нуля, 8 в плюсе.
/// Около нуля ступени мельче (2–5, 5–10, 10–15% в обе стороны), чтобы небольшие суммы различались по цвету.
public struct MoneyScale: Codable, Equatable, Sendable {
    /// Прибыль точки, которой соответствует верх шкалы.
    public static let maxPointProfit = 20_000.0

    /// Границы уровней на шкале −1…1. Уровень = число границ, которые сумма уже прошла (0…14).
    public static let levelBounds: [Double] = [-0.75, -0.5, -0.25, -0.1, -0.05, -0.02, 0.02, 0.05, 0.1, 0.15, 0.3, 0.45, 0.6, 0.8]
    public static let levelCount = levelBounds.count + 1
    /// Уровень «около нуля».
    public static let zeroLevel = 6

    /// Нижняя граница (≤ 0) и верхняя (≥ 0), €.
    public var min: Double
    public var max: Double

    public init(min: Double, max: Double) {
        self.min = Swift.min(min, 0)
        self.max = Swift.max(max, 0)
    }

    public static func point(threshold: Double, sharePercent: Double) -> MoneyScale {
        MoneyScale(min: -threshold * sharePercent / 100, max: maxPointProfit * sharePercent / 100)
    }

    public static func point(_ point: CoffeePoint) -> MoneyScale {
        .point(threshold: point.threshold, sharePercent: point.sharePercent)
    }

    public static func total(_ points: [CoffeePoint]) -> MoneyScale {
        points.map(point).reduce(MoneyScale(min: 0, max: 0)) { MoneyScale(min: $0.min + $1.min, max: $0.max + $1.max) }
    }

    /// Шкала для прироста за день: месячная шкала, делённая на 30.
    public static let dayFactor = 1.0 / 30

    /// Положение суммы: −1 (минимум) … 0 … 1 (максимум), с обрезкой по краям.
    public func position(_ value: Double) -> Double {
        if value < 0 { return min < 0 ? Swift.max(value / -min, -1) : -1 }
        if value > 0 { return max > 0 ? Swift.min(value / max, 1) : 1 }
        return 0
    }

    /// Уровень 0…14: 0 — сильный минус, 6 — около нуля, 14 — максимум.
    public func level(_ value: Double) -> Int {
        let t = position(value)
        return Self.levelBounds.firstIndex { t < $0 } ?? Self.levelBounds.count
    }
}
