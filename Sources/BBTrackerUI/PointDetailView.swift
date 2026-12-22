import BBTrackerCore
import SwiftUI

/// Подробности точки: доля, полоса порога, периоды, автоматы. Окно приложения на Mac (плотная карточка),
/// экран точки на iPhone (`large`: крупный текст, автоматы с подписями).
public struct PointDetailView: View {
    let point: CoffeePoint
    let state: PointState?
    let snapshot: PointSnapshot?
    let auth: AuthStatus
    /// Прогноз на конец месяца: светлая часть полосы и строка под формулой.
    let forecast: ProfitForecast?
    /// Отдельный экран точки: крупнее и с подписями вместо подсказок под мышкой; название — в заголовке экрана.
    let large: Bool
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    public init(point: CoffeePoint, state: PointState?, snapshot: PointSnapshot?, auth: AuthStatus, forecast: ProfitForecast? = nil,
                large: Bool = false) {
        self.point = point
        self.state = state
        self.snapshot = snapshot
        self.auth = auth
        self.forecast = forecast
        self.large = large
    }

    private var textFont: Font { large ? .subheadline : .caption }
    private var smallFont: Font { large ? .footnote : .caption2 }

    public var body: some View {
        VStack(alignment: .leading, spacing: large ? 16 : 8) {
            if large { largeHeader } else { header }

            if let s = snapshot {
                profit(s)
                if large { Divider() }
                periods(s)
                if large { Divider() }
                machines(s.machines)
                if s.currencies != ["EUR"] && !s.currencies.isEmpty {
                    Text(L.convertedAtECB(s.currencies.joined(separator: ", ")))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }

            if case .failed(let error) = state {
                ErrorMessageView(error)
            }
        }
        .padding(large ? 16 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: large ? 14 : 10))
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            AuthDot(status: auth)
            Text(point.name).font(.headline).lineLimit(1)
            if case .loading? = state { ProgressView().controlSize(.mini) }
            Spacer()
            if let s = snapshot {
                Text(Money.signedEurCents(s.estimate.share))
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Money.color(s.estimate.share, scale: .point(point)))
                    .fixedSize()
            }
        }
    }

    private var largeHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                ProfitTitleView(font: .subheadline.weight(.semibold))
                Spacer(minLength: 4)
                if case .loading? = state { ProgressView().controlSize(.mini) }
                AuthDot(status: auth)
            }
            if let s = snapshot {
                Text(Money.signedEurCents(s.estimate.share))
                    .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Money.color(s.estimate.share, scale: .point(point)))
            }
        }
    }

    private func profit(_ s: PointSnapshot) -> some View {
        let e = s.estimate
        let scale = MoneyScale.point(point)
        return VStack(alignment: .leading, spacing: large ? 10 : 3) {
            VStack(alignment: .leading, spacing: large ? 5 : 3) {
                ThresholdBar(revenue: e.revenue, threshold: e.threshold, height: large ? 8 : 6, forecastRevenue: forecast?.revenue)
                HStack {
                    Text("\(Money.eur(e.revenue)) / \(Money.eur(e.threshold))")
                    Spacer()
                    Text(e.isAboveThreshold
                         ? L.aboveThreshold(Money.eur(e.revenue - e.threshold))
                         : L.toThreshold(Money.eur(e.threshold - e.revenue)))
                        .foregroundStyle(e.isAboveThreshold ? Palette.positiveText : Palette.negativeText)
                }
                .font(textFont.monospacedDigit())
            }
            // Прибыль точки целиком; ваша часть — крупно в заголовке. Без цвета: шкала денег — для вашей прибыли.
            row(L.pointProfitRow, detail: nil,
                value: Money.signedEurCents(e.pointProfit), color: .primary)
                .help("(\(Money.eur(e.revenue)) − \(Money.eur(e.threshold))) × \(Money.coefficient(e.coefficient))")
            if let gain = s.todayGain, let today = s.today {
                row(SalesPeriod.today.title,
                    detail: "\(Money.eurCents(today.revenue)) × \(Money.coefficient(e.coefficient)) × \(Money.percent(point.sharePercent))",
                    value: Money.signedEurCents(gain.share),
                    color: Money.color(gain.share, scale: scale.scaled(by: MoneyScale.dayFactor)))
                    .help(L.todayGainHelp)
            }
            if let forecast {
                row(L.forecastRow, detail: L.forecastRange(Money.signedEur(forecast.low), Money.signedEur(forecast.high)),
                    value: L.approximately(Money.signedEur(forecast.share)), color: Money.color(forecast.share, scale: scale),
                    outlook: forecast.outlook)
                    .help(L.forecastHelp)
            }
            if let last = s.periods[.lastMonth] {
                let lastShare = ProfitFormula.share(
                    of: ProfitFormula.pointProfit(revenue: last.revenue, threshold: e.threshold, coefficient: e.coefficient),
                    percent: point.sharePercent
                )
                row(L.lastMonthRow, detail: nil, value: Money.signedEurCents(lastShare), color: Money.color(lastShare, scale: scale))
                    .help(L.compareWithPayout)
            }
        }
    }

    /// Строка расчёта: слева подпись и из чего сложилось, справа — сумма (все суммы в одной колонке).
    private func row(_ title: String, detail: String?, value: String, color: Color,
                     outlook: ProfitForecast.Outlook = .profit) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if large {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(textFont)
                    if let detail { Text(detail).font(smallFont.monospacedDigit()).foregroundStyle(.secondary) }
                }
            } else {
                // Не помещается (узкая карточка, длинные суммы) — чуть мельче, без переноса.
                let text = Text(title + (detail.map { ": " + $0 } ?? ""))
                ViewThatFits(in: .horizontal) {
                    text.fixedSize()
                    text.lineLimit(1).minimumScaleFactor(0.7)
                }
                .font(smallFont.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                ForecastLossIcon(outlook: outlook)
                Text(value)
            }
                .font((large ? textFont : smallFont).weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    /// Таблица периодов на всю ширину карточки: колонки чисел делят место поровну.
    private func periods(_ s: PointSnapshot) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: large ? 8 : 10, verticalSpacing: large ? 7 : 1) {
            GridRow {
                Text("").gridColumnAlignment(.leading)
                cell(L.revenueColumn)
                cell(L.cupsColumn)
                cell(L.averageColumn)
            }
            .foregroundStyle(.secondary)
            ForEach(SalesPeriod.allCases, id: \.self) { period in
                let p = s.periods[period]
                GridRow {
                    Text(period.title).lineLimit(1).fixedSize()
                    cell(p.map { Money.eur($0.revenue) } ?? "—")
                    cell(p.map { Money.integer($0.cups) } ?? "—")
                    cell(p.flatMap { $0.cups > 0 ? Money.eurCents($0.revenue / Double($0.cups)) : nil } ?? "—")
                }
                .fontWeight(period == .thisMonth ? .semibold : .regular)
            }
        }
        .font(textFont.monospacedDigit())
    }

    private func cell(_ text: String) -> some View {
        Text(text)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder
    private func machines(_ m: MachineStatus) -> some View {
        let online = Money.integer(m.connected)
            + (m.total > 0 ? " · " + Money.percent((Double(m.connected) / Double(m.total) * 100).rounded()) : "")
        let short: Color = m.silent1to24 > 0 ? .orange : .secondary
        let long: Color = m.silentOver24 > 0 ? .red : .secondary
        if large {
            // На iPhone нет подсказок под мышкой — значки подписаны.
            VStack(spacing: 7) {
                machineRow(L.machinesTotal, "cup.and.saucer", Money.integer(m.total), .primary)
                machineRow(L.machinesOnline, "wifi", online, Palette.positiveText)
                machineRow(L.machinesSilentShort, "wifi.exclamationmark", Money.integer(m.silent1to24), short)
                machineRow(L.machinesSilentLong, "wifi.slash", Money.integer(m.silentOver24), long)
            }
            .font(textFont.monospacedDigit())
        } else {
            HStack(spacing: 10) {
                Label(Money.integer(m.total), systemImage: "cup.and.saucer").help(L.machinesTotal)
                Label(online, systemImage: "wifi").foregroundStyle(Palette.positiveText).help(L.machinesOnline)
                Label(Money.integer(m.silent1to24), systemImage: "wifi.exclamationmark")
                    .foregroundStyle(short).help(L.machinesSilentShort)
                Label(Money.integer(m.silentOver24), systemImage: "wifi.slash")
                    .foregroundStyle(long).help(L.machinesSilentLong)
            }
            .font(textFont.monospacedDigit())
        }
    }

    private func machineRow(_ title: String, _ icon: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 24)
            Text(title)
            Spacer(minLength: 8)
            Text(value).fontWeight(.semibold).foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }
}
