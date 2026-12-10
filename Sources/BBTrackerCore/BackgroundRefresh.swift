import Foundation

/// Фоновое обновление на iPhone (`BGAppRefreshTask`): когда просить iOS разбудить приложение.
/// iOS сама решает, когда запустить: обычно не чаще раза в 15–60 минут, реже — если приложением редко пользуются.
public enum BackgroundRefresh {
    /// Должен совпадать с `BGTaskSchedulerPermittedIdentifiers` в `iOS/BBTracker-Info.plist`.
    public static let taskIdentifier = "com.turretlabs.bbtracker.refresh"
    /// Не раньше, чем через столько: чаще iOS всё равно не разбудит, а MoMa лишние входы ни к чему.
    public static let minimumInterval: TimeInterval = 15 * 60

    public static func earliestBeginDate(after now: Date = Date()) -> Date {
        now.addingTimeInterval(minimumInterval)
    }
}
