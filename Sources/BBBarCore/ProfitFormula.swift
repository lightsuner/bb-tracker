import Foundation

/// Формула прибыли, подобранная по таблице долей (ноябрь 2025 – октябрь 2026).
///
///     прибыль точки = (выручка за месяц − порог) × 0,52
///     ваша доля     = прибыль точки × ваш %
///
/// 0,52 — сколько прибыли даёт €1 выручки сверх порога: минус НДС, переменные расходы
/// и в среднем разовые расходы и перенос убытков. Подобрано по фактической прибыли
/// трёх точек за 12 месяцев при пороге 10.600 (октябрь 2026: формула € 1.919, факт € 1.890).
/// Ниже порога результат отрицательный: при нулевой выручке это ваша доля постоянных расходов.
public enum ProfitFormula {
    /// Коэффициент по умолчанию; меняется в настройках приложения.
    public static let defaultProfitPerEuro = 0.52
    /// Порог по умолчанию для новой точки, € в месяц.
    public static let defaultThreshold = 10_600.0

    public static func pointProfit(revenue: Double, threshold: Double, coefficient: Double = defaultProfitPerEuro) -> Double {
        (revenue - threshold) * coefficient
    }

    public static func share(of pointProfit: Double, percent: Double) -> Double {
        pointProfit * percent / 100
    }

    /// Округление до центов (половина — от нуля). Прибыль и доля точки хранятся в центах,
    /// итог — сумма уже округлённых долей, поэтому он совпадает с суммой цифр на экране.
    public static func cents(_ value: Double) -> Double {
        (value * 100).rounded(.toNearestOrAwayFromZero) / 100
    }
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
