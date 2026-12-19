/* BoardView.swift
 * Whiteout Weather
 *
 * One thing to look at first: the sky and how much snow. Then which day, then what it feels like.
 * NOAA's words and the hourly graphs are folded away until wanted.
 */

import SwiftUI

struct BoardView: View {
    let app: AppState
    let place: Place
    let forecast: Forecast
    let days: [ForecastDay]

    private var index: Int { min(app.dayIndex, days.count - 1) }

    var body: some View {
        let day = days[index]
        let u = app.units
        VStack(alignment: .leading, spacing: 0) {
            if place.error != nil { StaleNotice(forecast: forecast, units: u) }

            Hero(day: day, forecast: forecast, units: u)
                .padding(.horizontal, Theme.margin)
            SnowChart(days: days, selected: index, forecast: forecast, units: u) { i in
                guard i != index else { return }
                Haptics.select()
                withAnimation(.snappy(duration: 0.18)) { app.dayIndex = i }
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
            Conditions(day: day, units: u, hasWindHold: place.hasWindHoldRisk(day))
                .padding(.horizontal, Theme.margin)
                .padding(.top, 18)

            VStack(spacing: 10) {
                if !forecast.didCheckAlerts {
                    Label("Couldn't check for new alerts", systemImage: "exclamationmark.triangle")
                        .type(16, .semibold).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(forecast.activeAlerts()) { AlertRow(alert: $0, forecast: forecast, units: u) }
                Fold(title: "NOAA forecast", symbol: "text.alignleft", isOpen: app.wordsAreOpen) { app.wordsAreOpen.toggle() } content: {
                    Words(day: day, isMetric: u.isMetric, isBackup: forecast.isBackupWording == true)
                }
                Fold(title: "Hour by hour", symbol: "chart.bar.fill", isOpen: app.hoursAreOpen) { app.hoursAreOpen.toggle() } content: {
                    VStack(spacing: 20) {
                        HourGraphs(day: day, forecast: forecast, units: u).id(day.date)
                        Footer(day: day, forecast: forecast, units: u)
                    }
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 22)
        }
    }
}

// MARK: - The one big thing

private struct Hero: View {
    let day: ForecastDay
    let forecast: Forecast
    let units: Units

    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 92

    var body: some View {
        let isToday = forecast.calendar.isDateInToday(day.date)
        let sky = SkySymbol.verdict(day, isToday: isToday)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: sky.symbol).font(.system(size: 28)).symbolRenderingMode(.multicolor)
                    .accessibilityHidden(true)
                Text(sky.words).type(24, .bold, .title2)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel(day.condition)
                Spacer(minLength: 8)
                // The only temperature up here, and it says which one it is.
                Text(isToday ? forecast.current().map { "\(units.degrees($0.temperature)) now" } ?? "Today"
                             : Units.dayName(day.date, in: forecast, short: false))
                    .type(17, .medium).foregroundStyle(Theme.muted)
                    .lineLimit(1).layoutPriority(1)
            }
            .frame(minHeight: 40)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text((day.isEstimate && day.snow.high > 0 ? "~" : "") + units.snow(day) + (units.isMetric ? "" : "″"))
                    .font(.system(size: min(size, 50), weight: .heavy)).tracking(-4)
                    .contentTransition(.numericText())
                if units.isMetric { Text("cm").type(28, .bold, .title) }
                // Rain on the mountain matters as much as snow, so it shows up whenever there is any.
                if day.rain >= 0.05 {
                    Spacer(minLength: 8)
                    Label(units.rain(day.rain), systemImage: "drop.fill").type(18, .semibold).foregroundStyle(Theme.snow)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(height: min(size, 60) * 1.04)
            .accessibilityElement()
            .accessibilityLabel(units.spoken(day) + (day.isEstimate ? ", estimate" : "") + (day.rain >= 0.05 ? ", \(units.rain(day.rain)) of rain" : ""))
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Seven days

/* Each bar is one color: a solid body for the low end, a thin stem up to the high end.
 * The chosen day is the white one. The rest stay back. */
private struct SnowChart: View {
    let days: [ForecastDay]
    let selected: Int
    let forecast: Forecast
    let units: Units
    let pick: (Int) -> Void

    private let barHeight: CGFloat = 138

    var body: some View {
        // A quiet week keeps small bars instead of blowing one inch up to full height.
        let top = max(8, days.map(\.snow.high).max() ?? 0)
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { i, day in
                let on = i == selected
                let color = on ? Color.white : day.isEstimate ? Theme.estimate : Theme.snowBar
                Button { pick(i) } label: {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Text(units.snow(day)).type(15, on ? .bold : .medium).tracking(-0.3)
                            .foregroundStyle(on ? .white : Theme.muted)
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .padding(.bottom, 5)
                        UnevenRoundedRectangle(topLeadingRadius: 1.5, topTrailingRadius: 1.5)
                            .fill(color)
                            .frame(width: 3, height: barHeight * (day.snow.high - day.snow.low) / top)
                        RoundedRectangle(cornerRadius: 6)
                            .fill(color)
                            .frame(width: 30, height: max(4, barHeight * day.snow.low / top))
                        Text(Units.dayName(day.date, in: forecast, short: true)).type(15, on ? .bold : .medium)
                            .foregroundStyle(on ? .white : Theme.muted)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(height: 22).padding(.top, 6)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: barHeight + 54)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(Units.dayName(day.date, in: forecast, short: false)), \(units.spoken(day))\(day.isEstimate ? ", estimate" : "")")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

// MARK: - Conditions

/* Every number sits on its own word, so no temperature has to be guessed at. */
private struct Conditions: View {
    let day: ForecastDay
    let units: Units
    let hasWindHold: Bool

    var body: some View {
        let u = units
        HStack(alignment: .top, spacing: 10) {
            fact("high") { Text(u.degrees(day.high)) }.accessibilityLabel("High \(u.degrees(day.high))")
            fact("low") { Text(u.degrees(day.low)) }.accessibilityLabel("Low \(u.degrees(day.low))")
            fact("feels like") { Text(u.degrees(day.feelsLike)) }.accessibilityLabel("Feels like \(u.degrees(day.feelsLike))")
            fact("gusts") {
                // Strong enough to stop lifts, the number warms up. That is all it does.
                Text(u.speed(day.gust)).foregroundStyle(hasWindHold ? Theme.warning : .white)
                    + Text(" " + u.speedUnit).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.muted)
            }
            .accessibilityLabel("Gusts \(u.speed(day.gust)) \(u.speedUnit)\(hasWindHold ? ", wind hold risk" : "")")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func fact(_ caption: String, _ value: () -> Text) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            value().font(.system(size: 24, weight: .semibold))
            Text(caption).type(15).foregroundStyle(Theme.muted)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement()
    }
}

// MARK: - Folding menus

/* Open or shut is remembered, and is the same on every day and every resort. */
private struct Fold<Content: View>: View {
    let title: String
    let symbol: String
    let isOpen: Bool
    let toggle: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                Haptics.expand()
                withAnimation(Motion.unroll, toggle)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.muted).frame(width: 26)
                    Text(title).type(17, .semibold)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 54)
            }
            .buttonStyle(PressStyle())
            .accessibilityValue(isOpen ? "Open" : "Closed")

            if isOpen {
                content.padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 18)
                    .transition(.opacity)
            }
        }
        .background(Theme.raised)
        .clipShape(.rect(cornerRadius: 16))
    }
}

/* Day and night, word for word. */
private struct Words: View {
    let day: ForecastDay
    let isMetric: Bool
    let isBackup: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(day.periods) { p in
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).type(17, .bold).accessibilityAddTraits(.isHeader)
                    Text(p.text).type(18).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            if day.periods.isEmpty { Text("NOAA hasn't written this day yet.").type(18).foregroundStyle(Theme.muted) }
            if isBackup, !day.periods.isEmpty {
                Text("NOAA's website didn't answer, so this is its backup text. Its snow amounts can run high. The numbers above use NOAA's hourly snow instead.")
                    .type(15, .regular, .footnote).foregroundStyle(Theme.muted)
            }
            if isMetric, !day.periods.isEmpty {
                Text("NOAA writes these in °F, mph and inches.").type(15, .regular, .footnote).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Hours

/* Snow, gusts and temperature on one clock. Each is named, and shows the chosen hours' number. */
private struct HourGraphs: View {
    let day: ForecastDay
    let forecast: Forecast
    let units: Units

    @State private var picked: Int?

    private let titleHeight: CGFloat = 30
    private let snowHeight: CGFloat = 76
    private let lineHeight: CGFloat = 44

    var body: some View {
        let blocks = day.blocks
        if !blocks.isEmpty {
            let i = min(picked ?? busiest, blocks.count - 1)
            let b = blocks[i]
            VStack(alignment: .leading, spacing: 0) {
                title("Snow", units.amount(b.snow))
                snow(i)
                title("Gusts", "\(units.speed(b.gust)) \(units.speedUnit)").padding(.top, 12)
                line(blocks.map(\.gust), from: 0, to: max(40, blocks.map(\.gust).max() ?? 0), i)
                title("Temperature", units.degrees(b.temperature)).padding(.top, 12)
                line(blocks.map(\.temperature), from: (blocks.map(\.temperature).min() ?? 0) - 3,
                     to: (blocks.map(\.temperature).max() ?? 0) + 3, i)
                HStack(spacing: 0) {
                    ForEach(Array(blocks.enumerated()), id: \.element.id) { n, b in
                        Text(units.hour(b.start, forecast.timeZone)).type(13, n == i ? .bold : .medium, .caption)
                            .foregroundStyle(n == i ? .white : Theme.muted)
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 8)
            }
            .accessibilityHidden(true)
            // The whole column is the target, top to bottom.
            .overlay {
                HStack(spacing: 0) {
                    ForEach(Array(blocks.enumerated()), id: \.element.id) { n, b in
                        Button {
                            guard n != i else { return }
                            Haptics.select()
                            withAnimation(.snappy(duration: 0.15)) { picked = n }
                        } label: { Color.clear.contentShape(.rect) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(spoken(b))
                        .accessibilityAddTraits(n == i ? .isSelected : [])
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }

    // Starts on the hours worth looking at: the heaviest snow, or the strongest wind on a dry day.
    private var busiest: Int {
        let b = day.blocks
        let bySnow = b.indices.max { (b[$0].snow ?? 0) < (b[$1].snow ?? 0) } ?? 0
        return (b[bySnow].snow ?? 0) >= 0.05 ? bySnow : b.indices.max { b[$0].gust < b[$1].gust } ?? 0
    }

    private func title(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).type(15, .medium).foregroundStyle(Theme.muted)
            Spacer()
            Text(value).type(18, .bold).contentTransition(.numericText())
        }
        .frame(height: titleHeight)
    }

    private func snow(_ i: Int) -> some View {
        let top = max(2, day.blocks.compactMap(\.snow).max() ?? 0)
        return HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(day.blocks.enumerated()), id: \.element.id) { n, b in
                VStack(spacing: 4) {
                    if b.isRain, (b.snow ?? 0) < 0.05 {
                        Image(systemName: "drop.fill").font(.system(size: 13)).foregroundStyle(n == i ? .white : Theme.snowBar)
                    }
                    RoundedRectangle(cornerRadius: 5).fill(n == i ? .white : Theme.snowBar)
                        .frame(width: 24, height: max(3, snowHeight * 0.95 * (b.snow ?? 0) / top))
                        .opacity(b.snow == nil ? 0 : 1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: snowHeight, alignment: .bottom)
    }

    private func line(_ values: [Double], from low: Double, to high: Double, _ i: Int) -> some View {
        GeometryReader { geo in
            let w = geo.size.width / CGFloat(max(1, values.count))
            let points = values.enumerated().map { n, v in
                CGPoint(x: w * (CGFloat(n) + 0.5), y: 7 + (geo.size.height - 14) * (1 - (v - low) / max(1, high - low)))
            }
            Path { $0.addLines(points) }
                .stroke(Theme.snowBar, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            if points.indices.contains(i) { Circle().fill(.white).frame(width: 13, height: 13).position(points[i]) }
        }
        .frame(height: lineHeight)
    }

    private func spoken(_ b: HourBlock) -> String {
        let snow = b.snow ?? 0
        let what = snow >= 0.05 ? "\(units.amount(b.snow)) snow" : b.isRain ? "rain" : b.snow == nil ? "snow not forecast yet" : "no snow"
        return "\(units.hour(b.start, forecast.timeZone)), \(what), \(units.degrees(b.temperature)), gusts \(units.speed(b.gust))"
    }
}

private struct Footer: View {
    let day: ForecastDay
    let forecast: Forecast
    let units: Units

    var body: some View {
        HStack(spacing: 8) {
            if let level = day.snowLevel {
                item("\(units.height(level)) \(units.heightUnit)", "Snow level")
            }
            if let rise = day.sunrise { item(units.clock(rise, forecast.timeZone), "Sunrise") }
            if let set = day.sunset { item(units.clock(set, forecast.timeZone), "Sunset") }
            item(units.clock(forecast.fetchedAt, .current), "Updated")
        }
        .foregroundStyle(Theme.muted)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func item(_ text: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(text).type(15, .semibold).foregroundStyle(.white)
            Text(label).type(13, .regular, .footnote)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("\(label) \(text)")
    }
}

// MARK: - Alerts

/* Opens in place, downward, like NOAA's words do. */
private struct AlertRow: View {
    let alert: NWSAlert
    let forecast: Forecast
    let units: Units
    @State private var isOpen = false

    var body: some View {
        let look = alert.display
        VStack(alignment: .leading, spacing: 0) {
            Button {
                Haptics.expand()
                withAnimation(Motion.unroll) { isOpen.toggle() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: look.symbol).font(.system(size: 18)).foregroundStyle(look.color).frame(width: 26)
                        .accessibilityHidden(true)
                    Text(alert.event).type(17, .semibold).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 54)
            }
            .buttonStyle(PressStyle())
            .accessibilityHint(isOpen ? "Folds the alert away" : "Shows when it ends and the full alert")

            if isOpen {
                if let ends = alert.ends {
                    Label("Until \(when(ends))", systemImage: "clock").type(17, .semibold)
                        .padding(.horizontal, 14).padding(.bottom, 10)
                        .transition(.opacity)
                }
                Text(body(of: alert)).type(17).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.bottom, 16).padding(.top, 2)
                    .transition(.opacity)
            }
        }
        .background(Theme.raised)
        .clipShape(.rect(cornerRadius: 16))
    }

    private func when(_ d: Date) -> String {
        "\(Units.dayName(d, in: forecast, short: false)) \(units.clock(d, forecast.timeZone))"
    }

    /* NOAA hard-wraps alert text at 66 columns. Rejoin the lines, keep the paragraphs. */
    private func body(of a: NWSAlert) -> String {
        a.description.components(separatedBy: "\n\n")
            .map { $0.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "* ", with: "") }
            .joined(separator: "\n\n")
    }
}

private struct StaleNotice: View {
    let forecast: Forecast
    let units: Units
    var body: some View {
        Label("Couldn't update. Showing \(age).", systemImage: "wifi.slash")
            .type(16, .semibold)
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 12)
    }
    private var age: String {
        let m = Int(Date.now.timeIntervalSince(forecast.fetchedAt) / 60)
        if m < 60 { return "a forecast from \(max(m, 1)) min ago" }
        return m < 1440 ? "a forecast from \(m / 60) hr ago" : "a forecast from \(m / 1440) days ago"
    }
}
