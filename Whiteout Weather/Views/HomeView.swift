/* HomeView.swift
 * Whiteout Weather
 *
 * Every resort and its week, each in its own spot. Whiteout keeps watch from the corner.
 */

import SwiftUI

struct HomeView: View {
    let app: AppState
    let insets: EdgeInsets
    let rows: Namespace.ID

    @State private var talk = WhiteoutTalk()
    @State private var removed: (Place, SavedLocation, Int)?

    var body: some View {
        let pages = app.places.pages
        // One scale for every row, so bar heights compare between resorts.
        let top = HomeRow.top(pages)

        VStack(spacing: 0) {
            HStack {
                Text("Whiteout").type(27, .heavy, .title).tracking(-0.5)
                    .lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                Spacer()
                IconButton(symbol: "gearshape.fill", label: "Settings") {
                    Haptics.tap()
                    app.showsSettings = true
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 12)
            .readableWidth()
            .accessibilityHidden(app.screen != .home)

            ScrollViewReader { scroller in
            // A real list, for the swipes and the long-press drag people already know.
            List {
                SearchFieldButton { app.openSearch() }.padding(.bottom, 8)
                    .accessibilityHidden(app.screen != .home)
                    .homeListRow()

                if app.places.location.state == .denied {
                    LocationOffRow().accessibilityHidden(app.screen != .home).homeListRow()
                }
                ForEach(pages) { place in
                    let isSaved = !place.isCurrent
                    HomeRow(place: place, top: top, units: app.units) { app.open(place) }
                        .zoomSource(place.id, in: rows)
                        .accessibilityHidden(app.screen != .home)   // on the row: a list doesn't pass it down
                        .accessibilityActions {
                            if isSaved, place !== app.places.saved.first { Button("Move up") { move(place, by: -1) } }
                            if isSaved, place !== app.places.saved.last { Button("Move down") { move(place, by: 1) } }
                        }
                        .homeListRow()
                        .id(place.id)
                        .moveDisabled(!isSaved)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if isSaved {
                                Button(role: .destructive) { remove(place) } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if isSaved, place !== app.places.saved.first {
                                Button { toTop(place) } label: { Label("To top", systemImage: "arrow.up.to.line") }
                                    .tint(Theme.snowBar)
                            }
                        }
                }
                .onMove { from, to in
                    // My Location isn't saved, so it stays first and everything below it is counted from 1.
                    let skip = pages.count - app.places.saved.count
                    Haptics.select()
                    app.places.move(from: IndexSet(from.map { $0 - skip }), to: max(0, to - skip))
                }
                .listRowSeparator(.hidden)      // iPad still drew them on the rows, past the reading width
                // Room to scroll the last resort clear of Whiteout.
                Color.clear.frame(height: PeekingDog.height).homeListRow().accessibilityHidden(true)
            }
            .listStyle(.plain)
            // On the list itself too: its cells are UIKit's, and don't always take it from the rows.
            .accessibilityHidden(app.screen != .home)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollIndicators(.hidden)
            // Keeps the open resort's row in view, so there is always a spot to fold into.
            .onChange(of: app.pageID, initial: true) {
                if !app.isHome, let id = app.pageID { scroller.scrollTo(id) }
            }
            .refreshable {
                async let shown: Void? = try? Task.sleep(for: .milliseconds(700))
                await app.places.refreshAll(startingWith: app.pageID, force: true)
                _ = await shown
                Haptics.success()
            }
            }
        }
        .padding(.top, insets.top + 8)
        .background(Theme.board)
        .overlay(alignment: .bottomLeading) { PeekingDog(isUp: app.isHome) { talk.ask(about: app.places.saved, units: app.units) }
                .accessibilityHidden(app.screen != .home)
        }
        .overlay(alignment: .bottomLeading) {
            SpeechBubble(phase: talk.phase) { h in
                talk.hush()
                guard let place = app.places.place(h.placeID) else { return }
                app.dayIndex = h.dayIndex
                app.open(place)
            }
            .frame(maxWidth: 340, alignment: .leading)
            .padding(.leading, 18).padding(.trailing, 24)
            .padding(.bottom, PeekingDog.height + 12)
            .accessibilityHidden(app.screen != .home)
        }
        .overlay(alignment: .bottom) { undo }
        .accessibilityAction(.escape) { if !pages.isEmpty { app.show(.board) } }
        .onChange(of: app.screen) { if app.screen == .home { WhiteoutVoice.warmUp() } else { talk.hush() } }
    }

    private func move(_ place: Place, by step: Int) {
        Haptics.select()
        withAnimation(.snappy) { app.places.move(place, by: step) }
    }

    private func toTop(_ place: Place) {
        Haptics.select()
        withAnimation(.snappy) { app.places.moveToTop(place) }
    }

    private func remove(_ place: Place) {
        Haptics.remove()
        withAnimation(.snappy) { removed = app.places.remove(place) }
    }

    @ViewBuilder private var undo: some View {
        if let gone = removed {
            HStack {
                Text("\(gone.0.name) removed").type(17, .semibold).lineLimit(1)
                Spacer()
                Button {
                    Haptics.success()
                    withAnimation(.snappy) { app.places.restore(gone); removed = nil }
                } label: {
                    Text("Undo").type(17, .bold).foregroundStyle(Theme.board)
                        .padding(.horizontal, 22).frame(minHeight: 48)
                        .background(.white, in: .rect(cornerRadius: 14))
                }
                .buttonStyle(PressStyle(look: .white))
            }
            .padding(.leading, 18).padding(8)
            .background(Theme.control, in: .rect(cornerRadius: 20))
            .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
            .padding(.horizontal, 14)
            .readableWidth()
            .padding(.bottom, insets.bottom + 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: gone.0.id) {
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled else { return }
                // Only now is the saved forecast thrown away.
                ForecastCache.delete(gone.0.id)
                withAnimation(.snappy) { removed = nil }
            }
        }
    }
}

// MARK: - Whiteout

/* He rises out of the corner when the Lodge opens, and the list scrolls behind him. Pet him and he hops, then talks.
 * He sits `sunk` points below the screen's edge, more than he hops, so his cut-off bottom never shows. */
private struct PeekingDog: View {
    let isUp: Bool
    let pet: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHopping = false

    static let height: CGFloat = 146
    private let sunk: CGFloat = 44

    var body: some View {
        let size = Self.height + sunk
        Image("Whiteout").resizable().scaledToFit()
            .frame(width: size, height: size)
            .contentShape(Rectangle().inset(by: 24))
            .onTapGesture {
                guard !isHopping else { return }
                Haptics.success()
                pet()
                withAnimation(.spring(duration: 0.28, bounce: 0.2)) { isHopping = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(260))
                    withAnimation(.spring(duration: 0.5, bounce: 0.4)) { isHopping = false }
                }
            }
            .offset(y: sunk + (isHopping ? -32 : isUp || reduceMotion ? 0 : size))
            .animation(.spring(duration: 0.6, bounce: 0.25).delay(isUp ? 0.18 : 0), value: isUp)
            .accessibilityElement()
            .accessibilityLabel("Whiteout, the lodge dog")
            .accessibilityHint("Tells you something about your resorts")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, pet)
    }
}

struct SettingsSheet: View {
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text("Settings").type(26, .heavy, .title).accessibilityAddTraits(.isHeader)
                    Spacer()
                    IconButton(symbol: "checkmark", label: "Done") { Haptics.tap(); dismiss() }
                }
                ChoiceRow(title: "Units", options: [("°F, inches", UnitSystem.us), ("°C, cm", .metric)],
                          selection: $settings.unitSystem)
                ChoiceRow(title: "Time", options: [("12-hour", TimeFormat.twelve), ("24-hour", .twentyFour)],
                          selection: $settings.timeFormat)
            }
            .padding(Theme.margin)
            .padding(.top, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(.white)
        .presentationDetents([.height(340), .large])
        .presentationBackground(Theme.raised)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Rows

struct HomeRow: View {
    let place: Place
    let top: Double
    let units: Units
    let open: () -> Void

    var body: some View {
        Button(action: open) { summary.padding(.vertical, 9).frame(minHeight: 84) }
            .buttonStyle(PressStyle(look: .listRow))
            .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }

    /* Every row's bars share one scale, the snowiest day of any resort. */
    static func top(_ pages: [Place]) -> Double {
        max(8, pages.flatMap { $0.forecast?.upcoming() ?? [] }.map(\.snow.high).max() ?? 0)
    }

    var summary: some View {
        let days = place.forecast?.upcoming() ?? []
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if place.isCurrent { Image(systemName: "location.fill").font(.system(size: 13)) }
                    Text(place.isCurrent && !place.name.isEmpty ? place.name : place.title)
                    Text(detail).fontWeight(.regular)
                }
                .type(18, .semibold).foregroundStyle(Theme.muted)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(days.isEmpty ? "–" : units.total(days)).type(32, .heavy, .title).tracking(-1)
                    if !days.isEmpty { Text("week").type(15).foregroundStyle(Theme.muted) }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(days) { d in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Theme.snow)
                        .frame(width: 11, height: max(3, 56 * d.snow.high / top))
                }
            }
            .frame(width: 95, height: 56, alignment: .bottomLeading)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .accessibilityElement()
        .accessibilityLabel(spoken(days))
    }

    private var detail: String {
        if let f = place.forecast, !f.upcoming().isEmpty {
            return f.current().map { units.degrees($0.temperature) } ?? ""
        }
        return place.error?.title ?? "Loading"
    }

    private func spoken(_ days: [ForecastDay]) -> String {
        if days.isEmpty { return "\(place.title), \(detail)" }
        return "\(place.title), \(units.spokenTotal(days)) in 7 days, \(detail)"
    }
}

private struct LocationOffRow: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button {
            Haptics.tap()
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("My location").type(18, .semibold)
                    Text("Off. Turn it on in Settings.").type(16).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.muted)
            }
            .frame(minHeight: 72)
            .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
        }
        .buttonStyle(PressStyle())
    }
}

struct SearchFieldButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .semibold))
                Text("Search resorts and towns").type(18)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .background(Theme.raised, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(PressStyle())
    }
}

private extension View {
    /* Rows sit on black, edge to edge within the reading width, with their own dividing line. */
    func homeListRow() -> some View {
        self.readableWidth()
            .listRowInsets(EdgeInsets(top: 0, leading: Theme.margin, bottom: 0, trailing: Theme.margin))
            .listRowSeparator(.hidden)
            .listRowSeparatorTint(.clear)       // iPad still drew them, past the reading width
            .listRowBackground(Theme.board)
    }
}
