import Foundation
import ServiceManagement

/// Автозапуск при входе в систему через SMAppService (macOS 13+).
/// Включается один раз при первом запуске; дальше — переключатель в настройках.
@MainActor
final class LaunchAtLogin: ObservableObject {
    @Published private(set) var isEnabled = false
    /// macOS ждёт подтверждения в «Системные настройки → Основные → Объекты входа».
    @Published private(set) var needsApproval = false
    @Published private(set) var lastError: String?

    private static let initializedKey = "launchAtLogin.initialized"

    init() {
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled
        needsApproval = status == .requiresApproval
    }

    func set(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }

    /// При самом первом запуске включаем автозапуск; если пользователь потом выключит — не трогаем.
    func enableOnFirstLaunch(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: Self.initializedKey) else { return }
        defaults.set(true, forKey: Self.initializedKey)
        if !isEnabled { set(true) }
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
