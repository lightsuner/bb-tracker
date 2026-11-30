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

    public init(revenue: Double, threshold: Double) {
        let revenue = max(revenue, 0)
        guard threshold > 0 else {
            fill = revenue > 0 ? 1 : 0
            marker = Self.minMarker
            return
        }
        // Шкала: при выручке ниже порога (и чуть выше, пока засечка ≤ 90%) — порог ÷ 0,9, дальше — выручка.
        let scale = max(threshold / Self.maxMarker, revenue)
        fill = min(revenue / scale, 1)
        marker = min(max(threshold / scale, Self.minMarker), Self.maxMarker)
    }
}
