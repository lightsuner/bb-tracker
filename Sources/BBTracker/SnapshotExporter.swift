#if os(macOS)
import AppKit
import SwiftUI
import BBTrackerCore

/// Для проверки вёрстки без клика по меню: BBTRACKER_MOCK=1 BBTRACKER_SNAPSHOT=/путь/menu.png
/// Ждёт первое обновление, рисует содержимое меню в PNG и завершает приложение.
@MainActor
enum SnapshotExporter {
    static var isActive: Bool { ProcessInfo.processInfo.environment["BBTRACKER_SNAPSHOT"] != nil }

    static func export(store: PointStore, dashboard: Dashboard, to path: String) {
        Task { @MainActor in
            for _ in 0..<100 where dashboard.lastRefresh == nil {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            // BBTRACKER_SNAPSHOT_VIEW=main — окно приложения, иначе меню.
            let main = ProcessInfo.processInfo.environment["BBTRACKER_SNAPSHOT_VIEW"] == "main"
            let content: AnyView = main ? AnyView(MainWindowView()) : AnyView(MenuContentView())
            let view = content
                .environmentObject(store)
                .environmentObject(dashboard)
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
}
#endif
