import BBTrackerCore
import SwiftUI

/// Полоса выручки с засечкой порога. Геометрия — `ThresholdBarLayout`:
/// до порога засечка на 90%, после — пропорционально выручке (от 10% до 90%).
/// До порога полоса светло-красная (доля в минусе), после — зелёная.
public struct ThresholdBar: View {
    let revenue: Double
    let threshold: Double
    var height: CGFloat = 4
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    public init(revenue: Double, threshold: Double, height: CGFloat = 4) {
        self.revenue = revenue
        self.threshold = threshold
        self.height = height
    }

    /// Засечка выше полосы, чтобы её было видно на любом цвете.
    private var markerHeight: CGFloat { height + 8 }
    private var layout: ThresholdBarLayout { ThresholdBarLayout(revenue: revenue, threshold: threshold) }
    private var above: Bool { revenue >= threshold }

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let layout = layout
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18)).frame(height: height)
                Capsule()
                    .fill(above ? Palette.positiveFill : Palette.negativeFill)
                    .frame(width: max(width * layout.fill, layout.fill > 0 ? height : 0), height: height)
                // Засечка порога: пастельная жёлтая с коричневатой обводкой — видна на красном, зелёном и в тёмной теме.
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Palette.marker)
                    .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Palette.markerStroke, lineWidth: 0.75))
                    .frame(width: 4, height: markerHeight)
                    .offset(x: width * layout.marker - 2)
            }
            .frame(height: markerHeight)
        }
        .frame(height: markerHeight)
        .accessibilityLabel(L.revenueOfThreshold(Money.eur(revenue), Money.eur(threshold)))
    }
}

/// Индикатор входа в MoMa: зелёный — вход прошёл, красный — отклонён, серый — нет данных для входа или ещё не проверяли.
public struct AuthDot: View {
    let status: AuthStatus
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    public init(status: AuthStatus) { self.status = status }

    public var body: some View {
        Circle()
            .fill(color)
            .frame(width: 10, height: 10)
            .overlay(Circle().stroke(Color.primary.opacity(0.15)))
            .help(help)
    }

    private var color: Color {
        switch status {
        case .ok: return Palette.positiveFill
        case .rejected: return Palette.negativeText
        case .noCredentials, .unknown: return .gray
        }
    }

    private var help: String {
        switch status {
        case .ok: return L.authOK
        case .rejected(let error): return error.message
        case .noCredentials: return L.authNoCredentials
        case .unknown: return L.authUnknown
        }
    }
}

extension SalesPeriod {
    /// Подпись периода на текущем языке.
    public var title: String { L.period(self) }
}

/// Дробь «в плюсе / с данными» в рамке: `7/11` (`PointsInProfit`). Строка меню Mac и малый виджет iPhone.
/// Цвета задаются снаружи: строка меню рисуется в картинку и сама выбирает оттенки под тему.
public struct PointsInProfitBadge: View {
    let value: PointsInProfit
    let positive: Color
    let muted: Color
    let fontSize: CGFloat
    /// Перерисовать при смене языка (подпись для VoiceOver — из `L`).
    @Environment(\.appLanguage) private var language

    public init(_ value: PointsInProfit, positive: Color, muted: Color, fontSize: CGFloat = 10) {
        self.value = value
        self.positive = positive
        self.muted = muted
        self.fontSize = fontSize
    }

    public var body: some View {
        HStack(spacing: 0) {
            Text(Money.integer(value.inProfit)).foregroundStyle(positive)
            Text("/" + Money.integer(value.total)).foregroundStyle(muted)
        }
        .font(.system(size: fontSize, weight: .semibold).monospacedDigit())
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, fontSize * 0.4)
        .padding(.vertical, 0.5)
        .overlay(RoundedRectangle(cornerRadius: fontSize * 0.45).strokeBorder(muted.opacity(0.7), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.Widget.inProfit(Money.integer(value.inProfit), of: Money.integer(value.total)))
    }
}
