#if os(macOS)
import AppKit
import BBTrackerCore

/// Пока Mac спит или выключен экран, автообновление на паузе: не ходим в сеть впустую.
/// После пробуждения данные обновляются, если устарели.
@MainActor
final class SleepObserver {
    private var tokens: [NSObjectProtocol] = []

    init(dashboard: Dashboard) {
        let center = NSWorkspace.shared.notificationCenter
        let pause: [Notification.Name] = [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification]
        let resume: [Notification.Name] = [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification]
        for name in pause {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak dashboard] _ in
                MainActor.assumeIsolated { dashboard?.pause() }
            })
        }
        for name in resume {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak dashboard] _ in
                MainActor.assumeIsolated { dashboard?.resume() }
            })
        }
    }
}
#endif
