import Foundation
import BBBarCore

// Самопроверки без XCTest: swift run BBBarChecks

var failures = 0
func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if condition {
        print("ok   \(message)")
    } else {
        failures += 1
        print("FAIL \(message) (строка \(line))")
    }
}
func near(_ a: Double, _ b: Double, _ eps: Double = 0.01) -> Bool { abs(a - b) < eps }

// MARK: Формула (примеры из обсуждения)

check(near(ProfitFormula.share(of: ProfitFormula.pointProfit(revenue: 14_000, threshold: 10_600), percent: 8), 141.44),
      "14.000 при пороге 10.600 и 8% → € 141,44")
check(near(ProfitFormula.share(of: ProfitFormula.pointProfit(revenue: 8_000, threshold: 10_600), percent: 8), -108.16),
      "8.000 → −€ 108,16")
check(near(ProfitFormula.share(of: ProfitFormula.pointProfit(revenue: 0, threshold: 10_600), percent: 8), -440.96),
      "нулевая выручка → −€ 440,96")
check(near(ProfitFormula.share(of: ProfitFormula.pointProfit(revenue: 33_941.29, threshold: 10_600), percent: 8), 971.0),
      "Riverside-1, октябрь 2026 → € 971 (факт € 945)")

// MARK: Значение на сегодня (полный месячный порог)

let below = ProfitEstimator.estimate(revenueThisMonth: 6_000, threshold: 10_600, sharePercent: 8)
check(!below.isAboveThreshold && near(below.share, -191.36), "6.000 из 10.600 → −€ 191,36")
let above = ProfitEstimator.estimate(revenueThisMonth: 12_000, threshold: 10_600, sharePercent: 8)
check(above.isAboveThreshold && near(above.pointProfit, 728) && near(above.share, 58.24), "12.000 из 10.600 → прибыль € 728, доля € 58,24")

let custom = ProfitEstimator.estimate(revenueThisMonth: 12_000, threshold: 10_600, sharePercent: 8, coefficient: 0.6)
check(near(custom.pointProfit, 840) && custom.coefficient == 0.6, "свой коэффициент 0,6 → прибыль € 840")

var utc = Calendar(identifier: .gregorian)
utc.timeZone = TimeZone(identifier: "UTC")!
let midNovember = utc.date(from: DateComponents(year: 2026, month: 11, day: 16))!
check(near(ProfitEstimator.monthFraction(now: midNovember, calendar: utc), 0.5), "16 ноября 00:00 = половина месяца")

// MARK: Формат чисел по региону

let pl = Formats(locale: Locale(identifier: "en_US@rg=plzzzz"))
let nbsp = "\u{00A0}"
check(pl.eur(12_345.4) == "12\(nbsp)345\(nbsp)€", "регион Польша: 12 345 € → \(pl.eur(12_345.4))")
check(pl.eurCents(2.6) == "2,60\(nbsp)€", "регион Польша: 2,60 € → \(pl.eurCents(2.6))")
check(pl.decimal2(0.52) == "0,52", "регион Польша: коэффициент 0,52")
check(pl.integer(1200) == "1\(nbsp)200", "регион Польша: 1 200 чашек")
check(pl.eur(150, signed: true).hasPrefix("+") && pl.eur(-114, signed: true).contains("114"), "знак у прибыли: \(pl.eur(150, signed: true)) / \(pl.eur(-114, signed: true))")
check(pl.eur(-0.3) == pl.eur(0), "без «−0»")
check(pl.eurCents(156.324, signed: true) == "+156,32\(nbsp)€" && pl.eurCents(-0.001, signed: true) == "0,00\(nbsp)€", "доля с центами: \(pl.eurCents(156.324, signed: true))")
check(ProfitFormula.cents(1.005) == 1.01 || ProfitFormula.cents(1.005) == 1.0, "округление до центов")
check(ProfitFormula.cents(-147.055) <= -147.05 && ProfitFormula.cents(-147.055) >= -147.06, "центы у отрицательных")
let est = ProfitEstimator.estimate(revenueThisMonth: 12_634.37, threshold: 10_600, sharePercent: 10)
check(est.pointProfit == 1057.87 && est.share == 105.79, "прибыль и доля точки в центах: \(est.pointProfit) / \(est.share)")
check(pl.eur((-147.3).rounded(.down)) == "-148\(nbsp)€" && pl.eur((115.99).rounded(.down)) == "115\(nbsp)€", "строка меню: вниз до целых")
let us = Formats(locale: Locale(identifier: "en_US"))
check(us.eur(12_345) == "€12,345" && us.decimal2(0.52) == "0.52", "регион США: \(us.eur(12_345)), \(us.decimal2(0.52))")

// MARK: Шкала цвета денег

let pts3 = [
    CoffeePoint(name: "A", username: "a", threshold: 10_600, sharePercent: 8),
    CoffeePoint(name: "B", username: "b", threshold: 9_500, sharePercent: 8),
    CoffeePoint(name: "C", username: "c", threshold: 10_350, sharePercent: 2),
]
let total = MoneyScale.total(pts3)
check(near(total.min, -1_815) && near(total.max, 3_600), "итог: шкала −1 815 … +3 600")
let p1 = MoneyScale.point(pts3[0])
check(near(p1.min, -848) && near(p1.max, 1_600), "точка 8%: −848 … +1 600")
check(total.level(-1_815) == 0 && total.level(-5_000) == 0, "минимум и ниже → уровень 0")
check(total.level(0) == MoneyScale.zeroLevel && total.level(50) == 4 && total.level(-30) == 4, "около нуля → уровень 4")
check(total.level(-373) == 3, "худший месяц −373 → уровень 3 (−25…0%)")
check(total.level(777) == 6, "средний +777 → уровень 6 (15…30%)")
check(total.level(2_466) == 9, "лучший +2 466 → уровень 9 (60…80%)")
check(total.level(3_600) == 10 && total.level(9_999) == 10, "максимум и выше → уровень 10")
check(MoneyScale.point(threshold: 10_600, sharePercent: 2).level(255) == MoneyScale.point(threshold: 10_600, sharePercent: 8).level(1_020), "одинаковый уровень при разных долях")

// MARK: Засечка порога на полосе

let l0 = ThresholdBarLayout(revenue: 0, threshold: 10_000)
check(near(l0.marker, 0.9) && near(l0.fill, 0), "выручка 0: засечка на 90%, полоса пустая")
let l5 = ThresholdBarLayout(revenue: 5_000, threshold: 10_000)
check(near(l5.marker, 0.9) && near(l5.fill, 0.45), "5.000 из 10.000: засечка 90%, полоса 45%")
let l10 = ThresholdBarLayout(revenue: 10_000, threshold: 10_000)
check(near(l10.marker, 0.9) && near(l10.fill, 0.9), "ровно порог: полоса доходит до засечки")
let l105 = ThresholdBarLayout(revenue: 10_500, threshold: 10_000)
check(near(l105.marker, 0.9) && near(l105.fill, 0.945), "чуть выше порога: засечка ещё на 90%")
let l20 = ThresholdBarLayout(revenue: 20_000, threshold: 10_000)
check(near(l20.marker, 0.5) && near(l20.fill, 1), "20.000 при пороге 10.000: засечка посередине")
let l30 = ThresholdBarLayout(revenue: 30_000, threshold: 10_000)
check(near(l30.marker, 1.0 / 3, 0.0001) && near(l30.fill, 1), "30.000: засечка на 33,3%")
let l200 = ThresholdBarLayout(revenue: 200_000, threshold: 10_000)
check(near(l200.marker, 0.1), "очень большая выручка: засечка не левее 10%")

// MARK: Разбор виджетов на JSON из APK

func fixture(_ name: String) -> Any {
    let url = Bundle.module.url(forResource: name, withExtension: "json")!
    return try! JSONSerialization.jsonObject(with: Data(contentsOf: url))
}

let machines = WidgetParsing.machineStatus(from: fixture("get_dashboard_active_machines_boxes"))
check(machines.total > 0, "виджет 43: всего автоматов \(machines.total)")

if let sales = WidgetParsing.salesSummary(from: fixture("get_dashboard_sales_table")) {
    // В JSON из APK строки во многих валютах — все сохраняются.
    check(sales.currencies.contains("EUR") && sales.currencies.contains("ILS") && sales.currencies.count > 2,
          "виджет 53: валют \(sales.currencies.count)")
    check(near(sales.byCurrency["EUR"]?[.thisMonth]?.amount ?? -1, 354.78), "виджет 53: EUR Credit Card за месяц = 354,78")
    check(near(sales.byCurrency["ILS"]?[.today]?.amount ?? -1, 52.45), "виджет 53: ILS Credit Card сегодня = 52,45")
    check(sales.byCurrency["EUR"]?[.lastMonth]?.transactions == 1401, "виджет 53: 1401 транзакция за прошлый месяц в EUR")
    let expected = sales.byCurrency.values.reduce(0) { $0 + ($1[.thisMonth]?.amount ?? 0) / 2 }
    let total = sales.totalEUR(.thisMonth) { amount, _ in amount / 2 }
    check(near(total ?? -1, expected), "виджет 53: сумма за месяц по всем валютам через курс")
} else {
    check(false, "виджет 53 разобран")
}

// MARK: Курсы ЕЦБ

let xml = """
<gesmes:Envelope><Cube><Cube time='2026-11-27'>
<Cube currency='USD' rate='1.0512'/><Cube currency='CZK' rate='24.310'/>
</Cube></Cube></gesmes:Envelope>
"""
if let rates = ExchangeRates.parse(xml: xml) {
    check(rates.date == "2026-11-27", "ЕЦБ: дата")
    check(near(rates.toEUR(24_310, currency: "CZK") ?? 0, 1_000), "ЕЦБ: 24.310 CZK = € 1.000")
    check(rates.toEUR(10, currency: "XXX") == nil, "ЕЦБ: неизвестная валюта → nil")
} else {
    check(false, "ЕЦБ: XML разобран")
}

// MARK: Keychain (временные записи, удаляются в конце)

let blobAccount = "checks-\(UUID().uuidString)"
do {
    let a = UUID(), b = UUID()
    check(try KeychainStore.loadAll(account: blobAccount) == nil, "Keychain: записи ещё нет")
    check(!KeychainStore.exists(account: blobAccount), "Keychain: exists → нет")
    try KeychainStore.saveAll([a: "pa", b: "pb"], account: blobAccount)
    check(try KeychainStore.loadAll(account: blobAccount) == [a: "pa", b: "pb"], "Keychain: все пароли одной записью")
    check(KeychainStore.label(account: blobAccount) == "BBBar: MoMa passwords", "Keychain: название записи по-английски")
    try KeychainStore.saveAll([a: "pa2"], account: blobAccount)
    check(try KeychainStore.loadAll(account: blobAccount) == [a: "pa2"], "Keychain: перезапись")
    try KeychainStore.delete(account: blobAccount)
    check(try KeychainStore.loadAll(account: blobAccount) == nil, "Keychain: удаление")
} catch {
    try? KeychainStore.delete(account: blobAccount)
    check(false, "Keychain: \(error.localizedDescription)")
}

print(failures == 0 ? "\nВсе проверки прошли" : "\nПровалено: \(failures)")
exit(failures == 0 ? 0 : 1)
