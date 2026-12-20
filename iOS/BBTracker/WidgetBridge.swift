import BBTrackerCore
import Combine
import Foundation
import WidgetKit

/// Передаёт данные виджету: после каждого изменения (обновление, правка точек, язык)
/// сохраняет в общие с виджетом записи Keychain `WidgetSettings` (чтобы виджет сам обновлял данные)
/// и `SharedSummary`, и просит iOS перерисовать виджет.
/// Пока первое обновление не прошло, сводку не пишет — чтобы не затереть прошлую пустой.
@MainActor
final class WidgetBridge {
    private var cancellable: AnyCancellable?
    private var lastSaved: SharedSummary?
    private var lastSettings: WidgetSettings?
    private weak var dashboard: Dashboard?
    private weak var language: LanguageSettings?
    private let store: SharedSummaryStore?
    private let settings: SharedValue<WidgetSettings>?

    init(dashboard: Dashboard, language: LanguageSettings, accessGroup: String? = SharedKeychain.group) {
        self.dashboard = dashboard
        self.language = language
        self.store = accessGroup.map { SharedSummaryStore.keychain(accessGroup: $0) }
        self.settings = accessGroup.map { WidgetSettings.keychain(accessGroup: $0) }
        guard store != nil else { return }
        cancellable = dashboard.objectWillChange
            .merge(with: dashboard.store.objectWillChange, language.objectWillChange)
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.saveNow() }
    }

    /// Сохранить сводку сейчас (после фонового обновления ждать задержку некогда).
    func saveNow() {
        guard let dashboard else { return }
        let current = WidgetSettings(store: dashboard.store, baseURL: dashboard.configuration.baseURL,
                                     language: language?.language, forecastModels: dashboard.forecastModels)
        if current != lastSettings, let settings {
            // Сменился язык — перерисовать виджет, даже если сводка та же.
            let languageChanged = lastSettings != nil && lastSettings?.language != current.language
            lastSettings = current
            settings.save(current)
            if languageChanged { WidgetCenter.shared.reloadAllTimelines() }
        }
        guard let store, dashboard.lastRefresh != nil, !dashboard.isRefreshing else { return }
        let summary = SharedSummary(dashboard: dashboard)
        guard summary != lastSaved else { return }
        lastSaved = summary
        store.save(summary)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
