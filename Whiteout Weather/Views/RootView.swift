/* RootView.swift
 * Whiteout Weather
 *
 * The pager of resorts with one dock over it. Home and Search slide over the top.
 */

import SwiftUI

struct RootView: View {
    @Bindable var app: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            ZStack(alignment: .bottom) {
                Theme.board
                Pager(app: app, insets: insets)
                Dimmer(app: app)
                ResortDock(app: app, insets: insets, screenHeight: geo.size.height + insets.top + insets.bottom)
                    .accessibilityHidden(app.screen != .board)

                if app.screen == .home {
                    HomeView(app: app, insets: insets).transition(slide).zIndex(1)
                }
                if app.screen == .search {
                    SearchView(app: app, insets: insets).transition(slide).zIndex(2)
                }
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.keyboard)
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onChange(of: app.places.pages.map(\.id)) { app.repairPage() }
    }

    private var slide: AnyTransition { reduceMotion ? .opacity : .move(edge: .bottom) }
}

// MARK: - Pager

private struct Pager: View {
    @Bindable var app: AppState
    let insets: EdgeInsets

    private var page: Binding<String?> {
        Binding { app.pageID } set: { new in
            guard let new, new != app.pageID else { return }
            app.pageID = new
            if app.screen == .board { Haptics.select() }
        }
    }

    var body: some View {
        if app.places.pages.isEmpty {
            NoPlacesView(app: app)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(app.places.pages) { place in
                        PlacePage(app: app, place: place, insets: insets)
                            .containerRelativeFrame([.horizontal, .vertical])
                            .accessibilityHidden(place.id != app.pageID)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: page)
            .scrollIndicators(.hidden)
            .accessibilityHidden(app.screen != .board)
        }
    }
}

/* The board dims behind the raised week. Its own view, so following a finger redraws only this. */
private struct Dimmer: View {
    let app: AppState
    var body: some View {
        Color.black
            .opacity(0.6 * app.weekProgress)
            .contentShape(.rect)
            .onTapGesture { app.closeWeek() }
            .allowsHitTesting(app.weekIsOpen)
            .accessibilityHidden(true)
    }
}

// MARK: - Nothing saved

private struct NoPlacesView: View {
    let app: AppState
    var body: some View {
        MessageView(image: "WhiteoutSleeping", title: "No resorts yet",
                    message: "Add a mountain and its snow shows up here.") {
            WideButton(title: "Find a resort", isPrimary: true) { app.openSearch() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, ResortDock.restingHeight(bottomInset: 34))
    }
}

/* Whiteout the St. Bernard explains anything that is not a forecast. */
struct MessageView<Actions: View>: View {
    let image: String
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 0) {
            Image(image).resizable().scaledToFit().frame(height: 170).accessibilityHidden(true)
            Text(title).type(26, .heavy, .title).padding(.top, 24)
            Text(message).type(18).foregroundStyle(Theme.muted).padding(.top, 8)
            VStack(spacing: 12) { actions }.padding(.top, 28)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .readableWidth()
    }
}
