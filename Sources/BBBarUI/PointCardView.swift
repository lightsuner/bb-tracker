import BBBarCore
import SwiftUI

/// Компактная карточка точки: панель строки меню на Mac, список точек на iPhone.
public struct PointCardView: View {
    let point: CoffeePoint
    let state: PointState?
    /// Последний удачный снимок: показываем его, даже если текущее обновление упало.
    let snapshot: PointSnapshot?

    public init(point: CoffeePoint, state: PointState?, snapshot: PointSnapshot?) {
        self.point = point
        self.state = state
        self.snapshot = snapshot
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            if let s = snapshot {
                ThresholdBar(revenue: s.estimate.revenue, threshold: s.estimate.threshold, height: 4)
                HStack(spacing: 6) {
                    Text("\(Money.eur(s.estimate.revenue)) / \(Money.eur(s.estimate.threshold))")
                    Spacer()
                    Text("сегодня \(Money.eur(s.today?.revenue ?? 0)) · \(Money.integer(s.today?.cups ?? 0)) ☕")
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
            Text(point.name).font(.subheadline.weight(.semibold))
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
                    .help("Ваши \(Money.percent(point.sharePercent)) от прибыли точки за месяц")
            }
        }
    }

    /// Молчащие автоматы — только если есть.
    @ViewBuilder
    private func machinesBadge(_ m: MachineStatus) -> some View {
        let silent = m.silent1to24 + m.silentOver24
        if silent > 0 {
            Label("\(silent)", systemImage: "wifi.slash")
                .foregroundStyle(m.silentOver24 > 0 ? .red : .orange)
                .help("Молчат: 1–24 ч — \(m.silent1to24), больше 24 ч — \(m.silentOver24)")
        }
    }
}
