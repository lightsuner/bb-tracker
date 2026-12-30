#if os(macOS)
import AppKit
#endif
import BBTrackerCore
import Foundation
import SwiftUI
import Testing
@testable import BBTrackerUI

@Suite("Цвета")
struct PaletteTests {
    @Test("#RRGGBB разбирается, мусор — nil")
    func hex() throws {
        let c = try #require(Color.rgb(hex: "#FF8000"))
        #expect(c.red == 1 && c.green == 128.0 / 255 && c.blue == 0)
        #expect(Color.rgb(hex: "FF8000") == nil)
        #expect(Color.rgb(hex: "#FF80") == nil)
        #expect(Color.rgb(hex: "#GG8000") == nil)
    }

    @Test("Деньги: в каждом наборе разные ступени, по одной на уровень шкалы")
    func moneyLevels() {
        for hexes in [Palette.moneyLevelLightHex, Palette.moneyLevelDarkHex] {
            #expect(hexes.count == MoneyScale.levelCount)
            #expect(Set(hexes).count == MoneyScale.levelCount)
            #expect(hexes.allSatisfy { Color.rgb(hex: $0) != nil })
        }
        #expect(Palette.moneyLevels.count == MoneyScale.levelCount)
    }

    /// Контраст по WCAG между цветом `#RRGGBB` и фоном.
    private func contrast(_ hex: String, on background: String) throws -> Double {
        func luminance(_ hex: String) throws -> Double {
            let c = try #require(Color.rgb(hex: hex))
            func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin(c.red) + 0.7152 * lin(c.green) + 0.0722 * lin(c.blue)
        }
        let (a, b) = (try luminance(hex), try luminance(background))
        return (Swift.max(a, b) + 0.05) / (Swift.min(a, b) + 0.05)
    }

    @Test("Сумма читается на строке меню своей темы: светлая ≥ 3:1, тёмная ≥ 4,5:1")
    func menuBarContrast() throws {
        for hex in Palette.moneyLevelLightHex {
            let ratio = try contrast(hex, on: "#E6E6E6")
            #expect(ratio >= 3, "\(hex): \(ratio)")
        }
        for hex in Palette.moneyLevelDarkHex {
            let ratio = try contrast(hex, on: "#2B2B2B")
            #expect(ratio >= 4.5, "\(hex): \(ratio)")
        }
    }

    #if os(macOS)
    @Test("Цвет суммы сам выбирает набор по теме")
    func adaptiveColor() throws {
        let color = NSColor(Palette.moneyLevels[0])
        func hex(_ name: NSAppearance.Name) -> String {
            var result = ""
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                let c = color.usingColorSpace(.sRGB)!
                result = String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                                Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
            }
            return result
        }
        #expect(hex(.aqua) == Palette.moneyLevelLightHex[0])
        #expect(hex(.darkAqua) == Palette.moneyLevelDarkHex[0])
    }
    #endif

    @Test("Цвет суммы — ступень уровня шкалы, на краях и около нуля", arguments: [-5_000.0, -848, -1, 0, 1, 1_600, 50_000])
    func moneyColor(value: Double) {
        let scale = MoneyScale.point(threshold: 10_600, sharePercent: 8)
        #expect(Palette.money(value, scale: scale) == Palette.moneyLevels[scale.level(value)])
    }

    @Test("Минус — тёплые ступени, плюс — холодные")
    func sides() {
        let scale = MoneyScale.point(threshold: 10_600, sharePercent: 8)
        #expect(scale.level(scale.min) == 0)
        #expect(scale.level(scale.max) == MoneyScale.levelCount - 1)
        #expect(scale.level(0) == MoneyScale.zeroLevel)
    }
}

@Suite("Формат сумм в интерфейсе")
@MainActor
struct MoneyTests {
    @Test("Money повторяет Formats текущего региона", arguments: [0.0, 1_234.5, -147.05, 12_345.678])
    func matchesFormats(value: Double) {
        let f = Formats()
        #expect(Money.eur(value) == f.eur(value))
        #expect(Money.eurCents(value) == f.eurCents(value))
        #expect(Money.signedEurCents(value) == f.eurCents(value, signed: true))
        #expect(Money.percent(8) == f.percent(8))
        #expect(Money.coefficient(0.52) == f.coefficient(0.52))
    }

    @Test("Строка меню: вниз до целых евро, без ошибки на хвосте сложения", arguments: [
        (1_234.99, 1_234.0), (-0.5, -1.0), (-147.05, -148.0),
        (80.33 + 252.5 + 288.76 + 183.41, 805.0),  // в памяти 804,9999999999999
        (-805.0000000000001, -805.0),
    ])
    func floor(value: Double, expected: Double) {
        #expect(Money.eurFloor(value) == Formats().eur(expected))
    }
}

@Suite("Подписи")
struct TitleTests {
    @Test("У каждого периода своя подпись")
    func periods() {
        let titles = SalesPeriod.allCases.map(\.title)
        #expect(titles.allSatisfy { !$0.isEmpty })
        #expect(Set(titles).count == SalesPeriod.allCases.count)
    }
}

@Suite("Отрисовка")
@MainActor
struct RenderTests {
    let point = CoffeePoint(name: "Тест", username: "t", threshold: 10_600, sharePercent: 8)

    func snapshot(revenue: Double) throws -> PointSnapshot {
        let data = DashboardData(
            machines: MachineStatus(total: 10, connected: 8, silent1to24: 1, silentOver24: 1),
            sales: SalesSummary(byCurrency: ["EUR": [.thisMonth: CardSales(amount: revenue, transactions: 4_000),
                                                     .today: CardSales(amount: 300, transactions: 110)]]),
            entityId: 1)
        return try PointSnapshot.make(point: point, data: data, rates: nil, coefficient: 0.52)
    }

    @Test("Карточка точки рисуется: ниже порога, выше, ошибка, загрузка", arguments: [5_000.0, 15_000])
    func card(revenue: Double) throws {
        let s = try snapshot(revenue: revenue)
        for state: PointState? in [.ok(s), .failed(UserError(URLError(.notConnectedToInternet))), .loading, nil] {
            let renderer = ImageRenderer(content: PointCardView(point: point, state: state, snapshot: s).frame(width: 360))
            let image = try #require(renderer.cgImage)
            #expect(image.width > 0 && image.height > 0)
        }
    }

    @Test("Ошибка рисуется: коротко на карточке и с подробностями")
    func errorView() throws {
        let error = UserError(message: "Нет подключения к интернету.", details: "URLError -1009")
        for compact in [true, false] {
            #expect(ImageRenderer(content: ErrorMessageView(error, compact: compact).frame(width: 300)).cgImage != nil)
        }
        #expect(ImageRenderer(content: ErrorMessageView(UserError(message: "Без подробностей")).frame(width: 300)).cgImage != nil)
    }

    @Test("Пояснение порога и коэффициента рисуется (BBTRACKER_WIDGET_SNAPSHOTS — PNG в папку)")
    func settingsHelp() throws {
        // 420 — всплывающее окно на Mac, 360 — экран iPhone.
        for width in [420.0, 360] {
            let view = PointSettingsHelpView().padding(16).frame(width: width).background(Color.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.height > 200)
            if let dir = ProcessInfo.processInfo.environment["BBTRACKER_WIDGET_SNAPSHOTS"] {
                #if os(macOS)
                try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: dir).appendingPathComponent("settings-help-\(Int(width)).png"))
                #endif
            }
        }
    }

    @Test("Заголовок итога с месяцем на плашке рисуется")
    func profitTitle() {
        #expect(ImageRenderer(content: ProfitTitleView()).cgImage != nil)
    }

    @Test("Виджет рисуется: пол-ширины и вся ширина, свежие, устаревшие и пустые данные")
    func widget() throws {
        let fresh = SharedSummary.example
        var stale = fresh
        stale.updatedAt = Date().addingTimeInterval(-3 * 3600)
        var many = fresh
        many.pointCount = 5
        var negative = fresh
        negative.total = -1_234.56
        var allUp = fresh
        allUp.points = fresh.points.filter { $0.profit > 0 }
        let cases: [(String, SharedSummary?)] = [("fresh", fresh), ("stale", stale), ("many", many), ("negative", negative),
                                                 ("allUp", allUp), ("empty", nil)]
        let dir = ProcessInfo.processInfo.environment["BBTRACKER_WIDGET_SNAPSHOTS"]
        for (name, summary) in cases {
            for (size, width) in [(SummaryWidgetView.Size.small, 170.0), (.medium, 364.0)] {
                let view = SummaryWidgetView(summary: summary, size: size)
                    .padding(16)
                    .frame(width: width, height: 170)
                    .background(Color.white)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                let image = try #require(renderer.cgImage)
                #expect(image.width == Int(width * 2))
                if let dir {
                    #if os(macOS)
                    let rep = NSBitmapImageRep(cgImage: image)
                    try rep.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: dir).appendingPathComponent("widget-\(name)-\(size).png"))
                    #endif
                }
            }
        }
    }

    @Test("Полоса порога и индикатор входа рисуются")
    func components() throws {
        for (revenue, threshold) in [(0.0, 10_600.0), (9_000, 10_600), (30_000, 10_600), (100, 0)] {
            #expect(ImageRenderer(content: ThresholdBar(revenue: revenue, threshold: threshold).frame(width: 200)).cgImage != nil)
        }
        for status: AuthStatus in [.ok, .rejected(UserError(message: "нет")), .noCredentials, .unknown] {
            #expect(ImageRenderer(content: AuthDot(status: status)).cgImage != nil)
        }
    }
}
