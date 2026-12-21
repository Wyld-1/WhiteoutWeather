/* ResortDock.swift
 * Whiteout Weather
 *
 * One solid piece at the bottom: the days under the snowbank, a handle, then the Lodge, pages and Search.
 * It belongs to the screen, not to a page, so it stays put while resorts slide by above it.
 * Pull it up and the same piece grows to show the week, with the handle on top. BoardGestures does the pulling.
 */

import SwiftUI

struct ResortDock: View {
    private static let dayHeight: CGFloat = 28
    static let grabberHeight: CGFloat = 14
    private static let barHeight: CGFloat = 62

    static func restingHeight(bottomInset: CGFloat) -> CGFloat {
        dayHeight + grabberHeight + barHeight + max(bottomInset - 10, 8)
    }

    let app: AppState
    let insets: EdgeInsets
    let screenHeight: CGFloat

    @State private var contentHeight: CGFloat = 300

    private var place: Place? { app.places.place(app.pageID) }
    private var days: [ForecastDay] { place?.forecast?.upcoming() ?? [] }

    // With very large text the week is taller than the screen. It stops short of the top and scrolls.
    private var maxWeekHeight: CGFloat {
        screenHeight - insets.top - Self.restingHeight(bottomInset: insets.bottom) - 40
    }
    private var weekHeight: CGFloat { max(120, min(contentHeight, maxWeekHeight)) }
    private var overflows: Bool { contentHeight > maxWeekHeight }
    private var revealed: CGFloat {
        let y = weekHeight * ((app.weekIsOpen ? 1 : 0) + app.weekPull)
        // Past the end it gives a little, then resists.
        return y > weekHeight ? weekHeight + (y - weekHeight) * 0.15 : max(0, y)
    }

    var body: some View {
        VStack(spacing: 0) {
            if place != nil { dayNames }
            if place != nil { handle }
            if let place, let forecast = place.forecast, !days.isEmpty {
                ScrollView {
                    WeekPanel(app: app, place: place, days: days, forecast: forecast)
                        .accessibilityHidden(!app.weekIsOpen)
                        .readableWidth()
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollDisabled(!overflows)
                .frame(height: revealed, alignment: .top)
                .clipped()
                .allowsHitTesting(app.weekIsOpen)
            }
            buttons.accessibilityHidden(app.screen != .board)
        }
        .padding(.bottom, max(insets.bottom - 10, 8))
        .background {
            // Square while the snow lies on it. Pulled up, it is a card over the page.
            let p = app.weekProgress
            let shape = UnevenRoundedRectangle(topLeadingRadius: 26 * p, topTrailingRadius: 26 * p, style: .continuous)
            shape.fill(Theme.bar)
                .overlay { shape.fill(Theme.barOpen).opacity(p) }
                .shadow(color: .black.opacity(0.4 * p), radius: 20, y: -2)
        }
        .foregroundStyle(Theme.onBar)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { app.barHeight = $0 }
        .onChange(of: weekHeight, initial: true) { app.weekHeight = weekHeight; app.weekScrolls = overflows }
    }

    // MARK: Days

    /* Names for the snowbank's columns. They make way as the week's own rows come up. */
    private var dayNames: some View {
        let selected = min(app.dayIndex, days.count - 1)
        return HStack(spacing: 0) {
            if let forecast = place?.forecast {
                ForEach(Array(days.enumerated()), id: \.element.id) { i, day in
                    Text(Units.dayName(day.date, in: forecast, short: true)).type(15, i == selected ? .bold : .medium)
                        .foregroundStyle(i == selected ? Theme.onBar : Theme.barMuted)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(.rect)
                        .onTapGesture { app.pickDay(i) }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(height: Self.dayHeight)
        .opacity(1 - app.weekProgress)
        .frame(height: Self.dayHeight * (1 - app.weekProgress), alignment: .top)
        .clipped()
        .accessibilityHidden(true)      // the snowbank's columns say all of this
    }

    // MARK: Handle

    /* Just above the page marks at rest. It rides up with the finger and ends as the top of the week. */
    private var handle: some View {
        Capsule().fill(Theme.barFaint).frame(width: 40, height: 5)
            .opacity(days.isEmpty ? 0 : 1)
            .frame(width: 200, height: Self.grabberHeight)
            .contentShape(Rectangle().inset(by: app.weekIsOpen ? -17 : -8))
            .onTapGesture { if !days.isEmpty { app.setWeek(open: !app.weekIsOpen) } }
            .accessibilityElement()
            .accessibilityLabel("Close the week")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { app.setWeek(open: false) }
            .accessibilityHidden(!app.weekIsOpen)       // the resort's name opens it
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            IconButton(symbol: "house.fill", label: "Lodge, all resorts", width: 64, fill: Theme.barControl) { app.openHome() }
            PageDots(app: app)
            IconButton(symbol: "magnifyingglass", label: "Search", width: 64, fill: Theme.barControl) { app.openSearch() }
        }
        .padding(.horizontal, 14)
        .frame(height: Self.barHeight)
        .readableWidth()
    }
}

// MARK: - The week

/* A row a day. Touch one and the page behind turns to it. */
private struct WeekPanel: View {
    let app: AppState
    let place: Place
    let days: [ForecastDay]
    let forecast: Forecast

    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric private var nameWidth: CGFloat = 58
    @ScaledMetric private var snowWidth: CGFloat = 84
    @ScaledMetric private var tempWidth: CGFloat = 36

    var body: some View {
        if let week = WeekSummary(days) {
            let u = app.units
            let selected = min(app.dayIndex, days.count - 1)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.element.id) { i, day in
                    Button { app.pickDay(i); app.setWeek(open: false) } label: { row(day, u, isOn: i == selected) }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("\(name(day)), \(u.spoken(day)), \(day.condition), high \(u.degrees(day.high)), low \(u.degrees(day.low))")
                        .accessibilityAddTraits(i == selected ? .isSelected : [])
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Top gust \(u.speed(week.windiest.gust)) \(u.speedUnit) \(name(week.windiest)). Coldest feel \(u.degrees(week.coldest.feelsLike)) \(name(week.coldest)).")
                    if !week.missing.isEmpty {
                        Text("+ means more is coming \(week.missing.map(name).formatted(.list(type: .and))), but NOAA hasn't said how much.")
                    }
                }
                .type(15, .regular, .footnote).foregroundStyle(Theme.barMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
            }
            .padding(.top, 12)      // clear of the rounded corners
            .padding(.bottom, 12)
        }
    }

    private func name(_ d: ForecastDay) -> String { Units.dayName(d.date, in: forecast, short: false) }

    private func row(_ day: ForecastDay, _ u: Units, isOn: Bool) -> some View {
        HStack(spacing: 10) {
            Text(Units.dayName(day.date, in: forecast, short: true)).type(18, .semibold)
                .frame(width: nameWidth, alignment: .leading)
            Image(systemName: SkySymbol.verdict(day, isToday: false).symbol)
                .font(.system(size: 20)).symbolRenderingMode(.multicolor).frame(width: 32)
            Spacer(minLength: textSize.isAccessibilitySize ? 0 : 4)
            // With very large text there is only room for the day and its snow.
            if !textSize.isAccessibilitySize {
                HStack(spacing: 8) {
                    Text(u.degrees(day.low)).foregroundStyle(Theme.barMuted).frame(width: tempWidth, alignment: .trailing)
                    TempBar(low: day.low, high: day.high, scale: TempBar.scale(days), thickness: 5)
                    Text(u.degrees(day.high)).frame(width: tempWidth, alignment: .leading)
                }
                .type(17, .medium)
            }
            Text(u.snowWithUnit(day)).type(18, .bold)
                .frame(width: snowWidth, alignment: .trailing)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .padding(.horizontal, Theme.margin)
        .frame(minHeight: 48)
        .background(.white.opacity(isOn ? 0.12 : 0))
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
            // The nearest mark wins, so no one has to land on a dot. With no dots, either half steps one page.
            .onTapGesture { point in
                guard pages.count <= 10 else { return app.step(point.x < geo.size.width / 2 ? -1 : 1) }
                let each = min(34, geo.size.width / CGFloat(pages.count))
                let left = (geo.size.width - each * CGFloat(pages.count)) / 2
                app.goTo(page: min(pages.count - 1, max(0, Int(((point.x - left) / each).rounded(.down)))))
            }
        }
        .frame(height: 56)
        .accessibilityElement()
        .accessibilityLabel("Page")
        .accessibilityValue(pages.indices.contains(index) ? "\(pages[index].title), \(index + 1) of \(pages.count)" : "")
        .accessibilityAdjustableAction { app.step($0 == .increment ? 1 : -1) }
    }

    @ViewBuilder private func mark(_ place: Place, isOn: Bool) -> some View {
        let color: Color = isOn ? Theme.onBar : Theme.barFaint
        if place.isCurrent {
            Image(systemName: "location.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(color)
        } else {
            Capsule().fill(color).frame(width: isOn ? 20 : 9, height: 9)
                .animation(.snappy(duration: 0.2), value: isOn)
        }
    }
}
