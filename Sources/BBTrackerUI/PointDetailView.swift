import BBTrackerCore
import SwiftUI

/// Подробности точки: доля, полоса порога, периоды, автоматы. Окно приложения на Mac, экран точки на iPhone.
public struct PointDetailView: View {
    let point: CoffeePoint
    let state: PointState?
    let snapshot: PointSnapshot?
    let auth: AuthStatus
    /// Прогноз на конец месяца: светлая часть полосы и строка под формулой.
    let forecast: ProfitForecast?
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    public init(point: CoffeePoint, state: PointState?, snapshot: PointSnapshot?, auth: AuthStatus, forecast: ProfitForecast? = nil) {
        self.point = point
        self.state = state
        self.snapshot = snapshot
        self.auth = auth
        self.forecast = forecast
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                AuthDot(status: auth)
                Text(point.name).font(.headline)
                if case .loading? = state { ProgressView().controlSize(.mini) }
                Spacer()
                if let s = snapshot {
                    Text(Money.signedEurCents(s.estimate.share))
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Money.color(s.estimate.share, scale: .point(point)))
                }
            }

            if let s = snapshot {
                profit(s)
                periods(s)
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
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }

    private func profit(_ s: PointSnapshot) -> some View {
        let e = s.estimate
        return VStack(alignment: .leading, spacing: 3) {
            ThresholdBar(revenue: e.revenue, threshold: e.threshold, height: 6, forecastRevenue: forecast?.revenue)
            HStack {
                Text("\(Money.eur(e.revenue)) / \(Money.eur(e.threshold))")
                Spacer()
                Text(e.isAboveThreshold
                     ? L.aboveThreshold(Money.eur(e.revenue - e.threshold))
                     : L.toThreshold(Money.eur(e.threshold - e.revenue)))
                    .foregroundStyle(e.isAboveThreshold ? Palette.positiveText : Palette.negativeText)
            }
            .font(.caption.monospacedDigit())
            Text(L.pointProfitLine(Money.signedEurCents(e.pointProfit), Money.percent(point.sharePercent), Money.signedEurCents(e.share)))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .help("(\(Money.eur(e.revenue)) − \(Money.eur(e.threshold))) × \(Money.coefficient(e.coefficient))")
            if let gain = s.todayGain, let today = s.today {
                Text(L.todayGainLine(Money.signedEurCents(gain.share), Money.eur(today.revenue),
                                     Money.coefficient(e.coefficient), Money.percent(point.sharePercent)))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help(L.todayGainHelp)
            }
            if let forecast {
                Text("\(L.forecastForMonth) \(L.approximately(Money.signedEur(forecast.share))), "
                     + L.forecastRange(Money.signedEur(forecast.low), Money.signedEur(forecast.high)))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help(L.forecastHelp)
            }
            if let last = s.periods[.lastMonth] {
                let lastShare = ProfitFormula.share(
                    of: ProfitFormula.pointProfit(revenue: last.revenue, threshold: e.threshold, coefficient: e.coefficient),
                    percent: point.sharePercent
                )
                Text(L.lastMonthByFormula(Money.signedEurCents(lastShare)))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help(L.compareWithPayout)
            }
        }
    }

    private func periods(_ s: PointSnapshot) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 1) {
            GridRow {
                Text("").gridColumnAlignment(.leading)
                Text(L.revenueColumn)
                Text(L.cupsColumn)
                Text(L.averageColumn)
            }
            .foregroundStyle(.secondary)
            ForEach(SalesPeriod.allCases, id: \.self) { period in
                GridRow {
                    Text(period.title)
                    if let p = s.periods[period] {
                        Text(Money.eur(p.revenue))
                        Text(Money.integer(p.cups))
                        Text(p.cups > 0 ? Money.eurCents(p.revenue / Double(p.cups)) : "—")
                    } else {
                        Text("—"); Text("—"); Text("—")
                    }
                }
                .fontWeight(period == .thisMonth ? .semibold : .regular)
            }
        }
        .font(.caption.monospacedDigit())
    }

    private func machines(_ m: MachineStatus) -> some View {
        func pct(_ value: Int) -> String {
            m.total > 0 ? " · " + Money.percent((Double(value) / Double(m.total) * 100).rounded()) : ""
        }
        return HStack(spacing: 10) {
            Label(Money.integer(m.total), systemImage: "cup.and.saucer").help(L.machinesTotal)
            Label("\(Money.integer(m.connected))\(pct(m.connected))", systemImage: "wifi").foregroundStyle(Palette.positiveText)
                .help(L.machinesOnline)
            Label(Money.integer(m.silent1to24), systemImage: "wifi.exclamationmark")
                .foregroundStyle(m.silent1to24 > 0 ? .orange : .secondary).help(L.machinesSilentShort)
            Label(Money.integer(m.silentOver24), systemImage: "wifi.slash")
                .foregroundStyle(m.silentOver24 > 0 ? .red : .secondary).help(L.machinesSilentLong)
        }
        .font(.caption.monospacedDigit())
    }
}
