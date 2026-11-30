import Foundation
import MomaCore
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

/// Числа и суммы по настройкам системы (регион). При смене региона формат обновляется.
@MainActor
enum Money {
    private static var formats = Formats()
    private static let localeObserver = NotificationCenter.default.addObserver(
        forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: .main
    ) { _ in
        MainActor.assumeIsolated { formats = Formats() }
    }

    private static var current: Formats {
        _ = localeObserver
        return formats
    }

    /// Целые евро: `12 345 €` (для региона Польша).
    static func eur(_ value: Double) -> String { current.eur(value) }

    /// Евро с центами, для среднего чека: `2,60 €`.
    static func eurCents(_ value: Double) -> String { current.eurCents(value) }

    /// Со знаком «+» у положительных, для прибыли: `+150 €`, `−114 €`.
    static func signedEur(_ value: Double) -> String { current.eur(value, signed: true) }

    static func integer(_ value: Int) -> String { current.integer(value) }

    /// `value` в процентах: 8 → `8%`.
    static func percent(_ value: Double) -> String { current.percent(value) }

    /// Коэффициент: `0,52`.
    static func decimal2(_ value: Double) -> String { current.decimal2(value) }

    static func color(_ value: Double) -> Color {
        if value.rounded() > 0 { return Palette.positiveText }
        if value.rounded() < 0 { return Palette.negativeText }
        return .secondary
    }
}
