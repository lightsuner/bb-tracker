#if os(macOS)
import BBTrackerCore
import BBTrackerUI
import SwiftUI

/// Окно аналитики: история по дням и месяцам, графики (`AnalyticsView` в `BBTrackerUI`).
struct AnalyticsWindowView: View {
    static let windowID = "analytics"
    static let defaultSize = CGSize(width: 900, height: 820)

    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @EnvironmentObject private var history: HistoryStore
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    var body: some View {
        Group {
            if SnapshotExporter.isActive {
                // ImageRenderer не рисует ScrollView.
                content.frame(width: Self.defaultSize.width)
            } else {
                ScrollView { content }
            }
        }
        .frame(minWidth: 560, minHeight: 400)
        .tracksDockVisibility()
    }

    private var content: some View {
        AnalyticsView(history: history, points: store.points, now: dashboard.now,
                      preset: dashboard.configuration.analyticsPreset ?? .thisMonth, wide: true)
            .padding(16)
    }
}
#endif
