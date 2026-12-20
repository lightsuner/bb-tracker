import Foundation

/// Формула прибыли, подобранная по таблице долей (ноябрь 2025 – октябрь 2026).
///
///     прибыль точки = (выручка за месяц − порог) × коэффициент точки
///     ваша доля     = прибыль точки × ваш %
///
/// Коэффициент — сколько прибыли даёт €1 выручки сверх порога (минус НДС и переменные расходы).
/// У каждой точки свой, по умолчанию 0,56: по расходам Best Barista за октябрь–ноябрь 2026
/// прибыль с €1 выручки сверх точки безубыточности — 0,55–0,58.
/// Ноябрь 2026: с 0,55 формула даёт 1 916 €, факт 1 945 € (с прежним общим 0,52 было 1 811 €).
/// Ниже порога результат отрицательный: при нулевой выручке это ваша доля постоянных расходов.
public enum ProfitFormula {
    /// Коэффициент новой точки по умолчанию; у каждой точки меняется в её настройках.
    public static let defaultProfitPerEuro = 0.56
    /// Допустимые значения коэффициента.
    public static let coefficientRange: ClosedRange<Double> = 0.01...1
    /// Порог по умолчанию для новой точки, € в месяц.
    public static let defaultThreshold = 10_600.0

    public static func pointProfit(revenue: Double, threshold: Double, coefficient: Double = defaultProfitPerEuro) -> Double {
        (revenue - threshold) * coefficient
    }

    public static func share(of pointProfit: Double, percent: Double) -> Double {
        pointProfit * percent / 100
    }

    /// Прирост за день: формула линейна по выручке, поэтому каждый евро выручки за день добавляет
    /// `коэффициент × ваш %` к вашей прибыли за месяц, а порог (месячный) в приросте не участвует:
    ///
    ///     прирост прибыли точки = выручка за день × коэффициент
    ///     прирост вашей прибыли = прирост прибыли точки × ваш %
    ///
    /// За месяц приросты складываются в «ваша прибыль + порог × коэффициент × ваш %», а не в вашу прибыль.
    public static func dayGain(revenue: Double, coefficient: Double, percent: Double) -> ProfitGain {
        let point = cents(revenue * coefficient)
        return ProfitGain(pointProfit: point, share: cents(share(of: point, percent: percent)))
    }

    /// Ваша часть постоянных расходов за месяц: на столько ваша прибыль в минусе при нулевой выручке.
    public static func fixedCost(threshold: Double, coefficient: Double, percent: Double) -> Double {
        cents(share(of: cents(threshold * coefficient), percent: percent))
    }

    /// Округление до центов (половина — от нуля). Прибыль и доля точки хранятся в центах,
    /// итог — сумма уже округлённых долей, поэтому он совпадает с суммой цифр на экране.
    public static func cents(_ value: Double) -> Double {
        (value * 100).rounded(.toNearestOrAwayFromZero) / 100
    }
}

/// Прирост прибыли за день (с центами): точки и ваш.
public struct ProfitGain: Codable, Equatable, Sendable {
    public var pointProfit: Double
    public var share: Double

    public init(pointProfit: Double, share: Double) {
        self.pointProfit = pointProfit
        self.share = share
    }

    public static let zero = ProfitGain(pointProfit: 0, share: 0)
}

/// Актуальное значение: выручка за месяц на сегодня против полного месячного порога.
/// Пока порог не пройден, доля отрицательная; каждый евро выручки сверх порога добавляет прибыль.
public struct ProfitEstimate: Equatable, Sendable {
    /// Выручка за месяц на сегодня, €.
    public var revenue: Double
    public var threshold: Double
    public var coefficient: Double
    public var pointProfit: Double
    public var share: Double

    /// Пройден ли порог.
    public var isAboveThreshold: Bool { revenue >= threshold }
}

public enum ProfitEstimator {
    public static func estimate(
        revenueThisMonth: Double,
        threshold: Double,
        sharePercent: Double,
        coefficient: Double = ProfitFormula.defaultProfitPerEuro
    ) -> ProfitEstimate {
        let profit = ProfitFormula.cents(ProfitFormula.pointProfit(revenue: revenueThisMonth, threshold: threshold, coefficient: coefficient))
        return ProfitEstimate(
            revenue: revenueThisMonth,
            threshold: threshold,
            coefficient: coefficient,
            pointProfit: profit,
            share: ProfitFormula.cents(ProfitFormula.share(of: profit, percent: sharePercent))
        )
    }

    /// Какая часть месяца прошла, 0…1 (для тестовых данных).
    public static func monthFraction(now: Date, calendar: Calendar = .current) -> Double {
        guard let month = calendar.dateInterval(of: .month, for: now), month.duration > 0 else { return 0 }
        return min(max(now.timeIntervalSince(month.start) / month.duration, 0), 1)
    }
}
