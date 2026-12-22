import BBTrackerCore
import SwiftUI

/// Полоса выручки с засечкой порога. Геометрия — `ThresholdBarLayout`:
/// до порога засечка на 90%, после — пропорционально выручке (от 10% до 90%).
/// До порога полоса светло-красная (доля в минусе), после — зелёная.
public struct ThresholdBar: View {
    let revenue: Double
    let threshold: Double
    var height: CGFloat = 4
    /// Ожидаемая выручка к концу месяца: светлая часть полосы.
    var forecastRevenue: Double?
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    public init(revenue: Double, threshold: Double, height: CGFloat = 4, forecastRevenue: Double? = nil) {
        self.revenue = revenue
        self.threshold = threshold
        self.height = height
        self.forecastRevenue = forecastRevenue
    }

    /// Засечка выше полосы, чтобы её было видно на любом цвете.
    private var markerHeight: CGFloat { height + 8 }
    private var layout: ThresholdBarLayout { ThresholdBarLayout(revenue: revenue, threshold: threshold, forecastRevenue: forecastRevenue) }
    private var above: Bool { revenue >= threshold }

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let layout = layout
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18)).frame(height: height)
                // Прогноз: та же краска светлее — куда дорастёт выручка к концу месяца.
                if let forecast = layout.forecast, let expected = forecastRevenue {
                    Capsule()
                        .fill((expected >= threshold ? Palette.positiveFill : Palette.negativeFill).opacity(0.4))
                        .frame(width: max(width * forecast, height), height: height)
                }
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

/// «прогноз ≈ +770 €» и под ним мелко «от +640 до +900 €»: прогноз вашей прибыли на конец месяца (`Forecast`).
public struct ForecastLabel: View {
    let forecast: ProfitForecast?
    let scale: MoneyScale
    var alignment: HorizontalAlignment = .trailing
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    public init(forecast: ProfitForecast?, scale: MoneyScale, alignment: HorizontalAlignment = .trailing) {
        self.forecast = forecast
        self.scale = scale
        self.alignment = alignment
    }

    public var body: some View {
        if let forecast {
            VStack(alignment: alignment, spacing: 0) {
                (Text("\(L.forecastWord) ")
                    + Text(L.approximately(Money.signedEur(forecast.share)))
                        .foregroundColor(Money.color(forecast.share, scale: scale))
                        .fontWeight(.semibold))
                    .lineLimit(1)
                Text(L.forecastRange(Money.signedEur(forecast.low), Money.signedEur(forecast.high)))
                    .font(.caption2)
                    .lineLimit(1)
            }
            .monospacedDigit()
            .help(L.forecastHelp)
            .accessibilityIdentifier("forecast")
        }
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

/// «сегодня +45,20 €» под итогом: прирост вашей прибыли за сегодня по всем точкам.
/// Цвет — по шкале итога, делённой на 30 (дневная шкала).
public struct TodayGainLabel: View {
    let gain: Double?
    let scale: MoneyScale
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    public init(gain: Double?, scale: MoneyScale) {
        self.gain = gain
        self.scale = scale
    }

    public var body: some View {
        if let gain {
            (Text("\(L.todayWord) ")
                + Text(Money.signedEurCents(gain))
                    .foregroundColor(Money.color(gain, scale: scale.scaled(by: MoneyScale.dayFactor)))
                    .fontWeight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .help(L.todayGainHelp)
                .accessibilityIdentifier("todayGain")
        }
    }
}

/// Подпись над суммой и мелкое пояснение под ней.
struct StatBlock: View {
    let title: String
    let value: String
    let color: Color
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(color)
            if let detail {
                Text(detail).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// «Сегодня» и «Прогноз» рядом: итог в окне Mac и на главном экране iPhone.
public struct SummaryStats: View {
    let todayGain: Double?
    let forecast: ProfitForecast?
    let scale: MoneyScale
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    public init(todayGain: Double?, forecast: ProfitForecast?, scale: MoneyScale) {
        self.todayGain = todayGain
        self.forecast = forecast
        self.scale = scale
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 24) {
            if let todayGain {
                StatBlock(title: SalesPeriod.today.title, value: Money.signedEurCents(todayGain),
                          color: Money.color(todayGain, scale: scale.scaled(by: MoneyScale.dayFactor)))
                    .help(L.todayGainHelp)
                    .accessibilityIdentifier("todayGain")
            }
            if let forecast {
                StatBlock(title: L.forecastTitle, value: L.approximately(Money.signedEur(forecast.share)),
                          color: Money.color(forecast.share, scale: scale),
                          detail: L.forecastRange(Money.signedEur(forecast.low), Money.signedEur(forecast.high)))
                    .help(L.forecastHelp)
                    .accessibilityIdentifier("forecast")
            }
        }
    }
}

/// Столбец от общего нуля: минус влево, плюс вправо (`DivergingBarLayout`).
struct DivergingBar: View {
    let layout: DivergingBarLayout
    let color: Color
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2.5).fill(Color.secondary.opacity(0.12))
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(color)
                    .frame(width: layout.length > 0 ? max(width * layout.length, 2) : 0)
                    .offset(x: min(width * layout.start, width - 2))
                Rectangle()
                    .fill(Color.secondary.opacity(0.6))
                    .frame(width: 1, height: height + 4)
                    .offset(x: min(width * layout.zero, width - 1))
            }
            .frame(height: height)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Значок у прогноза в минусе: контурный — прогноз в минусе, но диапазон заходит в плюс; залитый — в минусе весь диапазон.
/// Не треугольник: треугольником отмечена ошибка обновления.
struct ForecastLossIcon: View {
    let outlook: ProfitForecast.Outlook
    /// Перерисовать при смене языка (подпись для VoiceOver — из `L`).
    @Environment(\.appLanguage) private var language

    var body: some View {
        if outlook != .profit {
            Image(systemName: outlook == .loss ? "arrow.down.right.circle.fill" : "arrow.down.right.circle")
                .accessibilityLabel(L.forecastLoss)
        }
    }
}
