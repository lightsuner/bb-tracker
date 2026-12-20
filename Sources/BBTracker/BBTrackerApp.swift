#if os(macOS)
import AppKit
import BBTrackerCore
import BBTrackerUI
import SwiftUI

@main
struct BBTrackerApp: App {
    @MainActor private static var sleepObserver: SleepObserver?
    @StateObject private var store: PointStore
    @StateObject private var dashboard: Dashboard
    @StateObject private var history: HistoryStore
    @StateObject private var launchAtLogin = LaunchAtLogin()
    @StateObject private var language: LanguageSettings

    init() {
        // Не восстанавливать окно настроек при следующем запуске.
        UserDefaults.standard.register(defaults: ["NSQuitAlwaysKeepsWindows": false])
        let env = ProcessInfo.processInfo.environment
        let isMock = env["BBTRACKER_MOCK"] == "1"
        // Проверка на локальном тестовом сервере: тестовые точки, настоящий клиент MoMa, без Keychain.
        // Только адрес на этом компьютере: чужой сервер так не подставить.
        let fakeServer = Dashboard.Configuration.testServerURL(env) != nil
        // Тестовые режимы живут в отдельных настройках и не трогают ваши точки.
        let configuration = Dashboard.Configuration.fromEnvironment()
        // Язык — до первого текста (и до имён тестовых точек). В тестовых режимах выбор — в их отдельных настройках.
        let language = LanguageSettings(defaults: isMock || fakeServer ? PointStore.demoDefaults : .standard,
                                        forced: configuration.language)
        _language = StateObject(wrappedValue: language)
        let store = isMock || fakeServer ? PointStore.demo(withPasswords: fakeServer) : PointStore()
        let history = HistoryStore.forLaunch(store: store, isMock: isMock, testServer: fakeServer, configuration: configuration)
        let dashboard = Dashboard(store: store, isMock: isMock, configuration: configuration, history: history)
        _history = StateObject(wrappedValue: history)
        _store = StateObject(wrappedValue: store)
        _dashboard = StateObject(wrappedValue: dashboard)
        Self.sleepObserver = SleepObserver(dashboard: dashboard)
        // Картинка — только в тестовых режимах: настоящие суммы в файл не пишем.
        if let path = env["BBTRACKER_SNAPSHOT"], isMock || fakeServer {
            SnapshotExporter.export(store: store, dashboard: dashboard, history: history, to: path)
        }
    }

    /// Обычный запуск (не тестовый режим и не рендер в картинку).
    private static var isRegularRun: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["BBTRACKER_MOCK"] != "1" && Dashboard.Configuration.testServerURL(env) == nil
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environmentObject(store)
                .environmentObject(dashboard)
                .appLanguage(language)
        } label: {
            MenuBarLabel(dashboard: dashboard)
                .task {
                    if Self.isRegularRun { launchAtLogin.syncOnLaunch() }
                }
        }
        .menuBarExtraStyle(.window)

        Window(L.appName, id: MainWindowView.windowID) {
            MainWindowView()
                .environmentObject(store)
                .environmentObject(dashboard)
                .appLanguage(language)
        }
        .defaultSize(MainWindowView.defaultSize)

        Window(Text(L.Analytics.title), id: AnalyticsWindowView.windowID) {
            AnalyticsWindowView()
                .environmentObject(store)
                .environmentObject(dashboard)
                .environmentObject(history)
                .appLanguage(language)
        }
        .defaultSize(AnalyticsWindowView.defaultSize)

        Window(Text(L.settingsWindowTitle), id: SettingsView.windowID) {
            SettingsView()
                .environmentObject(store)
                .environmentObject(dashboard)
                .environmentObject(launchAtLogin)
                .appLanguage(language)
        }
        .windowResizability(.contentSize)
    }
}

/// Иконка и ваша доля за месяц на текущий момент в строке меню.
/// Сумма окрашена по шкале итога (`MoneyScale`): тёплые цвета в минусе, холодные в плюсе.
struct MenuBarLabel: View {
    @ObservedObject var dashboard: Dashboard
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // Строка меню рисует подпись одним цветом и берёт из неё только одну картинку и текст.
        // Чтобы сумма была цветной, иконка и сумма рисуются в одну картинку, которая не считается шаблоном.
        Group {
            if let total = dashboard.totalShare,
               let image = MenuBarAmount.image(total, scale: dashboard.totalScale,
                                               inProfit: dashboard.pointsInProfit, dark: colorScheme == .dark) {
                Image(nsImage: image)
            } else {
                Image(systemName: "cup.and.saucer.fill")
            }
        }
        .task {
            // Для проверки: BBTRACKER_OPEN_WINDOW=main|settings открывает окно при запуске.
            if let id = ProcessInfo.processInfo.environment["BBTRACKER_OPEN_WINDOW"] {
                try? await Task.sleep(nanoseconds: 500_000_000)
                WindowPresenter.present(id, using: openWindow)
            }
        }
    }
}

@MainActor
enum MenuBarAmount {
    private static var cache: (key: String, image: NSImage)?

    /// `inProfit` — дробь «в плюсе / с данными» после суммы, если одни точки в плюсе, а другие нет.
    static func image(_ total: Double, scale: MoneyScale, inProfit: PointsInProfit?, dark: Bool) -> NSImage? {
        // В строке меню — целые евро, округление вниз.
        let text = Money.eurFloor(total)
        let level = scale.level(total)
        let key = "\(text)|\(level)|\(inProfit.map { "\($0.inProfit)/\($0.total)" } ?? "")|\(dark)"
        if let cache, cache.key == key { return cache.image }

        // Цвет — ступень шкалы итога (13 уровней «тёплый → холодный»), набор — по теме строки меню.
        let color = (dark ? Palette.moneyLevelsDark : Palette.moneyLevelsLight)[level]
        let iconColor = dark ? Color.white : Color.black.opacity(0.85)
        let renderer = ImageRenderer(content:
            HStack(spacing: 4) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(iconColor)
                Text(text)
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(color)
                if let inProfit {
                    PointsInProfitBadge(inProfit, positive: dark ? Palette.positiveFill : Palette.positiveText,
                                        muted: dark ? Color.white.opacity(0.6) : Color.black.opacity(0.5))
                }
            }
            .fixedSize()
            .padding(.vertical, 1)
        )
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let image = renderer.nsImage else { return nil }
        image.isTemplate = false
        cache = (key, image)
        return image
    }
}

#endif
