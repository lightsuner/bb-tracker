import Foundation

/// Геометрия полосы выручки с засечкой порога (доли ширины полосы, 0…1).
///
/// - Порог не пройден: засечка на 90%, полоса заполнена на `выручка ÷ порог × 90%`.
/// - Порог пройден: шкала растягивается до выручки, засечка на `порог ÷ выручка`,
///   но не правее 90% и не левее 10%.
///   Порог 10.000, выручка 20.000 → засечка на 50%; выручка 30.000 → на 33,3%.
public struct ThresholdBarLayout: Equatable, Sendable {
    public static let maxMarker = 0.9
    public static let minMarker = 0.1

    /// Заполнение полосы.
    public var fill: Double
    /// Положение засечки порога.
    public var marker: Double
    /// Докуда дойдёт выручка к концу месяца по прогнозу (светлая часть полосы); `nil` — без прогноза.
    public var forecast: Double?

    /// `forecastRevenue` — ожидаемая выручка за месяц: шкала растягивается и до неё.
    public init(revenue: Double, threshold: Double, forecastRevenue: Double? = nil) {
        let revenue = max(revenue, 0)
        let expected = forecastRevenue.map { max($0, revenue) }
        guard threshold > 0 else {
            fill = revenue > 0 ? 1 : 0
            marker = Self.minMarker
            forecast = expected.map { _ in 1 }
            return
        }
        // Шкала: при выручке ниже порога (и чуть выше, пока засечка ≤ 90%) — порог ÷ 0,9, дальше — выручка
        // (или прогноз, если он больше).
        let scale = max(threshold / Self.maxMarker, revenue, expected ?? 0)
        fill = min(revenue / scale, 1)
        marker = min(max(threshold / scale, Self.minMarker), Self.maxMarker)
        forecast = expected.map { min($0 / scale, 1) }
    }
}
