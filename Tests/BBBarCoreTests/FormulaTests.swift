import Foundation
import Testing
@testable import BBBarCore

@Suite("Формула прибыли")
struct ProfitFormulaTests {
    @Test("Примеры при пороге 10 600, доле 8% и коэффициенте по умолчанию 0,55", arguments: [
        (14_000.0, 149.6), (8_000.0, -114.4), (0.0, -466.4), (10_600.0, 0.0),
    ])
    func shareExamples(revenue: Double, expectedShare: Double) {
        let profit = ProfitFormula.pointProfit(revenue: revenue, threshold: 10_600)
        #expect(near(ProfitFormula.share(of: profit, percent: 8), expectedShare))
    }

    @Test("Ноябрь 2026: с 0,55 итог 1 916 € (факт 1 945 €), с прежним 0,52 было 1 811 €")
    func november2026() {
        let points: [(revenue: Double, threshold: Double, share: Double)] = [
            (32_339, 10_600, 8), (28_353, 9_500, 8), (22_160, 10_350, 2),
        ]
        let with055 = points.reduce(0) { $0 + ProfitEstimator.estimate(revenueThisMonth: $1.revenue, threshold: $1.threshold, sharePercent: $1.share).share }
        let with052 = points.reduce(0) { $0 + ProfitEstimator.estimate(revenueThisMonth: $1.revenue, threshold: $1.threshold, sharePercent: $1.share, coefficient: 0.52).share }
        #expect(near(with055, 1_915.95, 0.5))
        #expect(near(with052, 1_811.45, 0.5))
    }

    @Test("Коэффициент по умолчанию 0,55, допустимо 0,01–1")
    func defaults() {
        #expect(ProfitFormula.defaultProfitPerEuro == 0.55)
        #expect(ProfitFormula.coefficientRange.contains(0.55))
        #expect(!ProfitFormula.coefficientRange.contains(0))
    }

    @Test("Полный месячный порог: ниже — минус, выше — плюс")
    func fullThreshold() {
        let below = ProfitEstimator.estimate(revenueThisMonth: 6_000, threshold: 10_600, sharePercent: 8)
        #expect(!below.isAboveThreshold)
        #expect(below.share == -202.4)
        let above = ProfitEstimator.estimate(revenueThisMonth: 12_000, threshold: 10_600, sharePercent: 8)
        #expect(above.isAboveThreshold)
        #expect(above.pointProfit == 770)
        #expect(above.share == 61.6)
    }

    @Test("Свой коэффициент")
    func customCoefficient() {
        let e = ProfitEstimator.estimate(revenueThisMonth: 12_000, threshold: 10_600, sharePercent: 8, coefficient: 0.6)
        #expect(e.pointProfit == 840)
        #expect(e.coefficient == 0.6)
    }

    @Test("Прибыль и доля точки округляются до центов")
    func cents() {
        let e = ProfitEstimator.estimate(revenueThisMonth: 12_634.37, threshold: 10_600, sharePercent: 10)
        #expect(e.pointProfit == 1_118.9)
        #expect(e.share == 111.89)
        #expect(ProfitFormula.cents(2.345) == 2.35 || ProfitFormula.cents(2.345) == 2.34)
        #expect(ProfitFormula.cents(-147.051) == -147.05)
    }

    @Test("Доля прошедшего месяца")
    func monthFraction() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let mid = utc.date(from: DateComponents(year: 2026, month: 11, day: 16))!
        let start = utc.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        #expect(near(ProfitEstimator.monthFraction(now: mid, calendar: utc), 0.5))
        #expect(ProfitEstimator.monthFraction(now: start, calendar: utc) == 0)
    }
}

@Suite("Шкала цвета денег")
struct MoneyScaleTests {
    let points = [
        CoffeePoint(name: "A", username: "a", threshold: 10_600, sharePercent: 8),
        CoffeePoint(name: "B", username: "b", threshold: 9_500, sharePercent: 8),
        CoffeePoint(name: "C", username: "c", threshold: 10_350, sharePercent: 2),
    ]

    @Test("Границы: точка и итог")
    func bounds() {
        let point = MoneyScale.point(points[0])
        #expect(near(point.min, -848))
        #expect(near(point.max, 1_600))
        let total = MoneyScale.total(points)
        #expect(near(total.min, -1_815))
        #expect(near(total.max, 3_600))
    }

    @Test("Уровни ваших месяцев", arguments: [
        (-5_000.0, 0), (-1_815.0, 0), (-1_000.0, 1), (-373.0, 3), (-30.0, 4), (0.0, 4), (50.0, 4),
        (777.0, 6), (1_500.0, 7), (2_466.0, 9), (3_600.0, 10), (9_999.0, 10),
    ])
    func levels(value: Double, level: Int) {
        #expect(MoneyScale.total(points).level(value) == level)
    }

    @Test("Одинаковый уровень при разных долях")
    func sameLevelAcrossShares() {
        let small = MoneyScale.point(threshold: 10_600, sharePercent: 2)
        let big = MoneyScale.point(threshold: 10_600, sharePercent: 8)
        #expect(small.level(255) == big.level(1_020))
        #expect(small.level(-100) == big.level(-400))
    }

    @Test("Пустая шкала не падает")
    func emptyScale() {
        let zero = MoneyScale.total([])
        #expect(zero.level(0) == MoneyScale.zeroLevel)
        #expect(zero.level(10) == MoneyScale.levelCount - 1)
        #expect(zero.level(-10) == 0)
    }
}

@Suite("Полоса порога")
struct ThresholdBarLayoutTests {
    @Test("Геометрия", arguments: [
        (0.0, 0.9, 0.0), (5_000.0, 0.9, 0.45), (10_000.0, 0.9, 0.9), (10_500.0, 0.9, 0.945),
        (20_000.0, 0.5, 1.0), (30_000.0, 1.0 / 3, 1.0), (200_000.0, 0.1, 1.0),
    ])
    func layout(revenue: Double, marker: Double, fill: Double) {
        let l = ThresholdBarLayout(revenue: revenue, threshold: 10_000)
        #expect(near(l.marker, marker, 0.0001))
        #expect(near(l.fill, fill, 0.0001))
    }

    @Test("Нулевой порог")
    func zeroThreshold() {
        #expect(ThresholdBarLayout(revenue: 10, threshold: 0).fill == 1)
        #expect(ThresholdBarLayout(revenue: 0, threshold: 0).fill == 0)
    }
}

@Suite("Формат чисел")
struct FormatsTests {
    let pl = Formats(locale: Locale(identifier: "en_US@rg=plzzzz"))
    let nbsp = "\u{00A0}"

    @Test("Регион Польша")
    func poland() {
        #expect(pl.eur(12_345.4) == "12\(nbsp)345\(nbsp)€")
        #expect(pl.eurCents(2.6) == "2,60\(nbsp)€")
        #expect(pl.decimal2(0.52) == "0,52")
        #expect(pl.integer(1_200) == "1\(nbsp)200")
        #expect(pl.percent(8) == "8%")
    }

    @Test("Знаки: «+» у прибыли, без «−0»")
    func signs() {
        #expect(pl.eur(150, signed: true).hasPrefix("+"))
        #expect(pl.eurCents(156.324, signed: true) == "+156,32\(nbsp)€")
        #expect(pl.eurCents(-0.001, signed: true) == "0,00\(nbsp)€")
        #expect(pl.eur(-0.3) == pl.eur(0))
        #expect(pl.eur(-114, signed: true).contains("114"))
    }

    @Test("Строка меню: вниз до целых")
    func floorForMenuBar() {
        #expect(pl.eur((-147.3).rounded(.down)) == "-148\(nbsp)€")
        #expect(pl.eur((115.99).rounded(.down)) == "115\(nbsp)€")
    }

    @Test("Регион США")
    func unitedStates() {
        let us = Formats(locale: Locale(identifier: "en_US"))
        #expect(us.eur(12_345) == "€12,345")
        #expect(us.decimal2(0.52) == "0.52")
    }
}
