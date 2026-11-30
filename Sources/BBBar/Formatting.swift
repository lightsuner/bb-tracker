import Foundation
import BBBarCore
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

    /// Деньги: 11 ступеней «тёплый → холодный» по уровням `MoneyScale`
    /// (4 в минусе от тёмно-красного к коралловому, янтарь около нуля, 6 в плюсе к бирюзе и синему).
    static let moneyLevels: [Color] = [
        "#B23B3A", "#CF5452", "#E07466", "#EB9A8C",
        "#D9A23A",
        "#C2C25A", "#97C459", "#6BAE45", "#2FA36B", "#1A93A0", "#2F6FB8",
    ].map(Color.init(hex:))

    static func money(_ value: Double, scale: MoneyScale) -> Color {
        moneyLevels[scale.level(value)]
    }
}

extension Color {
    /// `#RRGGBB`.
    init(hex: String) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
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

    /// Прибыль и доля с центами: `+156,32 €`, `-147,05 €`.
    static func signedEurCents(_ value: Double) -> String { current.eurCents(value, signed: true) }

    /// Сумма с центами без знака «+»: `115,27 €`.
    static func eurCentsPlain(_ value: Double) -> String { current.eurCents(value) }

    /// Для строки меню: округление вниз до целых евро.
    static func eurFloor(_ value: Double) -> String { current.eur(value.rounded(.down)) }

    static func integer(_ value: Int) -> String { current.integer(value) }

    /// `value` в процентах: 8 → `8%`.
    static func percent(_ value: Double) -> String { current.percent(value) }

    /// Коэффициент: `0,52`.
    static func decimal2(_ value: Double) -> String { current.decimal2(value) }

    /// Цвет суммы по шкале (см. `MoneyScale`, `Palette.moneyLevels`).
    static func color(_ value: Double, scale: MoneyScale) -> Color {
        Palette.money(value, scale: scale)
    }
}
