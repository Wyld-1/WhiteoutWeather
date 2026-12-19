/* WhiteoutWeatherWidgets.swift
 * Whiteout Weather, widget extension
 *
 * The board in miniature. Reads the same saved forecasts as the app, and fetches its own
 * when they get old.
 */

import WidgetKit
import SwiftUI
import CoreLocation

struct WeatherEntry: TimelineEntry {
    let date: Date
    let id: String
    let name: String
    let forecast: Forecast?
    let units: Units
}

struct Provider: AppIntentTimelineProvider {
    private static let maxAge: TimeInterval = 20 * 60

    func placeholder(in context: Context) -> WeatherEntry {
        WeatherEntry(date: .now, id: "current", name: "Crystal Mountain", forecast: .sample, units: Units())
    }

    func snapshot(for configuration: ConfigurationAppIntent, in context: Context) async -> WeatherEntry {
        let entry = await entry(for: configuration.location?.id ?? "current")
        return context.isPreview && entry.forecast == nil ? placeholder(in: context) : entry
    }

    func timeline(for configuration: ConfigurationAppIntent, in context: Context) async -> Timeline<WeatherEntry> {
        let first = await entry(for: configuration.location?.id ?? "current")
        guard let forecast = first.forecast else {
            return Timeline(entries: [first], policy: .after(.now.addingTimeInterval(10 * 60)))
        }
        // The current temperature comes from the hourly forecast, so it can advance without a fetch.
        let next = (1...3).map { i in
            let hour = (Date.now.timeIntervalSince1970 / 3600).rounded(.down) + Double(i)
            return WeatherEntry(date: Date(timeIntervalSince1970: hour * 3600), id: first.id, name: first.name,
                                forecast: forecast, units: first.units)
        }
        return Timeline(entries: [first] + next, policy: .after(.now.addingTimeInterval(30 * 60)))
    }

    private func entry(for id: String) async -> WeatherEntry {
        var place = PlaceRegistry.coordinate(id)
        if place == nil, id == "current" {
            // First run, before the app has saved anything.
            let m = CLLocationManager()
            if [.authorizedWhenInUse, .authorizedAlways].contains(m.authorizationStatus), let c = m.location?.coordinate {
                place = (c.latitude, c.longitude)
                PlaceRegistry.writeCurrent(latitude: c.latitude, longitude: c.longitude)
            }
        }
        // A removed resort has no coordinates, and its last forecast should not linger.
        var forecast = place.flatMap { ForecastCache.load(id, near: $0.latitude, $0.longitude) }
        if let place {
            let moved = forecast.map { abs($0.latitude - place.latitude) > 0.02 || abs($0.longitude - place.longitude) > 0.02 } ?? true
            let old = forecast.map { Date.now.timeIntervalSince($0.fetchedAt) > Self.maxAge } ?? true
            if moved || old, let fresh = try? await NOAAClient.shared.forecast(latitude: place.latitude, longitude: place.longitude,
                                                                                     previous: forecast) {
                forecast = fresh
                ForecastCache.save(fresh, id: id)
            }
        }
        return WeatherEntry(date: .now, id: id, name: PlaceRegistry.name(id) ?? (id == "current" ? "My location" : ""),
                            forecast: forecast, units: AppSettings.sharedUnits())
    }
}

struct WhiteoutWeatherWidgets: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "WhiteoutWeatherWidgets", intent: ConfigurationAppIntent.self, provider: Provider()) { entry in
            WidgetEntryView(entry: entry)
                .containerBackground(Theme.board, for: .widget)
                .environment(\.colorScheme, .dark)
        }
        .configurationDisplayName("Snow this week")
        .description("New snow for one resort, day by day.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: - Views

struct WidgetEntryView: View {
    let entry: WeatherEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let f = entry.forecast, let today = f.upcoming(from: entry.date).first {
                let days = f.upcoming(from: entry.date)
                switch family {
                case .accessoryCircular:    Circular(today: today, units: entry.units)
                case .accessoryRectangular: Rectangular(entry: entry, today: today, days: days)
                case .systemMedium:
                    HStack(alignment: .top, spacing: 16) {
                        Panel(entry: entry, forecast: f, today: today, days: days).frame(width: 132)
                        Words(day: today)
                    }
                default: Panel(entry: entry, forecast: f, today: today, days: days)
                }
            } else if family == .accessoryCircular {
                Image(systemName: "snowflake")
            } else {
                Text(entry.name.isEmpty ? "This resort was removed. Edit the widget to pick another." : "Open Whiteout to load the forecast").font(.system(size: 15, weight: .semibold))
            }
        }
        .foregroundStyle(.white)
        .widgetURL(URL(string: "wildcat-weather://location/\(entry.id)"))
    }
}

private struct Panel: View {
    let entry: WeatherEntry
    let forecast: Forecast
    let today: ForecastDay
    let days: [ForecastDay]

    var body: some View {
        let u = entry.units
        let top = max(8, days.map(\.snow.high).max() ?? 0)
        let alert = forecast.activeAlerts(at: entry.date).first?.display
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                if entry.id == "current" { Image(systemName: "location.fill").font(.system(size: 10)) }
                Text(entry.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if let alert { Image(systemName: alert.symbol).font(.system(size: 14)).foregroundStyle(alert.color) }
            }
            .foregroundStyle(Theme.muted)
            Text(u.snowWithUnit(today))
                .font(.system(size: 40, weight: .heavy)).tracking(-1.5)
                .lineLimit(1).minimumScaleFactor(0.5)
            Text([forecast.current(at: entry.date).map { "\(u.degrees($0.temperature)) now" }, "gusts \(u.speed(today.gust))"]
                .compactMap(\.self).joined(separator: ", "))
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted)
                .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 6)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(i == 0 ? .white : d.isEstimate ? Theme.estimate : Theme.snow)
                            .frame(height: max(2, 34 * d.snow.high / top))
                        Text(Units.dayName(d.date, in: forecast, short: true, now: .distantPast).prefix(1))
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(i == 0 ? .white : Theme.muted)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(entry.name), \(u.spoken(today)) today, gusts \(u.speed(today.gust)) \(u.speedUnit)")
    }
}

private struct Words: View {
    let day: ForecastDay
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let p = day.periods.first {
                Text(p.name).font(.system(size: 13, weight: .bold))
                Text(p.text).font(.system(size: 13)).foregroundStyle(Color(hex: 0xE8EDF0)).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Circular: View {
    let today: ForecastDay
    let units: Units
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "snowflake").font(.system(size: 13, weight: .semibold))
                Text(units.snow(today)).font(.system(size: 18, weight: .heavy))
                    .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 4)
                Text(units.isMetric ? "cm" : "in").font(.system(size: 10, weight: .semibold))
            }
        }
        .accessibilityElement().accessibilityLabel(units.spoken(today) + " today")
    }
}

private struct Rectangular: View {
    let entry: WeatherEntry
    let today: ForecastDay
    let days: [ForecastDay]
    var body: some View {
        let u = entry.units
        VStack(alignment: .leading, spacing: 0) {
            Text(entry.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            Text("\(u.snowWithUnit(today)) today").font(.system(size: 20, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            Text("\(u.total(days)) this week").font(.system(size: 14))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Gallery sample

extension Forecast {
    static var sample: Forecast {
        let cal = Calendar.current, today = cal.startOfDay(for: .now)
        let snow: [(Double, Double)] = [(5, 9), (17, 27), (2, 5), (0, 0), (4, 9), (4, 10), (1, 4)]
        let days = snow.enumerated().map { i, s in
            let date = cal.date(byAdding: .day, value: i, to: today)!
            return ForecastDay(date: date, snow: SnowRange(low: s.0, high: s.1), isEstimate: i > 3, isSnowMissing: false, rain: 0,
                               high: 23, low: 18, gust: 22, isAfterLifts: false, feelsLike: 9, snowLevel: 2100, condition: "Snow", isNightOnly: false,
                               periods: i > 0 ? [] : [ForecastPeriod(name: "Today", start: date, isDaytime: true, temperature: 23,
                                                                     short: "Snow", text: "Snow, heavy at times. High near 23. New snow accumulation of 5 to 9 inches possible.")],
                               blocks: [], sunrise: nil, sunset: nil)
        }
        let hour = ForecastHour(date: .now, temperature: 22, feelsLike: 12, gust: 18, snow: 0.5, liquid: 0, isRain: false, snowLevel: 2100)
        return Forecast(latitude: 0, longitude: 0, timeZoneID: TimeZone.current.identifier, fetchedAt: .now,
                        hours: [hour], days: days, alerts: [])
    }
}
