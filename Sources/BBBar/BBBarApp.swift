import AppKit
import SwiftUI

@main
struct BBBarApp: App {
    @StateObject private var store: PointStore
    @StateObject private var dashboard: Dashboard
    @StateObject private var launchAtLogin = LaunchAtLogin()

    init() {
        // Не восстанавливать окно настроек при следующем запуске.
        UserDefaults.standard.register(defaults: ["NSQuitAlwaysKeepsWindows": false])
        let env = ProcessInfo.processInfo.environment
        let isMock = env["BBBAR_MOCK"] == "1"
        // Тестовый режим живёт в отдельных настройках и не трогает ваши точки.
        let store = isMock ? PointStore.demo() : PointStore()
        let dashboard = Dashboard(store: store, isMock: isMock)
        _store = StateObject(wrappedValue: store)
        _dashboard = StateObject(wrappedValue: dashboard)
        if let path = env["BBBAR_SNAPSHOT"] {
            SnapshotExporter.export(store: store, dashboard: dashboard, to: path)
        }
    }

    /// Обычный запуск (не тестовый режим и не рендер в картинку).
    private static var isRegularRun: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["BBBAR_MOCK"] != "1" && env["BBBAR_SNAPSHOT"] == nil
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environmentObject(store)
                .environmentObject(dashboard)
        } label: {
            MenuBarLabel(dashboard: dashboard)
                .task {
                    if Self.isRegularRun { launchAtLogin.enableOnFirstLaunch() }
                }
        }
        .menuBarExtraStyle(.window)

        Window("BBBar", id: MainWindowView.windowID) {
            MainWindowView()
                .environmentObject(store)
                .environmentObject(dashboard)
        }
        .defaultSize(MainWindowView.defaultSize)

        Window("Настройки BBBar", id: SettingsView.windowID) {
            SettingsView()
                .environmentObject(store)
                .environmentObject(dashboard)
                .environmentObject(launchAtLogin)
        }
        .windowResizability(.contentSize)
    }
}

/// Иконка и ваша доля за месяц на текущий момент в строке меню.
struct MenuBarLabel: View {
    @ObservedObject var dashboard: Dashboard
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "cup.and.saucer.fill")
            if let total = dashboard.totalShare {
                Text(Money.eur(total))
            }
        }
        .task {
            // Для проверки: BBBAR_OPEN_WINDOW=main|settings открывает окно при запуске.
            if let id = ProcessInfo.processInfo.environment["BBBAR_OPEN_WINDOW"] {
                try? await Task.sleep(nanoseconds: 500_000_000)
                WindowPresenter.present(id, using: openWindow)
            }
        }
    }
}
