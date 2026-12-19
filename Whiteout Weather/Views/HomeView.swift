/* HomeView.swift
 * Whiteout Weather
 *
 * Every resort and its week, with search on top. Editing and units live at the bottom.
 */

import SwiftUI

struct HomeView: View {
    let app: AppState
    let insets: EdgeInsets

    @State private var isEditing = false
    @State private var removed: (Place, SavedLocation, Int)?

    var body: some View {
        @Bindable var settings = app.settings
        let pages = app.places.pages
        // One scale for every row, so bar heights compare between resorts.
        let top = max(8, pages.flatMap { $0.forecast?.upcoming() ?? [] }.map(\.snow.high).max() ?? 0)

        VStack(spacing: 0) {
            HStack {
                Text("Next 7 days").type(30, .heavy, .title).accessibilityAddTraits(.isHeader)
                Spacer()
                if !pages.isEmpty {
                    IconButton(symbol: "xmark", label: "Back to \(app.places.place(app.pageID)?.title ?? "resort")") { app.show(.board) }
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 12)
            .readableWidth()

            ScrollView {
                VStack(spacing: 0) {
                    SearchFieldButton { app.openSearch() }.padding(.bottom, 8)

                    if app.places.location.state == .denied { LocationOffRow() }
                    ForEach(pages) { place in
                        HomeRow(place: place, top: top, units: app.units, isEditing: isEditing && !place.isCurrent,
                                isFirst: place === app.places.saved.first, isLast: place === app.places.saved.last,
                                open: { app.open(place) },
                                move: { step in
                                    Haptics.select()
                                    withAnimation(.snappy) { app.places.move(place, by: step) }
                                },
                                remove: {
                                    Haptics.remove()
                                    withAnimation(.snappy) { removed = app.places.remove(place) }
                                })
                    }

                    if !app.places.saved.isEmpty {
                        WideButton(title: isEditing ? "Done" : "Edit list", isPrimary: isEditing) {
                            Haptics.tap()
                            withAnimation(.snappy) { isEditing.toggle() }
                        }
                        .padding(.top, 20)
                    }

                    VStack(spacing: 20) {
                        ChoiceRow(title: "Units", options: [("°F, inches", UnitSystem.us), ("°C, cm", .metric)],
                                  selection: $settings.unitSystem)
                        ChoiceRow(title: "Time", options: [("12-hour", TimeFormat.twelve), ("24-hour", .twentyFour)],
                                  selection: $settings.timeFormat)
                    }
                    .padding(.top, 28)
                }
                .padding(.horizontal, Theme.margin)
                .readableWidth()
                .padding(.bottom, insets.bottom + 100)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.top, insets.top + 8)
        .background(Theme.board)
        .overlay(alignment: .bottom) { undo }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { if !pages.isEmpty { app.show(.board) } }
        .onChange(of: app.places.saved.isEmpty) { if app.places.saved.isEmpty { isEditing = false } }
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
                .buttonStyle(PressStyle())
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

// MARK: - Rows

private struct HomeRow: View {
    let place: Place
    let top: Double
    let units: Units
    let isEditing: Bool
    let isFirst: Bool
    let isLast: Bool
    let open: () -> Void
    let move: (Int) -> Void
    let remove: () -> Void

    var body: some View {
        Group {
            if isEditing { editor } else { Button(action: open) { summary }.buttonStyle(PressStyle()) }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 104)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }

    private var editor: some View {
        HStack(spacing: 8) {
            Text(place.title).type(19, .bold).lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            IconButton(symbol: "chevron.up", label: "Move \(place.name) up", width: 52) { move(-1) }
                .disabled(isFirst).opacity(isFirst ? 0.3 : 1)
            IconButton(symbol: "chevron.down", label: "Move \(place.name) down", width: 52) { move(1) }
                .disabled(isLast).opacity(isLast ? 0.3 : 1)
            IconButton(symbol: "trash", label: "Remove \(place.name)", width: 52, action: remove)
                .foregroundStyle(Theme.warning)
        }
    }

    private var summary: some View {
        let days = place.forecast?.upcoming() ?? []
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if place.isCurrent { Image(systemName: "location.fill").font(.system(size: 13)) }
                    Text(place.title)
                }
                .type(18, .semibold).foregroundStyle(Theme.muted)
                Text(days.isEmpty ? "–" : units.total(days))
                    .type(32, .heavy, .title).tracking(-1)
                Text(detail).type(16).foregroundStyle(Theme.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(days) { d in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(d.isEstimate ? Theme.estimate : Theme.snow)
                        .frame(width: 11, height: max(3, 60 * d.snow.high / top))
                }
            }
            .frame(width: 95, height: 60, alignment: .bottomLeading)
        }
        .frame(maxWidth: .infinity, minHeight: 84)
        .accessibilityElement()
        .accessibilityLabel(spoken(days))
    }

    private var detail: String {
        if let f = place.forecast, !f.upcoming().isEmpty {
            let now = f.current().map { "\(units.degrees($0.temperature)) now" } ?? ""
            return place.isCurrent && !place.name.isEmpty ? "\(place.name), \(now)" : now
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
