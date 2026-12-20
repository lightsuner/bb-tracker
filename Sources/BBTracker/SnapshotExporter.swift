#if os(macOS)
import AppKit
import SwiftUI
import BBTrackerCore

/// Для проверки вёрстки без клика по меню: BBTRACKER_MOCK=1 BBTRACKER_SNAPSHOT=/путь/menu.png
/// Ждёт первое обновление, рисует содержимое меню в PNG и завершает приложение.
@MainActor
enum SnapshotExporter {
    static var isActive: Bool { ProcessInfo.processInfo.environment["BBTRACKER_SNAPSHOT"] != nil }

    static func export(store: PointStore, dashboard: Dashboard, history: HistoryStore, to path: String) {
        Task { @MainActor in
            for _ in 0..<100 where dashboard.lastRefresh == nil {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            // BBTRACKER_SNAPSHOT_VIEW=main — окно приложения, analytics — окно аналитики
            // (период — BBTRACKER_ANALYTICS_PERIOD), menubar — подпись в строке меню (тёмная и светлая), иначе меню.
            let content: AnyView
            switch ProcessInfo.processInfo.environment["BBTRACKER_SNAPSHOT_VIEW"] {
            case "main": content = AnyView(MainWindowView())
            case "analytics": content = AnyView(AnalyticsWindowView())
            case "menubar": content = AnyView(menuBarLabels(dashboard))
            default: content = AnyView(MenuContentView())
            }
            let view = content
                .environmentObject(store)
                .environmentObject(dashboard)
                .environmentObject(history)
                .background(Color(nsColor: .windowBackgroundColor))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            if let image = renderer.nsImage,
               let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: path))
            }
            exit(0)
        }
    }

    private static func menuBarLabels(_ dashboard: Dashboard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach([true, false], id: \.self) { dark in
                Group {
                    if let total = dashboard.totalShare,
                       let image = MenuBarAmount.image(total, scale: dashboard.totalScale,
                                                       inProfit: dashboard.pointsInProfit, dark: dark) {
                        Image(nsImage: image)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(dark ? Color(white: 0.17) : Color(white: 0.93))
            }
        }
        .frame(width: 200)
    }
}
#endif
