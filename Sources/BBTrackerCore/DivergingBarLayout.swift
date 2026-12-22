import Foundation

/// Геометрия столбца «минус влево от нуля, плюс вправо» (доли ширины, 0…1).
/// Шкала общая для всех строк: от самого большого минуса до самого большого плюса, ноль всегда на шкале.
public struct DivergingBarLayout: Equatable, Sendable {
    /// Положение нуля.
    public var zero: Double
    /// Левый край столбца.
    public var start: Double
    /// Длина столбца.
    public var length: Double

    /// `values` — суммы всех строк: по ним считается общая шкала.
    public init(value: Double, in values: [Double]) {
        let low = min(values.min() ?? 0, value, 0)
        let high = max(values.max() ?? 0, value, 0)
        let span = high - low
        guard span > 0, span.isFinite else {
            zero = 0
            start = 0
            length = 0
            return
        }
        zero = -low / span
        start = (min(value, 0) - low) / span
        length = abs(value) / span
    }
}
