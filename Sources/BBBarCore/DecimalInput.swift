import Foundation

/// Разбор и показ чисел в полях ввода (порог, %, коэффициент).
/// Принимает и запятую, и точку как разделитель дроби, пробелы между тысячами игнорирует.
public enum DecimalInput {
    /// `"12 300"` → 12300, `"0,565"` → 0.565, `"0.56"` → 0.56, пусто или мусор → `nil`.
    public static func parse(_ text: String) -> Double? {
        let cleaned = text
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: "\u{202F}", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, cleaned.filter({ $0 == "." }).count <= 1,
              let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    /// Число для поля: без разделителя тысяч (чтобы редактировать), дробь — по региону, до `maxFractionDigits` знаков.
    public static func format(_ value: Double?, maxFractionDigits: Int = 3, locale: Locale = .autoupdatingCurrent) -> String {
        guard let value, value.isFinite else { return "" }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = maxFractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
