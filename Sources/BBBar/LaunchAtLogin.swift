#if os(macOS)
import Foundation
import ServiceManagement
import BBBarCore

/// Автозапуск при входе в систему через SMAppService (macOS 13+).
/// Включается один раз при первом запуске; дальше — переключатель в настройках.
@MainActor
final class LaunchAtLogin: ObservableObject {
    @Published private(set) var isEnabled = false
    /// macOS ждёт подтверждения в «Системные настройки → Основные → Объекты входа».
    @Published private(set) var needsApproval = false
    @Published private(set) var lastError: UserError?

    private static let initializedKey = "launchAtLogin.initialized"
    /// Где лежало приложение, когда объект входа регистрировали.
    private static let pathKey = "launchAtLogin.bundlePath"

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
                UserDefaults.standard.set(Bundle.main.bundlePath, forKey: Self.pathKey)
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = UserError(
                message: enabled ? "Не удалось включить автозапуск: \(error.localizedDescription)" : "Не удалось выключить автозапуск: \(error.localizedDescription)",
                details: "\((error as NSError).domain) \((error as NSError).code)")
        }
        refresh()
    }

    /// При каждом обычном запуске:
    /// - при самом первом — включаем автозапуск (если пользователь потом выключит — не трогаем);
    /// - если приложение переложили (например, из build/ в /Applications) — перерегистрируем объект входа
    ///   на текущее место, чтобы при входе в систему запускалась именно эта копия.
    func syncOnLaunch(defaults: UserDefaults = .standard) {
        guard defaults.bool(forKey: Self.initializedKey) else {
            defaults.set(true, forKey: Self.initializedKey)
            if !isEnabled { set(true) }
            return
        }
        let current = Bundle.main.bundlePath
        guard isEnabled, defaults.string(forKey: Self.pathKey) != current else { return }
        try? SMAppService.mainApp.unregister()
        set(true)
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
#endif
