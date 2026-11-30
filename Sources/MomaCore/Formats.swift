import Foundation

/// Форматирование чисел по настройкам системы (регион в «Язык и регион»):
/// разделители тысяч и дроби, положение знака € и знака процента.
/// Для региона Польша: `12 345 €`, `2,60 €`, `0,52`, `8%`.
public struct Formats {
    public let locale: Locale

    private let euros: NumberFormatter
    private let signedEuros: NumberFormatter
    private let eurosWithCents: NumberFormatter
    private let integers: NumberFormatter
    private let percents: NumberFormatter
    private let decimals2: NumberFormatter

    public init(locale: Locale = .autoupdatingCurrent) {
        self.locale = locale

        func currency(fractionDigits: Int) -> NumberFormatter {
            let f = NumberFormatter()
            f.locale = locale
            f.numberStyle = .currency
            f.currencyCode = "EUR"
            f.minimumFractionDigits = fractionDigits
            f.maximumFractionDigits = fractionDigits
            return f
        }
        euros = currency(fractionDigits: 0)
        eurosWithCents = currency(fractionDigits: 2)
        signedEuros = currency(fractionDigits: 0)
        signedEuros.positivePrefix = signedEuros.plusSign + signedEuros.positivePrefix

        integers = NumberFormatter()
        integers.locale = locale
        integers.numberStyle = .decimal
        integers.maximumFractionDigits = 0

        percents = NumberFormatter()
        percents.locale = locale
        percents.numberStyle = .percent
        percents.minimumFractionDigits = 0
        percents.maximumFractionDigits = 1

        decimals2 = NumberFormatter()
        decimals2.locale = locale
        decimals2.numberStyle = .decimal
        decimals2.minimumFractionDigits = 2
        decimals2.maximumFractionDigits = 2
    }

    /// Целые евро. `signed` — со знаком «+» у положительных (для прибыли).
    public func eur(_ value: Double, signed: Bool = false) -> String {
        var rounded = value.rounded()
        if rounded == 0 { rounded = 0 }  // без «−0»
        let formatter = signed ? signedEuros : euros
        return formatter.string(from: NSNumber(value: rounded)) ?? "\(Int(rounded)) €"
    }

    /// Евро с центами (средний чек).
    public func eurCents(_ value: Double) -> String {
        eurosWithCents.string(from: NSNumber(value: value)) ?? String(format: "%.2f €", value)
    }

    public func integer(_ value: Int) -> String {
        integers.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// `value` в процентах: 8 → «8%».
    public func percent(_ value: Double) -> String {
        percents.string(from: NSNumber(value: value / 100)) ?? "\(value)%"
    }

    /// Два знака после запятой (коэффициент).
    public func decimal2(_ value: Double) -> String {
        decimals2.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }
}
