/* BoardView.swift
 * Whiteout Weather
 *
 * One day. NOAA's first sentence and the snow stand alone on black, and the rest of the day is on one sheet below.
 * The week is the snowbank under it, along the top of the bar.
 */

import SwiftUI

struct BoardView: View {
    let app: AppState
    let place: Place
    let forecast: Forecast
    let days: [ForecastDay]
    let minHeight: CGFloat

    var body: some View {
        let day = days[min(app.dayIndex, days.count - 1)]
        let u = app.units
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ResortHeader(app: app, place: place, days: days)
                if place.error != nil { StaleNotice(forecast: forecast, units: u) }
                Hero(day: day, forecast: forecast, units: u)
            }
            .padding(.horizontal, Theme.margin)
            .readableWidth()

            VStack(alignment: .leading, spacing: 0) {
                Conditions(day: day, units: u, scale: TempBar.scale(days), hasWindHold: place.hasWindHoldRisk(day))
                Rule().padding(.vertical, 16)
                alerts(day, u)
                Words(day: day, isMetric: u.isMetric, isBackup: forecast.isBackupWording == true)
                if !day.blocks.isEmpty {
                    Rule().padding(.vertical, 20)
                    Text("Hourly").type(17, .bold).accessibilityAddTraits(.isHeader).padding(.bottom, 4)
                    HourGraphs(day: day, forecast: forecast, units: u).id(day.date)
                }
                Footer(day: day, forecast: forecast, units: u).padding(.top, 22)
                if day.id == days.first?.id { Source(forecast: forecast).padding(.top, 22) }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 18)
            .padding(.bottom, 32)
            .readableWidth()
            .frame(maxHeight: .infinity, alignment: .top)
            .background {
                // Runs on below, so pulling past the end never shows where it stops.
                UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous)
                    .fill(Theme.sheet).padding(.bottom, -800)
            }
            .padding(.top, 14)
        }
        .frame(minHeight: minHeight, alignment: .top)
    }

    @ViewBuilder private func alerts(_ day: ForecastDay, _ u: Units) -> some View {
        let active = forecast.alerts(on: day)
        if !active.isEmpty || !forecast.didCheckAlerts {
            VStack(spacing: 10) {
                if !forecast.didCheckAlerts {
                    Label("Couldn't check for new alerts", systemImage: "exclamationmark.triangle")
                        .type(16, .semibold).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(active) { AlertPanel(alert: $0, forecast: forecast, units: u) }
            }
            .padding(.bottom, 18)
        }
    }
}

private struct Rule: View {
    var body: some View { Color.white.opacity(0.1).frame(height: 1) }
}

// MARK: - Whose forecast

/* The resort and its week's total. Touch it and the week comes up, the same as pulling the bar. */
struct ResortHeader: View {
    let app: AppState
    let place: Place
    let days: [ForecastDay]

    var body: some View {
        Button { if !days.isEmpty { app.setWeek(open: !app.weekIsOpen) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if place.isCurrent { Image(systemName: "location.fill").font(.system(size: 16, weight: .bold)) }
                Text(place.isCurrent && !place.name.isEmpty ? place.name : place.title)
                    .type(22, .bold, .title2).tracking(-0.3)
                Spacer(minLength: 8)
                if !days.isEmpty {
                    Text("\(app.units.total(days)) week").type(16, .medium).foregroundStyle(Theme.muted.opacity(0.8)).layoutPriority(1)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(minHeight: 48)
        }
        .buttonStyle(PressStyle(look: .row))
        .accessibilityLabel(spoken)
        .accessibilityHint(days.isEmpty ? "" : "Raises the week")
    }

    private var spoken: String {
        var parts = [place.title]
        if place.isCurrent, !place.name.isEmpty { parts.append(place.name) }
        if !days.isEmpty { parts.append("\(app.units.spokenTotal(days)) this week") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - The one big thing

private struct Hero: View {
    let day: ForecastDay
    let forecast: Forecast
    let units: Units

    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 56
    @ScaledMetric(relativeTo: .title3) private var iconSize: CGFloat = 24

    var body: some View {
        let isToday = forecast.calendar.isDateInToday(day.date)
        let sky = SkySymbol.verdict(day, isToday: isToday)
        let now = isToday ? forecast.current().map { "\(units.degrees($0.temperature)) now" } : nil
        let lead = day.periods.first.map { Prose.split($0.text).lead } ?? sky.words
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                // Never cut short: a long first sentence gets smaller type instead.
                Text(lead).type(lead.count > 70 ? 18 : 20, .semibold, .title3)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: sky.symbol).font(.system(size: min(iconSize, 32))).symbolRenderingMode(.multicolor)
                    .accessibilityLabel(day.condition)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                // No snow coming: a big blue 0 says nothing. The day's high takes its place, in white.
                let isDry = day.snow.high <= 0
                Group {
                    if isDry {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(units.degrees(day.high)).font(.system(size: min(size, 66), weight: .heavy)).tracking(-3)
                                .foregroundStyle(.white)
                            Text("high, no new snow").type(17, .medium).foregroundStyle(Theme.muted)
                        }
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(units.snow(day) + (units.isMetric ? "" : "″"))
                                .font(.system(size: min(size, 66), weight: .heavy)).tracking(-3)
                            if units.isMetric { Text("cm").type(26, .bold, .title) }
                        }
                    }
                }
                .settles(on: "\(day.id)\(units.snow(day))\(units.degrees(day.high))")
                // Rain on the mountain matters as much as snow, so it shows up whenever there is any.
                Spacer(minLength: 8)
                if day.rain >= 0.05 {
                    Label(units.rain(day.rain), systemImage: "drop.fill").type(18, .semibold).foregroundStyle(.white)
                        .padding(.trailing, 8)
                }
                // The only temperature up here, and it says which one it is.
                if let now { Text(now).type(17, .medium).foregroundStyle(Theme.muted) }
            }
            .foregroundStyle(Theme.snow)
            .lineLimit(1).minimumScaleFactor(0.5)
            .padding(.top, 2)
            .accessibilityElement()
            .accessibilityLabel((day.snow.high <= 0 ? "High \(units.degrees(day.high)), no new snow" : units.spoken(day)) + (day.rain >= 0.05 ? ", \(units.rain(day.rain)) of rain" : "") + (now.map { ", \($0)" } ?? ""))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Conditions

/* The day's low to high on the week's scale, and how it feels. Gusts get the right edge, and turn red for a wind hold. */
private struct Conditions: View {
    let day: ForecastDay
    let units: Units
    let scale: ClosedRange<Double>
    let hasWindHold: Bool

    var body: some View {
        let u = units
        let gustColor = hasWindHold ? Theme.warning : .white
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Text(u.degrees(day.low)).settles(on: u.degrees(day.low))
                    TempBar(low: day.low, high: day.high, scale: scale)
                    Text(u.degrees(day.high)).settles(on: u.degrees(day.high), alignment: .trailing)
                }
                .font(.system(size: 24, weight: .semibold))
                Text("feels like \(u.degrees(day.feelsLike))").type(15).foregroundStyle(Theme.muted)
                    .settles(on: u.degrees(day.feelsLike))
            }
            .accessibilityElement()
            .accessibilityLabel("Low \(u.degrees(day.low)), high \(u.degrees(day.high)), feels like \(u.degrees(day.feelsLike))")
            .layoutPriority(1)

            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: "wind").font(.system(size: 18, weight: .semibold))
                    Text(u.speed(day.gust)).font(.system(size: 24, weight: .semibold)).settles(on: u.speed(day.gust), alignment: .trailing)
                }
                Text("\(u.speedUnit) gusts").type(15)
            }
            .foregroundStyle(gustColor)
            .frame(minWidth: 96, alignment: .trailing)
            .accessibilityElement()
            .accessibilityLabel("Gusts \(u.speed(day.gust)) \(u.speedUnit)\(hasWindHold ? ", wind hold risk" : "")")
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/* Where the forecast comes from, said once, at the end of Today. */
private struct Source: View {
    let forecast: Forecast

    var body: some View {
        let estimated = forecast.days.contains(where: \.isEstimate)
        Text("Forecast from NOAA's National Weather Service." + (estimated ? " Snow for days NOAA hasn't written up yet is worked out from its hourly amounts." : ""))
            .type(13, .regular, .footnote).foregroundStyle(Theme.faint)
            .frame(maxWidth: .infinity, alignment: .center)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - NOAA's words

/* Day and night, word for word. The day's first sentence is already the headline, so this goes on from there. */
private struct Words: View {
    let day: ForecastDay
    let isMetric: Bool
    let isBackup: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(day.periods.enumerated()), id: \.element.id) { i, p in
                let text = i == 0 ? Prose.split(p.text).rest : p.text
                if !text.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        if i > 0 { Text(p.name).type(16, .semibold).foregroundStyle(Theme.muted).accessibilityAddTraits(.isHeader) }
                        Text(marked(text)).type(18).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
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

    /* The snow amount is the part people look for. Backup amounts aren't trusted, so they aren't lit. */
    private func marked(_ text: String) -> AttributedString {
        var a = AttributedString(text)
        guard !isBackup, text.contains("snow"),
              let found = text.firstMatch(of: /(\d+ to \d+|around (an|one|\d+)|less than (a half|half an|one|an)) inch(es)?/),
              let range = a.range(of: String(found.0)) else { return a }
        a[range].foregroundColor = Theme.snow
        a[range].inlinePresentationIntent = .stronglyEmphasized
        return a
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
            Text(value).type(18, .bold).settles(on: value, alignment: .trailing)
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

/* Its own red panel on the sheet. Open, all of NOAA's warning is inside the red and nothing else is. */
private struct AlertPanel: View {
    let alert: NWSAlert
    let forecast: Forecast
    let units: Units
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                Haptics.expand()
                withAnimation(Motion.unroll) { isOpen.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: alert.display.symbol).font(.system(size: 17)).frame(width: 24)
                        .accessibilityHidden(true)
                    Text(alert.event).type(17, .semibold).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 14, weight: .bold)).opacity(0.8)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 52)
            }
            .buttonStyle(PressStyle())
            .accessibilityValue(isOpen ? "Open" : "Closed")
            .accessibilityHint(isOpen ? "Folds the alert away" : "Shows when it ends and the full alert")

            if isOpen {
                VStack(alignment: .leading, spacing: 14) {
                    if let ends = alert.ends {
                        Label("Until \(when(ends))", systemImage: "clock").type(17, .semibold)
                    }
                    ForEach(Array(Prose.sections(ofAlert: alert.description).enumerated()), id: \.offset) { _, part in
                        VStack(alignment: .leading, spacing: 2) {
                            if let title = part.title { Text(title).type(17, .bold).accessibilityAddTraits(.isHeader) }
                            if !part.text.isEmpty {
                                Text(part.text).type(17).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 18)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.alert)
        .clipShape(.rect(cornerRadius: 16))
    }

    private func when(_ d: Date) -> String {
        "\(Units.dayName(d, in: forecast, short: false)) \(units.clock(d, forecast.timeZone))"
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
