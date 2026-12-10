import BBTrackerCore
import Foundation

/// Виджет сам обновляет данные: берёт точки (`WidgetSettings`), пароли и отказы во входе
/// из общих записей Keychain, входит в MoMa и сохраняет новую сводку. Пароли не покидают Keychain
/// и устройство, как и в приложении. Если обновить не вышло — показывает прошлую сводку.
@MainActor
enum WidgetUpdater {
    static func update() async -> SharedSummary? {
        guard let group = SharedKeychain.group else { return nil }
        let summaries = SharedSummaryStore.keychain(accessGroup: group)
        let saved = summaries.load()
        let fresh = await WidgetRefresh.refresh(
            settings: WidgetSettings.keychain(accessGroup: group).load(),
            saved: saved,
            makeStore: { settings in
                PointStore.mirror(
                    settings,
                    defaults: UserDefaults(suiteName: "com.turretlabs.bbtracker.widget.mirror") ?? .standard,
                    passwordStorage: .keychain(accessGroup: group),
                    rejections: .shared(SharedKeychain.rejections(accessGroup: group))
                )
            },
            configuration: Dashboard.Configuration(session: WidgetRefresh.makeSession(), autoRefresh: false)
        )
        guard let fresh else { return saved }
        summaries.save(fresh)
        return fresh
    }
}

/// Язык виджета — как в приложении (`WidgetSettings.language`, пишет `WidgetBridge`); без записи — язык системы.
/// Задаётся перед каждой отрисовкой: приложение могло сменить язык, пока расширение работало.
enum WidgetLanguage {
    static func apply() {
        let saved = SharedKeychain.group.flatMap { WidgetSettings.keychain(accessGroup: $0).load()?.language }
        Localization.select(saved ?? AppLanguage.system())
    }
}
