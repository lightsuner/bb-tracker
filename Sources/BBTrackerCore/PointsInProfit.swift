import Foundation

/// Сколько точек в плюсе — для строки меню (`7/11`) и малого виджета («7 из 11 в плюсе»).
/// Считаются только точки с данными. «В плюсе» — прибыль больше нуля, ровно 0 — не в плюсе.
public struct PointsInProfit: Equatable, Sendable {
    /// Точки с прибылью больше нуля.
    public let inProfit: Int
    /// Точки с данными.
    public let total: Int

    public init(inProfit: Int, total: Int) {
        self.inProfit = inProfit
        self.total = total
    }

    /// Доля точек в плюсе, от 0 до 1 (для полоски).
    public var fraction: Double { total > 0 ? Double(inProfit) / Double(total) : 0 }

    /// Только если одни точки в плюсе, а другие нет; все в плюсе, все не в плюсе или пусто — `nil`.
    public static func mixed(_ profits: [Double]) -> PointsInProfit? {
        let inProfit = profits.filter { $0 > 0 }.count
        guard inProfit > 0, inProfit < profits.count else { return nil }
        return PointsInProfit(inProfit: inProfit, total: profits.count)
    }
}

@MainActor
extension Dashboard {
    /// Точки в плюсе среди точек с данными (свежий или прошлый удачный снимок); `nil`, если не смешанно.
    public var pointsInProfit: PointsInProfit? {
        PointsInProfit.mixed(snapshots.map { $0.1.estimate.share })
    }
}

extension SharedSummary {
    /// То же для виджета: в `points` уже только точки с данными.
    public var pointsInProfit: PointsInProfit? {
        PointsInProfit.mixed(points.map(\.profit))
    }
}
