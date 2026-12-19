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
        ScrollView {
            BoardView(app: app, place: place, forecast: forecast, days: days)
                .readableWidth()
                .padding(.top, insets.top + 8)
                .padding(.bottom, clearance + 24)
        }
        .scrollIndicators(.hidden)
        .refreshable {
            await app.places.refresh(place, force: true)
            if place.error == nil { Haptics.success() }
        }
        .accessibilityHidden(app.weekIsOpen)

        // Keeps the clock readable while the board scrolls beneath it.
        Theme.board.frame(height: insets.top)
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
        .padding(.top, insets.top)
        .padding(.bottom, clearance)
    }
}
