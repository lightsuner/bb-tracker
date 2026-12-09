import Foundation
import BBTrackerCore
import SwiftUI

/// Мягкие (пастельные) цвета вместо ярких системных.
public enum Palette {
    /// Заливка полосы после порога.
    public static let positiveFill = Color(red: 0.56, green: 0.80, blue: 0.62)
    /// Заливка полосы до порога.
    public static let negativeFill = Color(red: 0.93, green: 0.62, blue: 0.60)
    /// Текст плюсовых сумм: чуть темнее заливки, чтобы читался на светлом фоне.
    public static let positiveText = Color(red: 0.30, green: 0.62, blue: 0.42)
    public static let negativeText = Color(red: 0.84, green: 0.38, blue: 0.36)
    /// Засечка порога: пастельный жёлтый.
    public static let marker = Color(red: 0.98, green: 0.86, blue: 0.50)
    public static let markerStroke = Color(red: 0.55, green: 0.45, blue: 0.20)

    /// Деньги: 11 ступеней «тёплый → холодный» по уровням `MoneyScale`
    /// (4 в минусе от тёмно-красного к коралловому, янтарь около нуля, 6 в плюсе к бирюзе и синему).
    public static let moneyLevelHex = [
        "#B23B3A", "#CF5452", "#E07466", "#EB9A8C",
        "#D9A23A",
        "#C2C25A", "#97C459", "#6BAE45", "#2FA36B", "#1A93A0", "#2F6FB8",
    ]
    public static let moneyLevels: [Color] = moneyLevelHex.map(Color.init(hex:))

    public static func money(_ value: Double, scale: MoneyScale) -> Color {
        moneyLevels[scale.level(value)]
    }
}

extension Color {
    /// `#RRGGBB`; неправильная строка — чёрный.
    public init(hex: String) {
        let c = Self.rgb(hex: hex) ?? (0, 0, 0)
        self.init(red: c.red, green: c.green, blue: c.blue)
    }

    /// Компоненты `#RRGGBB` от 0 до 1; `nil`, если строка не такого вида.
    static func rgb(hex: String) -> (red: Double, green: Double, blue: Double)? {
        guard hex.count == 7, hex.first == "#", let v = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
}

/// Числа и суммы по настройкам системы (регион). При смене региона формат обновляется.
@MainActor
public enum Money {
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
    public static func eur(_ value: Double) -> String { current.eur(value) }

    /// Евро с центами, для среднего чека: `2,60 €`.
    public static func eurCents(_ value: Double) -> String { current.eurCents(value) }

    /// Прибыль и доля с центами: `+156,32 €`, `-147,05 €`.
    public static func signedEurCents(_ value: Double) -> String { current.eurCents(value, signed: true) }

    /// Сумма с центами без знака «+»: `115,27 €`.
    public static func eurCentsPlain(_ value: Double) -> String { current.eurCents(value) }

    /// Для строки меню: округление вниз до целых евро.
    public static func eurFloor(_ value: Double) -> String { current.eur(value.rounded(.down)) }

    public static func integer(_ value: Int) -> String { current.integer(value) }

    /// `value` в процентах: 8 → `8%`.
    public static func percent(_ value: Double) -> String { current.percent(value) }

    /// Коэффициент: `0,56`, `0,565` (до трёх знаков).
    public static func coefficient(_ value: Double) -> String { current.coefficient(value) }

    /// Цвет суммы по шкале (см. `MoneyScale`, `Palette.moneyLevels`).
    public static func color(_ value: Double, scale: MoneyScale) -> Color {
        Palette.money(value, scale: scale)
    }
}
