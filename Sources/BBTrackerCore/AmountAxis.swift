import Foundation

/// Границы оси сумм на графике: круглые числа вокруг данных, ноль всегда на оси.
/// Заданы явно, чтобы подсказка над столбцом не растягивала шкалу и столбцы не прыгали.
public enum AmountAxis {
    public static func domain(for values: [Double]) -> ClosedRange<Double> {
        let finite = values.filter(\.isFinite)
        let low = min(finite.min() ?? 0, 0)
        let high = max(finite.max() ?? 0, 0)
        let span = high - low
        guard span > 0 else { return 0...1 }
        let step = niceStep(span / 4)
        return (low / step).rounded(.down) * step...(high / step).rounded(.up) * step
    }

    /// Ближайший сверху шаг вида 1, 2, 2,5, 5 × 10ⁿ.
    static func niceStep(_ raw: Double) -> Double {
        let power = pow(10, floor(log10(raw)))
        let factor = [1, 2, 2.5, 5].first { raw / power <= $0 } ?? 10
        return factor * power
    }
}
