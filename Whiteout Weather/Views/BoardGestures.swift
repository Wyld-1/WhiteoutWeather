/* BoardGestures.swift
 * Whiteout Weather
 *
 * Every swipe and pinch on an open resort, decided in one place.
 * Sideways on the board changes the day. Sideways on the bar changes the resort.
 * Up and down on the bar moves the week, and so does pulling the snowbank up. Pulling the page down is the system's own zoom back into the Lodge.
 *
 * UIKit's recognizers, because once one begins it cancels the touch: a swipe is never also a tap.
 */

import SwiftUI

struct BoardGestures: UIViewRepresentable {
    let app: AppState

    func makeUIView(context: Context) -> Installer { Installer(app: app) }
    func updateUIView(_ view: Installer, context: Context) {}

    final class Installer: UIView, UIGestureRecognizerDelegate {
        private enum Move { case day, resort, week }

        private let app: AppState
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
        private var move: Move?
        private var hasStepped = false

        init(app: AppState) {
            self.app = app
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
        }
        required init?(coder: NSCoder) { fatalError() }

        // On the page's own screen, not the window, so a sheet on top keeps its own touches.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            pan.view?.removeGestureRecognizer(pan)
            var r: UIResponder? = self
            while let current = r, !(current is UIViewController) { r = current.next }
            (r as? UIViewController)?.view.addGestureRecognizer(pan)
        }

        // MARK: Who gets the touch

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            app.screen == .board && !app.places.pages.isEmpty
        }

        override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard g === pan, let view = g.view else { return true }
            let v = pan.velocity(in: view), t = pan.translation(in: view)
            let start = pan.location(in: view).y - t.y
            let fromBottom = view.bounds.height - start
            let isOnBar = fromBottom < app.barHeight
            let isSideways = abs(v.x) > abs(v.y)

            if isSideways {
                move = isOnBar ? .resort : app.weekIsOpen ? nil : .day
            } else if app.hasWeek, isOnBar || app.weekIsOpen || (v.y < 0 && fromBottom < app.barHeight + app.driftHeight) {
                // With very large text the week scrolls, and a drag inside it is a scroll.
                let handle = ResortDock.grabberHeight
                let isInWeek = app.weekIsOpen && fromBottom < app.barHeight - handle && fromBottom > app.barHeight - handle - app.weekHeight
                move = app.weekScrolls && isInWeek ? nil : .week
            } else {
                // Down on the page is the system's: it zooms the page back into its row.
                move = nil
            }
            hasStepped = false
            return move != nil
        }

        // Every other drag waits for this one's answer, which comes at once: the board's scrolling, and the system's
        // zoom back to the Lodge, which would otherwise take a quick swipe meant for yesterday.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            g === pan && other is UIPanGestureRecognizer
        }

        // MARK: What it does

        @objc private func panned() {
            let t = pan.translation(in: pan.view), v = pan.velocity(in: pan.view)
            switch move {
            case .day, .resort:
                // Answers as soon as the direction is clear, not when the finger lifts. One step a swipe.
                let isFlick = pan.state == .ended && abs(v.x) > 150
                guard !hasStepped, pan.state != .cancelled, abs(t.x) > 28 || isFlick else { return }
                hasStepped = true
                let step = (abs(t.x) > 8 ? t.x : v.x) < 0 ? 1 : -1
                if move == .day { app.stepDay(step) } else { app.step(step) }
            case .week:
                switch pan.state {
                case .began, .changed: app.dragWeek(up: -t.y)
                default: app.releaseWeek(velocity: pan.state == .cancelled ? 0 : -v.y)
                }
            case nil: break
            }
        }
    }
}
