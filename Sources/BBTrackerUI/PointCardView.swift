import BBTrackerCore
import SwiftUI

/// Компактная карточка точки: панель строки меню на Mac, список точек на iPhone.
public struct PointCardView: View {
    let point: CoffeePoint
    let state: PointState?
    /// Последний удачный снимок: показываем его, даже если текущее обновление упало.
    let snapshot: PointSnapshot?
    /// Прогноз на конец месяца: «→ ≈ +370 €» у суммы и светлая часть полосы.
    let forecast: ProfitForecast?
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    public init(point: CoffeePoint, state: PointState?, snapshot: PointSnapshot?, forecast: ProfitForecast? = nil) {
        self.point = point
        self.state = state
        self.snapshot = snapshot
        self.forecast = forecast
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            if let s = snapshot {
                ThresholdBar(revenue: s.estimate.revenue, threshold: s.estimate.threshold, height: 4,
                             forecastRevenue: forecast?.revenue)
                HStack(spacing: 5) {
                    Text("\(Money.eur(s.estimate.revenue)) / \(Money.eur(s.estimate.threshold))")
                        .fixedSize()
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    todayLine(s)
                    machinesBadge(s.machines)
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            if case .failed(let error) = state {
                ErrorMessageView(error, compact: true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(point.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            switch state {
            case .loading?, nil:
                ProgressView().controlSize(.mini)
            case .failed?:
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.caption)
            case .ok?:
                EmptyView()
            }
            Spacer()
            if let s = snapshot {
                Text(Money.signedEurCents(s.estimate.share))
                    .font(.callout.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Money.color(s.estimate.share, scale: .point(point)))
                    .help(L.yourShareHelp(Money.percent(point.sharePercent)))
                    .fixedSize()
                if let forecast {
                    // Прогноз в минусе выделен значком и жирным: сам минус в середине месяца — норма.
                    let loss = forecast.outlook != .profit
                    HStack(spacing: 3) {
                        if loss {
                            ForecastLossIcon(outlook: forecast.outlook)
                        } else {
                            Text("→").foregroundColor(.secondary)
                        }
                        Text(L.approximately(Money.signedEur(forecast.share))).fontWeight(loss ? .bold : .regular)
                    }
                        .foregroundStyle(Money.color(forecast.share, scale: .point(point)))
                        .font(.caption.monospacedDigit())
                        .lineLimit(1)
                        .fixedSize()
                        .help(L.forecastHelp)
                }
            }
        }
    }

    /// «сегодня +16,97 € · 303,33 € · 116 ☕»: прирост вашей прибыли за сегодня (цвет — по дневной шкале точки),
    /// выручка и чашки за сегодня. Узко (iPhone) — без чашек, совсем узко — только прирост.
    private func todayLine(_ s: PointSnapshot) -> some View {
        let gain = s.todayGain?.share ?? 0
        let head = Text("\(L.todayWord) ")
            + Text(Money.signedEurCents(gain))
                .foregroundColor(Money.color(gain, scale: MoneyScale.point(point).scaled(by: MoneyScale.dayFactor)))
        let revenue = Text(" · \(Money.eurCents(s.today?.revenue ?? 0))")
        let cups = Text(" · \(Money.integer(s.today?.cups ?? 0)) \(Image(systemName: "cup.and.saucer.fill"))")
        return ViewThatFits(in: .horizontal) {
            (head + revenue + cups).fixedSize()
            (head + revenue).fixedSize()
            head.fixedSize()
        }
        .help(L.todayGainHelp)
    }

    /// Молчащие автоматы — только если есть: оранжевые — 1–24 ч, красные — больше суток.
    @ViewBuilder
    private func machinesBadge(_ m: MachineStatus) -> some View {
        let silent = m.silent1to24 + m.silentOver24
        if silent > 0 {
            HStack(spacing: 4) {
                if m.silent1to24 > 0 { silentCount(m.silent1to24, "wifi.exclamationmark", .orange) }
                if m.silentOver24 > 0 { silentCount(m.silentOver24, "wifi.slash", .red) }
            }
            .fixedSize()
            .help(L.silentHelp(m.silent1to24, m.silentOver24))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L.silentHelp(m.silent1to24, m.silentOver24))
        }
    }

    private func silentCount(_ count: Int, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 1) {
            Image(systemName: icon)
            Text(Money.integer(count))
        }
        .foregroundStyle(color)
    }
}
