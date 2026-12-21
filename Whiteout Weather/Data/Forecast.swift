/* Forecast.swift
 * Whiteout Weather
 *
 * The one forecast model used by the app, the cache and the widgets.
 * Stored in US units (°F, mph, inches, feet). Converted only for display.
 */

import Foundation

nonisolated struct SnowRange: Codable, Sendable, Equatable {
    var low: Double
    var high: Double

    static let none = SnowRange(low: 0, high: 0)
    static func + (a: SnowRange, b: SnowRange) -> SnowRange {
        SnowRange(low: a.low + b.low, high: a.high + b.high)
    }
}

/* One written NOAA forecast, such as "Sunday Night". */
nonisolated struct ForecastPeriod: Codable, Sendable, Equatable, Identifiable {
    var name: String
    var start: Date
    var isDaytime: Bool
    var temperature: Double?
    var short: String
    var text: String
    var id: Date { start }
}

nonisolated struct ForecastHour: Codable, Sendable, Equatable {
    var date: Date
    var temperature: Double
    var feelsLike: Double
    var gust: Double
    var snow: Double?               // nil where NOAA's amounts haven't reached yet
    var liquid: Double
    var isRain: Bool
    var snowLevel: Double?

    /* In a mixed hour the liquid total includes the snow, at about ten to one. */
    var rain: Double { max(0, liquid - (snow ?? 0) / 10) }
}

/* Three hours at a time, which is how the hourly table reads. */
nonisolated struct HourBlock: Codable, Sendable, Equatable, Identifiable {
    var start: Date
    var temperature: Double
    var snow: Double?
    var gust: Double
    var isRain: Bool
    var id: Date { start }
}

nonisolated struct ForecastDay: Codable, Sendable, Equatable, Identifiable {
    var date: Date                  // midnight, in the location's time zone
    var snow: SnowRange             // this day plus its night
    var isEstimate: Bool            // true when NOAA has not written the range yet
    var isSnowMissing: Bool         // NOAA expects snow but hasn't said how much for all of it
    var rain: Double
    var high: Double
    var low: Double
    var gust: Double                // strongest while lifts run
    var isAfterLifts: Bool          // today, once lifts have closed: gust is tonight's
    var feelsLike: Double           // coldest while lifts run
    var snowLevel: Double?
    var condition: String
    var isNightOnly: Bool
    var periods: [ForecastPeriod]
    var blocks: [HourBlock]
    var sunrise: Date?
    var sunset: Date?
    var id: Date { date }

    /* The gust speed at which lifts commonly start going on hold.
     * A rule of thumb, not a NOAA or resort figure. */
    static let windHoldGust: Double = 45
    var hasWindHoldRisk: Bool { !isAfterLifts && gust.rounded() >= Self.windHoldGust }
}

nonisolated struct Forecast: Codable, Sendable, Equatable {
    var latitude: Double
    var longitude: Double
    var timeZoneID: String
    var fetchedAt: Date
    var hours: [ForecastHour]
    var days: [ForecastDay]
    var alerts: [NWSAlert]
    // True when the words came from NOAA's data service, whose snow ranges can run far above its own numbers.
    var isBackupWording: Bool?
    var wordsFetchedAt: Date?
    var didCheckAlerts = true       // false when NOAA's alerts didn't answer

    var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }

    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }

    /* Drops days that have already passed, so a saved forecast never calls yesterday "Today". */
    func upcoming(from now: Date = .now) -> [ForecastDay] {
        let today = calendar.startOfDay(for: now)
        return days.filter { $0.date >= today }
    }

    func current(at now: Date = .now) -> ForecastHour? {
        hours.last { $0.date <= now && now.timeIntervalSince($0.date) < 3600 }
    }

    func activeAlerts(at now: Date = .now) -> [NWSAlert] {
        alerts.filter { $0.ends.map { $0 > now } ?? true }
    }

    /* The ones still in effect on this day. A warning that ends Sunday says nothing about Tuesday. */
    func alerts(on day: ForecastDay, at now: Date = .now) -> [NWSAlert] {
        activeAlerts(at: now).filter { $0.ends.map { $0 > day.date } ?? true }
    }

    /* The website's words, if they are recent enough to stand in when it doesn't answer. */
    func reusableWords(at now: Date = .now) -> [ForecastPeriod]? {
        guard isBackupWording == false, let wordsFetchedAt, now.timeIntervalSince(wordsFetchedAt) < 6 * 3600 else { return nil }
        let all = days.flatMap(\.periods)
        // A period is over once the next one starts.
        let current = all.enumerated().filter { i, _ in i + 1 >= all.count || all[i + 1].start > now }.map(\.element)
        return current.isEmpty ? nil : current
    }

    /* nil means the alerts couldn't be checked. The old ones stay: a warning never vanishes by accident. */
    func adding(_ new: [NWSAlert]?) -> Forecast {
        var f = self
        if let new { f.alerts = new }
        f.didCheckAlerts = new != nil
        return f
    }

    /* Backup words are replaced as soon as the website answers again. */
    func isStale(at now: Date = .now) -> Bool {
        now.timeIntervalSince(fetchedAt) > (isBackupWording == false ? 15 * 60 : 60)
    }
}

// MARK: - Week summary

nonisolated struct WeekSummary: Sendable {
    var total: SnowRange
    var hasEstimate: Bool
    var snowiest: ForecastDay?
    var averageHigh: Double
    var averageLow: Double
    var missing: [ForecastDay]      // days whose snow the total leaves out, all or in part
    var windiest: ForecastDay
    var coldest: ForecastDay

    init?(_ days: [ForecastDay]) {
        guard let first = days.first else { return nil }
        total = days.reduce(.none) { $0 + $1.snow }
        hasEstimate = days.contains { $0.isEstimate }
        let snowy = days.filter { $0.snow.high > 0 }
        // Ties go to the earlier day.
        func most(_ list: [ForecastDay]) -> ForecastDay? {
            list.reduce(nil as ForecastDay?) { best, day in
                guard let best else { return day }
                return day.snow.low + day.snow.high > best.snow.low + best.snow.high ? day : best
            }
        }
        snowiest = most(snowy)
        averageHigh = days.map(\.high).reduce(0, +) / Double(days.count)
        averageLow = days.map(\.low).reduce(0, +) / Double(days.count)
        missing = days.filter(\.isSnowMissing)
        let skiing = days.filter { !$0.isAfterLifts }
        windiest = skiing.reduce(skiing.first ?? first) { $1.gust > $0.gust ? $1 : $0 }
        coldest = days.reduce(first) { $1.feelsLike < $0.feelsLike ? $1 : $0 }
    }
}
