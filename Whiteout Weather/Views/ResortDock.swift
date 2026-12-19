/* ResortDock.swift
 * Whiteout Weather
 *
 * One solid piece at the bottom: the resort's name, then Home, pages and Search.
 * It belongs to the screen, not to a page, so swiping resorts changes its words and nothing else.
 * Pull it up and the same piece grows to show the week.
 */

import SwiftUI

struct ResortDock: View {
    private static let grabberHeight: CGFloat = 16
    private static let nameHeight: CGFloat = 52
    private static let barHeight: CGFloat = 72

    static func restingHeight(bottomInset: CGFloat) -> CGFloat {
        grabberHeight + nameHeight + barHeight + max(bottomInset - 10, 8)
    }

    let app: AppState
    let insets: EdgeInsets
    let screenHeight: CGFloat

    @State private var contentHeight: CGFloat = 300
    @State private var pull: CGFloat = 0        // positive is up

    private var place: Place? { app.places.place(app.pageID) }
    private var days: [ForecastDay] { place?.forecast?.upcoming() ?? [] }

    // With very large text the week is taller than the screen. It stops short of the top and scrolls.
    private var maxWeekHeight: CGFloat {
        screenHeight - insets.top - Self.restingHeight(bottomInset: insets.bottom) - 40
    }
    private var weekHeight: CGFloat { max(120, min(contentHeight, maxWeekHeight)) }
    private var overflows: Bool { contentHeight > maxWeekHeight }
    private var revealed: CGFloat {
        let y = (app.weekIsOpen ? weekHeight : 0) + pull
        // Past the end it gives a little, then resists.
        return y > weekHeight ? weekHeight + (y - weekHeight) * 0.15 : max(0, y)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let place { name(place) }
            if let place, let forecast = place.forecast, !days.isEmpty {
                ScrollView {
                    WeekPanel(app: app, place: place, days: days, forecast: forecast)
                        .padding(.horizontal, Theme.margin)
                        .readableWidth()
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollDisabled(!overflows)
                .frame(height: revealed, alignment: .top)
                .clipped()
                .allowsHitTesting(app.weekIsOpen)
                .accessibilityHidden(!app.weekIsOpen)
            }
            buttons
        }
        .padding(.bottom, max(insets.bottom - 10, 8))
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
                .fill(Theme.raised)
                .shadow(color: .black.opacity(0.35), radius: 10 + 12 * app.weekProgress, y: -2)
        }
        .simultaneousGesture(drag)
    }

    // MARK: Name

    private func name(_ place: Place) -> some View {
        Button { if !days.isEmpty { app.setWeek(open: !app.weekIsOpen) } } label: {
            VStack(spacing: 0) {
                Capsule().fill(Theme.faint).frame(width: 40, height: 5)
                    .frame(height: Self.grabberHeight)
                    .opacity(days.isEmpty ? 0 : 1)
                HStack(spacing: 8) {
                    if place.isCurrent { Image(systemName: "location.fill").font(.system(size: 17, weight: .bold)) }
                    Text(place.isCurrent && !place.name.isEmpty ? place.name : place.title)
                        .type(22, .bold, .title2).tracking(-0.3)
                    Spacer(minLength: 4)
                    if !days.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(app.units.total(days)).type(20, .bold).tracking(-0.3).layoutPriority(1)
                            Text("week").type(15).foregroundStyle(Theme.muted)
                        }
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.opacity)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(height: Self.nameHeight)
                .padding(.horizontal, Theme.margin)
                .readableWidth()
            }
        }
        .buttonStyle(PressStyle(isDragging: pull != 0))
        .accessibilityLabel(spoken(place))
        .accessibilityHint(days.isEmpty ? "" : app.weekIsOpen ? "Folds the week away" : "Raises the week")
    }

    private func spoken(_ place: Place) -> String {
        var parts = [place.title]
        if place.isCurrent, !place.name.isEmpty { parts.append(place.name) }
        if let now = place.forecast?.current() { parts.append("\(app.units.degrees(now.temperature)) now") }
        if !days.isEmpty { parts.append("\(app.units.spokenTotal(days)) this week") }
        return parts.joined(separator: ", ")
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            IconButton(symbol: "house.fill", label: "Home, all resorts", width: 64) { app.openHome() }
            PageDots(app: app)
            IconButton(symbol: "magnifyingglass", label: "Search", width: 64) { app.openSearch() }
        }
        .padding(.horizontal, 14)
        .frame(height: Self.barHeight)
        .readableWidth()
    }

    // MARK: Dragging

    private var drag: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { g in
                guard !days.isEmpty else { return }
                // When the week scrolls, a drag inside it is a scroll. The name still pulls.
                let y = g.startLocation.y - Self.grabberHeight - Self.nameHeight
                if overflows, app.weekIsOpen, y > 0, y < weekHeight { return }
                guard pull != 0 || abs(g.translation.height) > abs(g.translation.width) * 1.3 else { return }
                let up = -g.translation.height
                pull = app.weekIsOpen ? min(40, up) : max(0, up)
                app.weekPull = pull / weekHeight
            }
            .onEnded { g in
                if pull == 0 {
                    // Sideways on the dock turns the page, the same as on the board.
                    if abs(g.translation.width) > 40, abs(g.translation.width) > abs(g.translation.height) * 1.3 {
                        app.step(g.translation.width < 0 ? 1 : -1)
                    }
                    return
                }
                let end = -g.predictedEndTranslation.height
                let open = app.weekIsOpen ? end > -weekHeight * 0.3 : end > weekHeight * 0.3
                if open != app.weekIsOpen { Haptics.expand() }
                withAnimation(Motion.unroll) { pull = 0; app.weekPull = 0; app.weekIsOpen = open }
            }
    }
}

// MARK: - The week

private struct WeekPanel: View {
    let app: AppState
    let place: Place
    let days: [ForecastDay]
    let forecast: Forecast

    var body: some View {
        if let week = WeekSummary(days) {
            let u = app.units
            VStack(alignment: .leading, spacing: 0) {
                if let top = week.snowiest { row("Most snow", name(top), u.rangeWithUnit(top.snow)) }
                row("Top gust", name(week.windiest), "\(u.speed(week.windiest.gust)) \(u.speedUnit)")
                row("Coldest feel", name(week.coldest), u.degrees(week.coldest.feelsLike))
                row("Average temp", "", "\(u.degrees(week.averageLow)) to \(u.degrees(week.averageHigh))")

                VStack(alignment: .leading, spacing: 6) {
                    if week.hasEstimate { Text("~ is estimated from NOAA's hourly snow.") }
                    if !week.missing.isEmpty {
                        Text("+ means more is coming \(week.missing.map(name).formatted(.list(type: .and))), but NOAA hasn't said how much.")
                    }
                }
                .type(15, .regular, .footnote).foregroundStyle(Theme.muted)
                .padding(.top, 8)
            }
            .padding(.bottom, 12)
        }
    }

    private func name(_ d: ForecastDay) -> String { Units.dayName(d.date, in: forecast, short: false) }

    private func row(_ label: String, _ day: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(label).type(17).foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            Text(day).type(17).foregroundStyle(Theme.muted)
            Text(value).type(20, .bold)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .frame(minHeight: 54)
        .overlay(alignment: .top) { Theme.control.frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Pages

private struct PageDots: View {
    let app: AppState

    var body: some View {
        let pages = app.places.pages
        let index = pages.firstIndex { $0.id == app.pageID } ?? 0
        GeometryReader { geo in
            Group {
                if pages.count <= 10 {
                    HStack(spacing: 0) {
                        ForEach(Array(pages.enumerated()), id: \.element.id) { i, place in
                            mark(place, isOn: i == index).frame(maxWidth: 34)
                        }
                    }
                } else {
                    Text("\(index + 1) of \(pages.count)").type(18, .bold).monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            // Either half steps one page, so no one has to hit a dot.
            .onTapGesture { point in app.step(point.x < geo.size.width / 2 ? -1 : 1) }
        }
        .frame(height: 56)
        .accessibilityElement()
        .accessibilityLabel("Page")
        .accessibilityValue(pages.indices.contains(index) ? "\(pages[index].title), \(index + 1) of \(pages.count)" : "")
        .accessibilityAdjustableAction { app.step($0 == .increment ? 1 : -1) }
    }

    @ViewBuilder private func mark(_ place: Place, isOn: Bool) -> some View {
        let color: Color = isOn ? .white : Theme.faint
        if place.isCurrent {
            Image(systemName: "location.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(color)
        } else {
            Capsule().fill(color).frame(width: isOn ? 20 : 9, height: 9)
                .animation(.snappy(duration: 0.2), value: isOn)
        }
    }
}
