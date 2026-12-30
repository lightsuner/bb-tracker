#if os(iOS)
import SwiftUI
import UIKit

/// Касания графика на iPhone: палец ведут по графику — подсказка сразу идёт за ним.
///
/// - Ведение вбок начинается сразу; короткое удержание — сразу подсказка под пальцем, дальше можно вести куда угодно.
/// - Движение вверх или вниз остаётся прокруткой экрана: ведение на нём не начинается.
/// - Нажатие, как раньше, закрепляет подсказку.
///
/// Распознаватели UIKit, а не `DragGesture`: тот в `ScrollView` забирает и вертикальное движение,
/// и экран не прокручивается, если палец попал на график.
struct ChartScrubber: UIViewRepresentable {
    enum Event {
        case scrub(CGPoint)
        case scrubEnded
        case tap(CGPoint)
    }

    let onEvent: (Event) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onEvent: onEvent) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.accessibilityIdentifier = "chartScrubber"
        let coordinator = context.coordinator

        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.scrub))
        pan.maximumNumberOfTouches = 1
        pan.delegate = coordinator
        let hold = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.scrub))
        hold.minimumPressDuration = 0.2
        hold.delegate = coordinator
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tap))
        [pan, hold, tap].forEach(view.addGestureRecognizer)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onEvent = onEvent
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onEvent: (Event) -> Void

        init(onEvent: @escaping (Event) -> Void) { self.onEvent = onEvent }

        @objc func scrub(_ recognizer: UIGestureRecognizer) {
            switch recognizer.state {
            case .began, .changed: onEvent(.scrub(recognizer.location(in: recognizer.view)))
            case .ended, .cancelled, .failed: onEvent(.scrubEnded)
            default: break
            }
        }

        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            onEvent(.tap(recognizer.location(in: recognizer.view)))
        }

        /// Ведение — только если палец пошёл вбок; иначе жест отказывается, и экран прокручивается.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let move = pan.translation(in: pan.view)
            return abs(move.x) > abs(move.y)
        }

        /// Прокрутка и «назад» смахиванием по экрану ждут, пока ведение не откажется.
        /// Смахивание от самого края экрана («назад») не ждёт и работает как обычно.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            recognizer is UIPanGestureRecognizer && other is UIPanGestureRecognizer
                && !(other is UIScreenEdgePanGestureRecognizer) && other.view !== recognizer.view
        }
    }
}
#endif
