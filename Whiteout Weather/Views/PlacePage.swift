/* PlacePage.swift
 * Whiteout Weather
 *
 * One resort's board, or why there isn't one yet. The dock below it belongs to RootView.
 */

import SwiftUI

struct PlacePage: View {
    let app: AppState
    let place: Place
    let insets: EdgeInsets

    var body: some View {
        ZStack(alignment: .top) {
            if let forecast = place.forecast, !forecast.upcoming().isEmpty {
                board(forecast, forecast.upcoming())
            } else {
                waiting
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
        .task(id: place.id) { await app.places.refresh(place) }
    }

    private var clearance: CGFloat { ResortDock.restingHeight(bottomInset: insets.bottom) }

    @ViewBuilder private func board(_ forecast: Forecast, _ days: [ForecastDay]) -> some View {
        let isHidden = app.screen != .board || place.id != app.pageID || app.weekIsOpen
        GeometryReader { geo in
            let drift = SnowDrift.height(on: geo.size.height)
            let top = insets.top + PageGrabber.height
            VStack(spacing: 0) {
                ScrollView {
                    BoardView(app: app, place: place, forecast: forecast, days: days,
                              minHeight: geo.size.height - top - drift - clearance)
                        // On the content: a scroll view doesn't pass it down.
                        .accessibilityHidden(isHidden)
                        .background { FixedInsets() }
                }
                .scrollIndicators(.hidden)
                // Words fade out before they reach the snowbank's numbers.
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [Theme.board.opacity(0), Theme.board], startPoint: .top, endPoint: .bottom)
                        .frame(height: 24).allowsHitTesting(false)
                }
                SnowDrift(days: days, selected: min(app.dayIndex, days.count - 1), forecast: forecast, units: app.units, isShowing: !isHidden) { app.pickDay($0) }
                    .frame(height: drift)
                    .onAppear { app.driftHeight = drift }
            }
            // Below the clock and the grab bar, so both stay readable.
            .padding(.top, top)
            .padding(.bottom, clearance)
        }
    }

    // MARK: No forecast yet

    @ViewBuilder private var waiting: some View {
        Group {
            if let error = place.error {
                MessageView(image: "WhiteoutSleeping", title: error.title, message: error.message) {
                    if error != .outsideUS {
                        WideButton(title: "Try again", isPrimary: true) {
                            Haptics.tap()
                            Task { await app.places.refresh(place, force: true) }
                        }
                    }
                    WideButton(title: "Find a resort") { app.openSearch() }
                }
            } else if place.isCurrent, app.places.location.state == .failed, place.latitude == nil {
                MessageView(image: "WhiteoutSearching", title: "Can't find you",
                            message: "Your phone didn't get a location. Resorts still work.") {
                    WideButton(title: "Try again", isPrimary: true) { Haptics.tap(); app.places.location.locate() }
                    WideButton(title: "Find a resort") { app.openSearch() }
                }
            } else {
                MessageView(image: "WhiteoutSearching", title: place.title,
                            message: place.latitude == nil ? "Finding your location" : "Getting the forecast from NOAA") {
                    ProgressView().controlSize(.large).tint(.white)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            // While loading, the message itself is the name.
            if place.error != nil {
                ResortHeader(app: app, place: place, days: []).padding(.horizontal, Theme.margin).readableWidth()
                    .padding(.top, PageGrabber.height)
            }
        }
        .padding(.top, insets.top)
        .padding(.bottom, clearance)
    }
}

/* The handle at the top of every resort. Pull it down, or pull the page when it's at its top, and the Lodge is back. */
struct PageGrabber: View {
    static let height: CGFloat = 22
    let app: AppState

    var body: some View {
        Capsule().fill(Theme.faint).frame(width: 40, height: 5)
            .frame(width: 160, height: Self.height)
            .contentShape(.rect)
            .onTapGesture { app.openHome() }
            .accessibilityHidden(true)      // the bar's Lodge button does the same
    }
}

/* A scroll view re-measures itself against the clock whenever it moves on screen, which made the words drift
 * inside the page as it was pulled down. The page already leaves that room itself, so this turns it off. */
private struct FixedInsets: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder, context: Context) {}

    final class Finder: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            var v = superview
            while let current = v {
                if let scroll = current as? UIScrollView { scroll.contentInsetAdjustmentBehavior = .never; return }
                v = current.superview
            }
        }
    }
}
