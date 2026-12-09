import BackgroundTasks
import BBTrackerCore
import Foundation

/// Фоновое обновление: iOS иногда будит приложение (обычно раз в 15–60 минут), оно обновляет данные
/// MoMa, сохраняет сводку для виджета и просит разбудить снова. Обновление автоматическое:
/// точки с отказом во входе не трогаются.
@MainActor
enum BackgroundRefresher {
    static var dashboard: Dashboard?
    static var widgetBridge: WidgetBridge?

    /// Попросить iOS разбудить приложение не раньше чем через 15 минут.
    static func schedule() {
        guard dashboard != nil else { return }
        let request = BGAppRefreshTaskRequest(identifier: BackgroundRefresh.taskIdentifier)
        request.earliestBeginDate = BackgroundRefresh.earliestBeginDate()
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Вызывает iOS в фоне (`.backgroundTask(.appRefresh)`).
    static func run() async {
        schedule()
        guard let dashboard else { return }
        await dashboard.refreshAndWait()
        widgetBridge?.saveNow()
    }
}
