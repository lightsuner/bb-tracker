import BBBarCore
import Combine
import Foundation
import WidgetKit

/// Передаёт данные виджету: после каждого изменения (обновление, правка точек, коэффициент)
/// сохраняет `SharedSummary` в общую с виджетом запись Keychain и просит iOS перерисовать виджет.
/// Пока первое обновление не прошло, ничего не пишет — чтобы не затереть прошлую сводку пустой.
@MainActor
final class WidgetBridge {
    private var cancellable: AnyCancellable?
    private var lastSaved: SharedSummary?

    init(dashboard: Dashboard, store: SharedSummaryStore? = SharedSummaryStore.shared()) {
        guard let store else { return }
        cancellable = dashboard.objectWillChange
            .merge(with: dashboard.store.objectWillChange)
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self, weak dashboard] _ in
                guard let self, let dashboard, dashboard.lastRefresh != nil, !dashboard.isRefreshing else { return }
                let summary = SharedSummary(dashboard: dashboard)
                guard summary != self.lastSaved else { return }
                self.lastSaved = summary
                store.save(summary)
                WidgetCenter.shared.reloadAllTimelines()
            }
    }
}
