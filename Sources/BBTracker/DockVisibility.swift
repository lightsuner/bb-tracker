#if os(macOS)
import AppKit
import SwiftUI
import BBTrackerCore

/// Пока открыто окно (приложение или настройки), BBTracker виден в Dock и в Cmd+Tab.
/// Когда все окна закрыты — остаётся только значок в строке меню.
@MainActor
final class DockVisibility {
    static let shared = DockVisibility()
    private var openWindows = 0

    func windowOpened() {
        openWindows += 1
        showInDock()
    }

    func windowClosed() {
        openWindows = max(openWindows - 1, 0)
        guard openWindows == 0 else { return }
        // Даём окну закрыться, затем убираем значок из Dock.
        DispatchQueue.main.async {
            if self.openWindows == 0 { NSApp.setActivationPolicy(.accessory) }
        }
    }

    func showInDock() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
    }
}

/// Открытие окна из меню в строке меню так, как принято в macOS:
/// панель меню закрывается, окно выходит на передний план и получает фокус.
/// Иначе панель (у неё уровень выше обычных окон) закрывает собой открытое окно.
@MainActor
enum WindowPresenter {
    static func present(_ id: String, using openWindow: OpenWindowAction, closing panel: NSWindow? = nil) {
        panel?.orderOut(nil)
        DockVisibility.shared.showInDock()
        openWindow(id: id)
        // Смена политики активации и создание окна занимают один-два цикла: выводим окно чуть позже.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NSApp.activate(ignoringOtherApps: true)
            if let window = window(id) {
                window.makeKeyAndOrderFront(nil)
                window.orderFrontRegardless()
            }
        }
    }

    /// Окна SwiftUI `Window(id:)` получают identifier / autosave name по id сцены.
    static func window(_ id: String) -> NSWindow? {
        NSApp.windows.first { window in
            let identifier = window.identifier?.rawValue ?? ""
            return identifier == id || identifier.hasPrefix(id + "-") || window.frameAutosaveName == id
        }
    }
}

/// Даёт доступ к NSWindow, в котором показан SwiftUI-вид.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = WindowReportingView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class WindowReportingView: NSView {
        var onWindow: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindow?(window)
        }
    }
}

extension View {
    func tracksDockVisibility() -> some View {
        onAppear { DockVisibility.shared.windowOpened() }
            .onDisappear { DockVisibility.shared.windowClosed() }
    }

    /// Сообщает окно, в котором показан вид (для меню — панель строки меню).
    func reportingWindow(_ onWindow: @escaping (NSWindow?) -> Void) -> some View {
        background(WindowAccessor(onWindow: onWindow).frame(width: 0, height: 0))
    }
}
#endif
