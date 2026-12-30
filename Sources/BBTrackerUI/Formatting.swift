import Foundation
import BBTrackerCore
import SwiftUI

/// Мягкие (пастельные) цвета вместо ярких системных. Деньги — отдельная шкала `moneyLevels`.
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

    /// Деньги: 15 ступеней «тёплый → холодный» по уровням `MoneyScale`
    /// (6 в минусе от малинового через красный к оранжевому, янтарь около нуля,
    /// 8 в плюсе через зелёный и голубой к синему и фиолетовому).
    /// Два набора с одинаковой логикой оттенков: соседние ступени заметно различаются, сумма читается на фоне своей темы.
    /// Светлая тема: контраст с серым фоном строки меню (#E6E6E6) не меньше 3:1.
    public static let moneyLevelLightHex = [
        "#A0005D", "#C00059", "#DD0044", "#F12101", "#E05701", "#C06E01",
        "#9E7F01",
        "#6B8D00", "#028B4F", "#008EB3", "#0278C7", "#0058F7", "#4141FF", "#8300BA", "#280085",
    ]
    /// Тёмная тема: ярче, контраст с тёмной строкой меню (#2B2B2B) не меньше 4,5:1.
    public static let moneyLevelDarkHex = [
        "#FF44BF", "#FF5098", "#FE6075", "#FF7F70", "#FF9A68", "#FFA834",
        "#E8BF46",
        "#D5DB4C", "#A1EA4E", "#53EC8A", "#50E1B4", "#4CD4D9", "#66C3F4", "#87A9F2", "#AB92F1",
    ]
    public static let moneyLevelsLight: [Color] = moneyLevelLightHex.map(Color.init(hex:))
    public static let moneyLevelsDark: [Color] = moneyLevelDarkHex.map(Color.init(hex:))
    /// Ступени, которые сами выбирают набор по теме вида (карточки, панель, окно, виджет).
    public static let moneyLevels: [Color] = zip(moneyLevelLightHex, moneyLevelDarkHex).map(Color.init(lightHex:darkHex:))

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

    /// Цвет, который сам берёт `lightHex` или `darkHex` по теме, где его рисуют.
    public init(lightHex: String, darkHex: String) {
        let light = Self.rgb(hex: lightHex) ?? (0, 0, 0)
        let dark = Self.rgb(hex: darkHex) ?? (0, 0, 0)
        #if os(macOS)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1)
        })
        #else
        self.init(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
        })
        #endif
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

    /// Целые евро со знаком: `+770 €`, `-50 €` (прогноз).
    public static func signedEur(_ value: Double) -> String { current.eur(value, signed: true) }

    /// Сумма с центами без знака «+»: `115,27 €`.
    public static func eurCentsPlain(_ value: Double) -> String { current.eurCents(value) }

    /// Для строки меню: округление вниз до целых евро. Сначала до центов, как сумма в панели:
    /// иначе `804,9999…` в панели — `805,00`, а здесь — `804`.
    public static func eurFloor(_ value: Double) -> String { current.eur(ProfitFormula.cents(value).rounded(.down)) }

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
