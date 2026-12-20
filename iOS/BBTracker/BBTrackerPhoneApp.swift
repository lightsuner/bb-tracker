import BBTrackerCore
import BBTrackerUI
import SwiftUI

@main
struct BBTrackerPhoneApp: App {
    @MainActor private static var widgetBridge: WidgetBridge?
    @StateObject private var store: PointStore
    @StateObject private var dashboard: Dashboard
    @StateObject private var history: HistoryStore
    @StateObject private var language: LanguageSettings
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let env = ProcessInfo.processInfo.environment
        // BBTRACKER_MOCK=1 — тестовые точки без сети и Keychain (UI-тесты, снимки экрана).
        // BBTRACKER_BASE_URL — тестовые точки с паролями в памяти и настоящим клиентом MoMa на другом сервере
        // (тестовый сервер или закрытый порт — проверка ошибок). Ваши точки и Keychain не трогаются.
        let isMock = env["BBTRACKER_MOCK"] == "1"
        let testServer = Dashboard.Configuration.testServerURL(env) != nil
        let configuration = Dashboard.Configuration.fromEnvironment()
        // Язык — до первого текста (и до имён тестовых точек). В тестовых режимах выбор — в их отдельных настройках.
        let language = LanguageSettings(defaults: isMock || testServer ? PointStore.demoDefaults : .standard,
                                        forced: configuration.language)
        _language = StateObject(wrappedValue: language)
        let store = isMock || testServer ? PointStore.demo(withPasswords: testServer) : Self.makeStore()
        _store = StateObject(wrappedValue: store)
        let history = HistoryStore.forLaunch(store: store, isMock: isMock, testServer: testServer, configuration: configuration)
        _history = StateObject(wrappedValue: history)
        let dashboard = Dashboard(store: store, isMock: isMock, configuration: configuration, history: history)
        _dashboard = StateObject(wrappedValue: dashboard)
        // Виджет и фоновое обновление — только с настоящими данными: тестовые режимы их не трогают.
        if !isMock && !testServer {
            let bridge = WidgetBridge(dashboard: dashboard, language: language)
            Self.widgetBridge = bridge
            BackgroundRefresher.dashboard = dashboard
            BackgroundRefresher.widgetBridge = bridge
        }
    }

    /// Настоящие точки. Пароли и отказы во входе — в общей с виджетом группе Keychain:
    /// виджет сам обновляет данные и видит отказ приложения (и наоборот).
    @MainActor private static func makeStore() -> PointStore {
        guard let group = SharedKeychain.group else { return PointStore() }
        return PointStore(passwordStorage: .keychain(accessGroup: group),
                          rejections: .shared(SharedKeychain.rejections(accessGroup: group)))
    }

    /// Экран приложения; в тестовом режиме `BBTRACKER_SNAPSHOT_VIEW=widgets` — виджеты для снимка экрана,
    /// `analytics` — сразу экран аналитики (период — `BBTRACKER_ANALYTICS_PERIOD`).
    @ViewBuilder private var rootView: some View {
        let env = ProcessInfo.processInfo.environment
        if env["BBTRACKER_MOCK"] == "1" && env["BBTRACKER_SNAPSHOT_VIEW"] == "widgets" {
            WidgetGalleryView()
        } else if env["BBTRACKER_MOCK"] == "1" && env["BBTRACKER_SNAPSHOT_VIEW"] == "analytics" {
            NavigationStack { AnalyticsScreen() }
        } else {
            RootView()
        }
    }

    var body: some Scene {
        WindowGroup {
            rootView
                .environmentObject(store)
                .environmentObject(dashboard)
                .environmentObject(history)
                .appLanguage(language)
                // В переключателе приложений и при уходе с экрана суммы закрыты шторкой.
                .overlay {
                    if scenePhase != .active { PrivacyCover() }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            // В фоне не ходим в сеть; вернулись — обновляем, если данные устарели.
            // Это автоматическое обновление: после отказа во входе оно MoMa не трогает.
            switch phase {
            case .active: dashboard.resume()
            case .background:
                dashboard.pause()
                BackgroundRefresher.schedule()
            default: break
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.taskIdentifier)) {
            await BackgroundRefresher.run()
        }
    }
}

/// Шторка поверх данных, пока приложение не на экране (снимок для переключателя приложений).
struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            VStack(spacing: 10) {
                Image(systemName: "cup.and.saucer.fill").font(.system(size: 44))
                Text("BB Tracker").font(.headline)
            }
            .foregroundStyle(.secondary)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
