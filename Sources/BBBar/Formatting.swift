import Foundation
import SwiftUI

/// Мягкие (пастельные) цвета вместо ярких системных.
enum Palette {
    /// Заливка полосы после порога.
    static let positiveFill = Color(red: 0.56, green: 0.80, blue: 0.62)
    /// Заливка полосы до порога.
    static let negativeFill = Color(red: 0.93, green: 0.62, blue: 0.60)
    /// Текст плюсовых сумм: чуть темнее заливки, чтобы читался на светлом фоне.
    static let positiveText = Color(red: 0.30, green: 0.62, blue: 0.42)
    static let negativeText = Color(red: 0.84, green: 0.38, blue: 0.36)
    /// Засечка порога: пастельный жёлтый.
    static let marker = Color(red: 0.98, green: 0.86, blue: 0.50)
    static let markerStroke = Color(red: 0.55, green: 0.45, blue: 0.20)
}

enum Money {
    private static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "."
        f.decimalSeparator = ","
        f.usesGroupingSeparator = true
        f.maximumFractionDigits = 0
        f.minimumFractionDigits = 0
        return f
    }()

    /// `€ 1.027`, `−€ 114`.
    static func eur(_ value: Double) -> String {
        let rounded = value.rounded()
        let number = formatter.string(from: NSNumber(value: abs(rounded))) ?? "\(Int(abs(rounded)))"
        return (rounded < 0 ? "−€ " : "€ ") + number
    }

    /// `€ 2,85` — с копейками, для среднего чека.
    static func eurCents(_ value: Double) -> String {
        "€ " + String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
    }

    /// `+€ 150` / `−€ 114` для прибыли.
    static func signedEur(_ value: Double) -> String {
        value.rounded() > 0 ? "+" + eur(value) : eur(value)
    }

    static func color(_ value: Double) -> Color {
        if value.rounded() > 0 { return Palette.positiveText }
        if value.rounded() < 0 { return Palette.negativeText }
        return .secondary
    }

    static func percent(_ value: Double) -> String {
        value == value.rounded() ? "\(Int(value))%" : String(format: "%.1f%%", value).replacingOccurrences(of: ".", with: ",")
    }
}
