import BBBarCore
import SwiftUI

/// Полноценное окно с расширенной информацией по точкам.
/// Компактное: при ширине окна по умолчанию три точки помещаются в ряд.
struct MainWindowView: View {
    static let windowID = "main"
    static let defaultSize = CGSize(width: 1040, height: 600)

    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if SnapshotExporter.isActive {
                content.frame(width: Self.defaultSize.width)
            } else {
                ScrollView { content }
            }
        }
        .frame(minWidth: 360, minHeight: 300)
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await dashboard.refresh() }
                } label: { Label("Обновить", systemImage: "arrow.clockwise") }
                    .disabled(dashboard.isRefreshing)
            }
            ToolbarItem {
                Button {
                    WindowPresenter.present(SettingsView.windowID, using: openWindow)
                } label: { Label("Настройки", systemImage: "gearshape") }
            }
        }
        .tracksDockVisibility()
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            summary
            if store.points.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Точек пока нет.")
                    Button("Добавить точку…") { WindowPresenter.present(SettingsView.windowID, using: openWindow) }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 12) {
                    ForEach(store.points) { point in
                        PointDetailView(
                            point: point,
                            state: dashboard.states[point.id],
                            snapshot: dashboard.lastSnapshots[point.id],
                            auth: dashboard.authStatus(for: point)
                        )
                    }
                }
            }
            footnote
        }
        .padding(16)
    }

    private var summary: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Ваша доля за месяц").font(.title3.bold())
            Text("по всем точкам, на сейчас").foregroundStyle(.secondary)
            Spacer()
            if dashboard.isRefreshing {
                Text("Обновляю…").font(.caption).foregroundStyle(.secondary)
            } else if let last = dashboard.lastRefresh {
                Text("обновлено \(last.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
            }
            Text(dashboard.totalShare.map(Money.eurCentsPlain) ?? "—")
                .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(Money.color(dashboard.totalShare ?? 0, scale: dashboard.totalScale))
        }
    }

    private var footnote: some View {
        Text("Прибыль точки = (выручка по картам за месяц − порог) × \(Money.decimal2(store.profitPerEuro)); ваша доля = прибыль × ваш %. Коэффициент — в настройках."
             + (dashboard.ratesNote.map { " \($0)." } ?? "") + " Чашки — число продаж по картам.")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }
}

struct PointDetailView: View {
    let point: CoffeePoint
    let state: PointState?
    let snapshot: PointSnapshot?
    let auth: AuthStatus

    var body: some View {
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
                    Text("\(s.currencies.joined(separator: ", ")) → € по курсу ЕЦБ")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }

            if case .failed(let message) = state {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(4)
                    .textSelection(.enabled)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }

    private func profit(_ s: PointSnapshot) -> some View {
        let e = s.estimate
        return VStack(alignment: .leading, spacing: 3) {
            ThresholdBar(revenue: e.revenue, threshold: e.threshold, height: 6)
            HStack {
                Text("\(Money.eur(e.revenue)) / \(Money.eur(e.threshold))")
                Spacer()
                Text(e.isAboveThreshold
                     ? "порог пройден на \(Money.eur(e.revenue - e.threshold))"
                     : "до порога \(Money.eur(e.threshold - e.revenue))")
                    .foregroundStyle(e.isAboveThreshold ? Palette.positiveText : Palette.negativeText)
            }
            .font(.caption.monospacedDigit())
            Text("прибыль точки \(Money.signedEurCents(e.pointProfit)) × \(Money.percent(point.sharePercent)) = \(Money.signedEurCents(e.share))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .help("(\(Money.eur(e.revenue)) − \(Money.eur(e.threshold))) × \(Money.decimal2(e.coefficient))")
            if let last = s.periods[.lastMonth] {
                let lastShare = ProfitFormula.share(
                    of: ProfitFormula.pointProfit(revenue: last.revenue, threshold: e.threshold, coefficient: e.coefficient),
                    percent: point.sharePercent
                )
                Text("прошлый месяц по формуле: \(Money.signedEurCents(lastShare))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help("Сравните с фактической выплатой за прошлый месяц")
            }
        }
    }

    private func periods(_ s: PointSnapshot) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 1) {
            GridRow {
                Text("").gridColumnAlignment(.leading)
                Text("Выручка")
                Text("Чашек")
                Text("Чек")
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
            Label(Money.integer(m.total), systemImage: "cup.and.saucer").help("Всего автоматов")
            Label("\(Money.integer(m.connected))\(pct(m.connected))", systemImage: "wifi").foregroundStyle(Palette.positiveText)
                .help("На связи за последний час")
            Label(Money.integer(m.silent1to24), systemImage: "wifi.exclamationmark")
                .foregroundStyle(m.silent1to24 > 0 ? .orange : .secondary).help("Молчат 1–24 ч")
            Label(Money.integer(m.silentOver24), systemImage: "wifi.slash")
                .foregroundStyle(m.silentOver24 > 0 ? .red : .secondary).help("Молчат больше 24 ч")
        }
        .font(.caption.monospacedDigit())
    }
}
