#if os(macOS)
import BBTrackerCore
import BBTrackerUI
import SwiftUI

/// Полноценное окно с расширенной информацией по точкам.
/// Компактное: при ширине окна по умолчанию три точки помещаются в ряд.
struct MainWindowView: View {
    static let windowID = "main"
    static let defaultSize = CGSize(width: 1040, height: 600)

    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @Environment(\.openWindow) private var openWindow
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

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
                } label: { Label(L.refresh, systemImage: "arrow.clockwise") }
                    .disabled(dashboard.isRefreshing)
            }
            ToolbarItem {
                Button {
                    WindowPresenter.present(AnalyticsWindowView.windowID, using: openWindow)
                } label: { Label(L.Analytics.title, systemImage: "chart.bar.xaxis") }
            }
            ToolbarItem {
                Button {
                    WindowPresenter.present(SettingsView.windowID, using: openWindow)
                } label: { Label(L.settings, systemImage: "gearshape") }
            }
        }
        .tracksDockVisibility()
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            summary
            if store.points.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.noPointsYet)
                    Button(L.addPointEllipsis) { WindowPresenter.present(SettingsView.windowID, using: openWindow) }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 12) {
                    ForEach(store.points) { point in
                        PointDetailView(
                            point: point,
                            state: dashboard.states[point.id],
                            snapshot: dashboard.lastSnapshots[point.id],
                            auth: dashboard.authStatus(for: point),
                            forecast: dashboard.forecast(for: point)
                        )
                    }
                }
            }
            footnote
        }
        .padding(16)
    }

    /// Широко — заголовок слева, показатели и итог справа; узкое окно — всё столбиком.
    private var summary: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 28) {
                heading
                Spacer(minLength: 0)
                stats
                total
            }
            VStack(alignment: .leading, spacing: 8) {
                heading
                total
                stats
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProfitTitleView(font: .title3.bold())
            Group {
                if dashboard.isRefreshing {
                    Text(L.refreshing)
                } else if let last = dashboard.lastRefresh {
                    Text(L.allPointsUpdated(last.formatted(date: .omitted, time: .shortened)))
                } else {
                    Text(L.allPoints)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var stats: some View {
        SummaryStats(todayGain: dashboard.totalTodayGain, forecast: dashboard.totalForecast, scale: dashboard.totalScale)
    }

    private var total: some View {
        Text(dashboard.totalShare.map(Money.eurCentsPlain) ?? "—")
            .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(Money.color(dashboard.totalShare ?? 0, scale: dashboard.totalScale))
            .lineLimit(1)
            .fixedSize()
    }

    private var footnote: some View {
        let rates = dashboard.ratesNote.map { " \($0)." } ?? ""
        return Text(L.formulaFootnote + L.settingsFootnote + rates + L.cupsFootnote)
            .font(.caption2)
            .foregroundStyle(.secondary)
    }
}
#endif
