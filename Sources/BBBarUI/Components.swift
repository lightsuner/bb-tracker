import BBBarCore
import SwiftUI

/// Полоса выручки с засечкой порога. Геометрия — `ThresholdBarLayout`:
/// до порога засечка на 90%, после — пропорционально выручке (от 10% до 90%).
/// До порога полоса светло-красная (доля в минусе), после — зелёная.
public struct ThresholdBar: View {
    let revenue: Double
    let threshold: Double
    var height: CGFloat = 4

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
        .accessibilityLabel("Выручка \(Money.eur(revenue)) из порога \(Money.eur(threshold))")
    }
}

/// Индикатор входа в MoMa: зелёный — вход прошёл, красный — отклонён, серый — нет данных для входа или ещё не проверяли.
public struct AuthDot: View {
    let status: AuthStatus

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
        case .ok: return "Вход в MoMa прошёл"
        case .rejected(let message): return message
        case .noCredentials: return "Нет логина или пароля"
        case .unknown: return "Вход ещё не проверялся"
        }
    }
}

extension SalesPeriod {
    public var title: String {
        switch self {
        case .today: return "Сегодня"
        case .yesterday: return "Вчера"
        case .thisWeek: return "Эта неделя"
        case .lastWeek: return "Прошлая неделя"
        case .thisMonth: return "Этот месяц"
        case .lastMonth: return "Прошлый месяц"
        }
    }
}
