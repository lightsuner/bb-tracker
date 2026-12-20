#if os(macOS)
import AppKit
import BBTrackerCore
import BBTrackerUI
import SwiftUI

struct MenuContentView: View {
    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @Environment(\.openWindow) private var openWindow
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    /// Высота списка точек по содержимому: меню растёт вниз, пока хватает экрана.
    @State private var cardsHeight: CGFloat = 0
    /// Панель меню в строке меню: закрываем её, когда открываем окно.
    @State private var panel: NSWindow?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            totals
            Divider()
            if store.points.isEmpty {
                emptyState
            } else if SnapshotExporter.isActive {
                // ImageRenderer не рисует ScrollView.
                cards
            } else {
                ScrollView {
                    cards.background(GeometryReader { proxy in
                        Color.clear.preference(key: CardsHeightKey.self, value: proxy.size.height)
                    })
                }
                .frame(height: min(max(cardsHeight, 60), Self.maxCardsHeight))
                .onPreferenceChange(CardsHeightKey.self) { cardsHeight = $0 }
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 400)
        .reportingWindow { panel = $0 }
    }

    /// Видимая высота экрана минус строка меню, итог, подвал и отступы.
    private static var maxCardsHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return max(screen - 150, 200)
    }

    private var cards: some View {
        VStack(spacing: 6) {
            ForEach(store.points) { point in
                PointCardView(point: point, state: dashboard.states[point.id], snapshot: dashboard.lastSnapshots[point.id],
                              forecast: dashboard.forecast(for: point))
            }
        }
    }

    private var totals: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                ProfitTitleView(font: .headline)
                HStack(spacing: 6) {
                    Text(L.allPointsNow).font(.caption).foregroundStyle(.secondary)
                    if dashboard.isMock {
                        Text(L.testData).font(.caption).padding(.horizontal, 6).background(.orange.opacity(0.25), in: Capsule())
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(dashboard.totalShare.map(Money.eurCentsPlain) ?? "—")
                    .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Money.color(dashboard.totalShare ?? 0, scale: dashboard.totalScale))
                TodayGainLabel(gain: dashboard.totalTodayGain, scale: dashboard.totalScale)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForecastLabel(forecast: dashboard.totalForecast, scale: dashboard.totalScale)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.noPointsYet)
            Button(L.addPointEllipsis) { openSettings() }
        }
        .padding(.vertical, 8)
    }

    private var footer: some View {
        HStack {
            if dashboard.isRefreshing {
                ProgressView().controlSize(.small)
                Text(L.refreshing).font(.caption).foregroundStyle(.secondary)
            } else if let last = dashboard.lastRefresh {
                Text(L.updatedCapitalized(last.formatted(date: .omitted, time: .shortened)))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                WindowPresenter.present(MainWindowView.windowID, using: openWindow, closing: panel)
            } label: { Image(systemName: "macwindow") }
                .help(L.openApp)
            Button {
                WindowPresenter.present(AnalyticsWindowView.windowID, using: openWindow, closing: panel)
            } label: { Image(systemName: "chart.bar.xaxis") }
                .help(L.Analytics.title)
            Button {
                Task { await dashboard.refresh() }
            } label: { Image(systemName: "arrow.clockwise") }
                .help(L.refresh)
                .disabled(dashboard.isRefreshing)
            Button {
                openSettings()
            } label: { Image(systemName: "gearshape") }
                .help(L.settings)
            Button {
                NSApp.terminate(nil)
            } label: { Image(systemName: "power") }
                .help(L.quit)
        }
        .buttonStyle(.borderless)
    }

    private func openSettings() {
        WindowPresenter.present(SettingsView.windowID, using: openWindow, closing: panel)
    }
}

private struct CardsHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
#endif
