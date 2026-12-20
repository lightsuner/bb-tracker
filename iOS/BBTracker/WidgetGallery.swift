import BBTrackerCore
import BBTrackerUI
import SwiftUI

/// Виджеты на фоне «домашнего экрана» — только для снимков в тестовом режиме
/// (`BBTRACKER_MOCK=1 BBTRACKER_SNAPSHOT_VIEW=widgets`, см. scripts/screenshots.sh).
/// Рисует тот же `SummaryWidgetView`, что и настоящий виджет, со сводкой из тестовых данных.
struct WidgetGalleryView: View {
    @EnvironmentObject private var dashboard: Dashboard
    @Environment(\.appLanguage) private var language
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(colors: wallpaper, startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            if dashboard.lastRefresh != nil {
                let summary = SharedSummary(dashboard: dashboard)
                VStack(spacing: 22) {
                    HStack(spacing: 22) {
                        widget(summary, size: .small, width: 170)
                        // Экран блокировки: кольцо одним цветом на тёмном фоне.
                        SummaryWidgetView(summary: summary, size: .circular)
                            .frame(width: 76, height: 76)
                            .foregroundStyle(.white)
                            .frame(width: 170, height: 170)
                            .background(Color(red: 0.17, green: 0.20, blue: 0.25), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .environment(\.colorScheme, .dark)
                    }
                    widget(summary, size: .medium, width: 362)
                }
                .padding(.top, 30)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private var wallpaper: [Color] {
        colorScheme == .dark
            ? [Color(red: 0.16, green: 0.12, blue: 0.10), Color(red: 0.07, green: 0.09, blue: 0.14)]
            : [Color(red: 0.96, green: 0.86, blue: 0.74), Color(red: 0.76, green: 0.84, blue: 0.93)]
    }

    private func widget(_ summary: SharedSummary, size: SummaryWidgetView.Size, width: CGFloat) -> some View {
        SummaryWidgetView(summary: summary, size: size)
            .padding(16)
            .frame(width: width, height: 170)
            .background(.background, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}
