import BBTrackerCore
import BBTrackerUI
import SwiftUI

/// Экран аналитики: история по дням и месяцам, графики (`AnalyticsView` в `BBTrackerUI`).
struct AnalyticsScreen: View {
    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @EnvironmentObject private var history: HistoryStore
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    var body: some View {
        ScrollView {
            AnalyticsView(history: history, points: store.points, now: dashboard.now,
                          preset: dashboard.configuration.analyticsPreset ?? .thisMonth)
                .padding(16)
        }
        .navigationTitle(L.Analytics.title)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("analyticsScreen")
    }
}
