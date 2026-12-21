/* RootView.swift
 * Whiteout Weather
 *
 * Home is the floor. The open resort zooms out of its own row, Apple's way, and pulling it down zooms it back in.
 * Search slides over whichever is showing.
 */

import SwiftUI

struct RootView: View {
    @Bindable var app: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var rows
    @State private var hasLaunched = false

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            ZStack(alignment: .bottom) {
                HomeView(app: app, insets: insets, rows: rows)
                if app.screen == .search && app.isHome { search(insets) }
            }
            .ignoresSafeArea()
        }
        // The open resort is Apple's own zoom out of its row, and pulling it down zooms it back in.
        .fullScreenCover(isPresented: Binding(get: { hasLaunched && !app.isHome }, set: { if !$0 { app.closeBoard() } })) {
            board.navigationTransition(.zoom(sourceID: app.pageID ?? "", in: rows))
        }
        .sheet(isPresented: $app.showsSettings) { SettingsSheet(settings: app.settings) }
        .ignoresSafeArea(.keyboard)
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onChange(of: app.places.pages.map(\.id)) { app.repairPage() }
        // The app opens on the page itself, not on a zoom out of the Lodge.
        .onAppear {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { hasLaunched = true }
        }
    }

    private var board: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            ZStack(alignment: .bottom) {
                Theme.board
                Pager(app: app, insets: insets)
                if !app.places.pages.isEmpty {
                    PageGrabber(app: app)
                        .padding(.top, insets.top)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                // Only while it's needed: even clear, it covers the page for VoiceOver's touches.
                if app.weekIsOpen || app.weekProgress > 0 { Dimmer(app: app) }
                ResortDock(app: app, insets: insets, screenHeight: geo.size.height + insets.top + insets.bottom)
                    .background { BoardGestures(app: app) }
                if app.screen == .search { search(insets) }
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.keyboard)
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        // A pull down to close the week is the week's, not the page's.
        .interactiveDismissDisabled(app.weekIsOpen || app.screen == .search || app.places.pages.isEmpty)
        .sheet(isPresented: $app.showsSettings) { SettingsSheet(settings: app.settings) }
    }

    private func search(_ insets: EdgeInsets) -> some View {
        SearchView(app: app, insets: insets).transition(slide).zIndex(2)
    }

    private var slide: AnyTransition { reduceMotion ? .opacity : .move(edge: .bottom) }
}

extension View {
    /* The row a page zooms out of and back into. */
    func zoomSource(_ id: String, in space: Namespace.ID) -> some View {
        matchedTransitionSource(id: id, in: space)
    }
}

// MARK: - Pager

/* The resorts side by side. Nothing here scrolls: the bar, the Lodge and Search say which one is in the middle.
 * Only the open one, its neighbors and the one just left are kept alive. */
private struct Pager: View {
    let app: AppState
    let insets: EdgeInsets
    @State private var hasSettled = false

    var body: some View {
        let pages = app.places.pages
        let open = pages.firstIndex { $0.id == app.pageID } ?? 0
        if pages.isEmpty {
            NoPlacesView(app: app)
        } else {
            GeometryReader { geo in
                ForEach(Array(pages.enumerated()), id: \.element.id) { i, place in
                    if i == open || place.id == app.previousPageID || (hasSettled && abs(i - open) == 1) {
                        PlacePage(app: app, place: place, insets: insets)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .background(Theme.board)
                            .offset(x: CGFloat((i - open).signum()) * geo.size.width)
                            // Jumping far, the old page slides off the new one, and pages crossing over stay under both.
                            .zIndex(place.id == app.previousPageID ? 1 : i == open ? 0 : -1)
                            .transition(.identity)
                            .accessibilityHidden(i != open || app.screen != .board)
                    }
                }
            }
            .clipped()
            // The first picture on screen doesn't wait for pages nobody has asked for.
            .task { try? await Task.sleep(for: .milliseconds(600)); hasSettled = true }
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
