/* ForecastBuilder.swift
 * Whiteout Weather
 *
 * Turns NOAA's two products into one Forecast:
 *  - the written day and night forecasts, exactly as shown on forecast.weather.gov
 *  - the numeric grid from api.weather.gov (hourly snow, wind, temperature)
 * Pure functions, no networking, so the whole thing is unit tested.
 */

import Foundation

nonisolated enum ForecastBuilder {

    // Lifts generally run inside these hours. Wind at 11pm does not close a chairlift.
    static let liftHours = 8..<17

    enum BuildError: Error { case noData }

    static func build(grid: GridResponse.Properties, periods: [ForecastPeriod], alerts: [NWSAlert],
                      latitude: Double, longitude: Double, timeZoneID: String,
                      isBackupWording: Bool = false, wordsFetchedAt: Date? = nil, now: Date = .now) throws -> Forecast {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: timeZoneID) ?? .current

        let hours = makeHours(grid)
        let currentHour = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        let ahead = hours.filter { $0.date >= currentHour }
        guard !ahead.isEmpty else { throw BuildError.noData }

        let today = cal.startOfDay(for: now)
        let days = (0..<7).compactMap { offset -> ForecastDay? in
            guard let date = cal.date(byAdding: .day, value: offset, to: today),
                  let next = cal.date(byAdding: .day, value: 1, to: date) else { return nil }
            return makeDay(date: date, next: next, isToday: offset == 0, hours: ahead, periods: periods, trustsRanges: !isBackupWording,
                           latitude: latitude, longitude: longitude, cal: cal)
        }
        guard !days.isEmpty else { throw BuildError.noData }
        return Forecast(latitude: latitude, longitude: longitude, timeZoneID: timeZoneID,
                        fetchedAt: now, hours: ahead, days: days, alerts: alerts,
                        isBackupWording: isBackupWording, wordsFetchedAt: wordsFetchedAt ?? now)
    }

    // MARK: Days

    private static func makeDay(date: Date, next: Date, isToday: Bool, hours: [ForecastHour],
                                periods all: [ForecastPeriod], trustsRanges: Bool, latitude: Double, longitude: Double,
                                cal: Calendar) -> ForecastDay? {
        let own = hours.filter { $0.date >= date && $0.date < next }
        guard !own.isEmpty else { return nil }
        let periods = all.filter { $0.start >= date && $0.start < next }

        // A ski day runs 6am to 6am, so overnight snow counts toward the evening it starts.
        // Anything still falling before 6am today is added to today.
        let sixAM = cal.date(bySettingHour: 6, minute: 0, second: 0, of: date) ?? date
        let nextSix = cal.date(bySettingHour: 6, minute: 0, second: 0, of: next) ?? next
        let from = isToday ? date : sixAM

        let (snow, isEstimate, isMissing) = snowRange(periods: periods, hours: hours, from: from, to: nextSix,
                                                      trustsRanges: trustsRanges)

        let lift = own.filter { liftHours.contains(cal.component(.hour, from: $0.date)) }
        let windy = lift.isEmpty ? own : lift

        let gridTemps = own.map(\.temperature)
        let high = periods.first { $0.isDaytime }?.temperature ?? gridTemps.max()!
        let low = periods.last { !$0.isDaytime }?.temperature ?? gridTemps.min()!
        let lead = periods.first { $0.isDaytime } ?? periods.first
        var condition = lead?.short ?? (own.contains(where: \.isRain) ? "Rain" : "")
        // When the night brings more snow than the day, say so, or the words argue with the number.
        func written(_ p: ForecastPeriod?) -> Double { p.flatMap { SnowText.range(in: $0.text)?.high } ?? 0 }
        if let lead, lead.isDaytime, let night = periods.last(where: { !$0.isDaytime }), written(night) > written(lead), !night.short.isEmpty {
            // "Chance Snow then Heavy Snow" is a mouthful. The end of it is the part that piles up.
            let short = night.short.components(separatedBy: " then ").last ?? night.short
            condition = short + (isToday ? " tonight" : " at night")
        }

        let sun = SolarTimes.compute(date: date, latitude: latitude, longitude: longitude, calendar: cal)

        return ForecastDay(
            date: date,
            snow: snow,
            isEstimate: isEstimate,
            isSnowMissing: isMissing,
            rain: hours.filter { $0.isRain && $0.date >= from && $0.date < nextSix }.map(\.rain).reduce(0, +),
            high: max(high, low),
            low: min(high, low),
            gust: windy.map(\.gust).max() ?? 0,
            isAfterLifts: lift.isEmpty,
            feelsLike: windy.map(\.feelsLike).min() ?? low,
            snowLevel: windy.compactMap(\.snowLevel).max(),
            condition: condition,
            isNightOnly: lead.map { !$0.isDaytime } ?? false,
            periods: periods,
            blocks: makeBlocks(hours.filter { $0.date >= from && $0.date < nextSix }, cal: cal),
            sunrise: sun?.sunrise,
            sunset: sun?.sunset
        )
    }

    /* NOAA's written range wins wherever it exists. Past the first few days NOAA stops
     * writing ranges, so the rest is estimated from its own hourly snow amounts.
     * The data service's ranges are not trusted: they have run 10 inches over both. */
    static func snowRange(periods: [ForecastPeriod], hours: [ForecastHour],
                          from: Date, to: Date, trustsRanges: Bool = true) -> (SnowRange, isEstimate: Bool, isMissing: Bool) {
        func range(_ p: ForecastPeriod) -> SnowRange? { trustsRanges ? SnowText.range(in: p.text) : nil }
        func gridSnow(_ a: Date, _ b: Date) -> Double {
            hours.filter { $0.date >= a && $0.date < b }.compactMap(\.snow).reduce(0, +)
        }
        // NOAA's amounts stop a few days out, sooner than its words do.
        func isBlank(_ a: Date, _ b: Date) -> Bool {
            let span = hours.filter { $0.date >= a && $0.date < b }
            return span.count { $0.snow == nil } * 2 > span.count
        }
        func end(_ i: Int) -> Date { i + 1 < periods.count ? periods[i + 1].start : to }
        let missing = periods.isEmpty ? isBlank(from, to) : periods.enumerated().contains { i, p in
            range(p) == nil && SnowText.expectsSnow(p) && isBlank(p.start, end(i))
        }
        guard periods.contains(where: { range($0) != nil }) else {
            let guess = estimate(gridSnow(from, to))
            return (guess, guess.high > 0, missing)
        }
        var total = SnowRange.none
        var estimated = false
        for (i, period) in periods.enumerated() {
            if let written = range(period) {
                total = total + written
            } else {
                let amount = gridSnow(period.start, end(i))
                // A trace NOAA chose not to mention is not worth calling an estimate.
                if amount >= 0.5 { total = total + estimate(amount); estimated = true }
            }
        }
        return (total, estimated, missing)
    }

    static func estimate(_ inches: Double) -> SnowRange {
        if inches >= 0.5 { return SnowRange(low: (inches * 0.7).rounded(.down), high: (inches * 1.35).rounded(.up)) }
        if inches >= 0.1 { return SnowRange(low: 0, high: 0.5) }
        return .none
    }

    private static func makeBlocks(_ hours: [ForecastHour], cal: Calendar) -> [HourBlock] {
        // Keyed by date as well as hour, because the table runs past midnight to match the snow total.
        Dictionary(grouping: hours) {
            cal.startOfDay(for: $0.date).addingTimeInterval(Double(cal.component(.hour, from: $0.date) / 3) * 10_800)
        }
            .sorted { $0.key < $1.key }
            .map { _, h in
                HourBlock(start: h[0].date, temperature: h[0].temperature,
                          snow: h.allSatisfy { $0.snow == nil } ? nil : h.compactMap(\.snow).reduce(0, +), gust: h.map(\.gust).max() ?? 0,
                          isRain: h.contains(where: \.isRain))
            }
    }

    // MARK: Grid → hours

    private static func makeHours(_ g: GridResponse.Properties) -> [ForecastHour] {
        let temp = expand(g.temperature) { $0 * 9 / 5 + 32 }
        let feels = expand(g.apparentTemperature) { $0 * 9 / 5 + 32 }
        let gust = expand(g.windGust) { $0 * 0.621371 }
        let wind = expand(g.windSpeed) { $0 * 0.621371 }
        let snow = expand(g.snowfallAmount, spread: true) { $0 / 25.4 }
        let liquid = expand(g.quantitativePrecipitation, spread: true) { $0 / 25.4 }
        let level = expand(g.snowLevel) { $0 * 3.28084 }
        var rain: Set<Date> = []
        for entry in g.weather?.values ?? [] {
            guard let (start, count) = ISODuration.parse(entry.validTime),
                  entry.value.contains(where: \.isRain) else { continue }
            for i in 0..<count { rain.insert(start.addingTimeInterval(Double(i) * 3600)) }
        }
        return temp.keys.sorted().map { t in
            ForecastHour(date: t, temperature: temp[t]!, feelsLike: feels[t] ?? temp[t]!,
                         gust: max(gust[t] ?? 0, wind[t] ?? 0), snow: snow[t],
                         liquid: liquid[t] ?? 0, isRain: rain.contains(t), snowLevel: level[t])
        }
    }

    /* NOAA gives one value for a span of hours. Amounts are shared across the span, readings repeat. */
    private static func expand(_ layer: GridResponse.Layer?, spread: Bool = false,
                               _ convert: (Double) -> Double) -> [Date: Double] {
        var out: [Date: Double] = [:]
        for entry in layer?.values ?? [] {
            guard let value = entry.value, let (start, count) = ISODuration.parse(entry.validTime) else { continue }
            let v = convert(value) / (spread ? Double(count) : 1)
            for i in 0..<count { out[start.addingTimeInterval(Double(i) * 3600)] = v }
        }
        return out
    }
}

// MARK: - Snow wording

nonisolated enum SnowText {
    static func expectsSnow(_ p: ForecastPeriod) -> Bool {
        (p.short + " " + p.text).lowercased().replacingOccurrences(of: "no snow", with: "").contains("snow")
    }

    /* Reads the accumulation sentence out of a NOAA forecast.
     * nil means NOAA did not mention accumulation at all. */
    static func range(in text: String) -> SnowRange? {
        let sentences = text.lowercased().split(separator: ".")
        guard let s = sentences.first(where: { $0.contains("accumulation") && !$0.contains("ice accumulation") }) else { return nil }
        if s.contains("little or no") || s.contains("no snow") { return SnowRange.none }
        if s.firstMatch(of: /less than (?:a |one )?half/) != nil { return SnowRange(low: 0, high: 0.5) }
        if s.firstMatch(of: /less than (?:one|an|1) inch/) != nil { return SnowRange(low: 0, high: 1) }
        if let m = s.firstMatch(of: /(\d+) to (\d+) inch/), let a = Double(m.1), let b = Double(m.2) {
            return SnowRange(low: a, high: b)
        }
        if s.firstMatch(of: /(?:around|about|up to) (?:one|an|1) inch/) != nil { return SnowRange(low: 1, high: 1) }
        if s.firstMatch(of: /around a half/) != nil { return SnowRange(low: 0, high: 0.5) }
        if let m = s.firstMatch(of: /(?:around|about|up to) (\d+) inch/), let a = Double(m.1) {
            return SnowRange(low: a, high: a)
        }
        return nil
    }
}

// MARK: - Time spans

nonisolated enum ISODuration {
    /* Parses "2026-12-19T12:00:00+00:00/P1DT6H" into a start and a number of whole hours. */
    static func parse(_ s: String) -> (Date, Int)? {
        let parts = s.split(separator: "/")
        guard parts.count == 2, let start = date(parts[0]) else { return nil }
        var hours = 0, number = 0, inTime = false
        for c in parts[1] {
            switch c {
            case "T": inTime = true
            case "D": hours += number * 24; number = 0
            case "H": hours += number; number = 0
            case "M" where inTime: number = 0
            default: if let d = c.wholeNumberValue { number = number * 10 + d }
            }
        }
        return (start, max(1, hours))
    }

    /* Hand-rolled because ISO8601DateFormatter is the slowest part of reading a grid. */
    static func date(_ s: Substring) -> Date? {
        let u = Array(s.utf8)
        guard u.count >= 19 else { return nil }
        func n(_ i: Int, _ len: Int) -> Int? {
            var v = 0
            for k in i..<(i + len) {
                guard u[k] >= 48, u[k] <= 57 else { return nil }
                v = v * 10 + Int(u[k] - 48)
            }
            return v
        }
        guard let y = n(0, 4), let mo = n(5, 2), let d = n(8, 2),
              let h = n(11, 2), let mi = n(14, 2), let sec = n(17, 2) else { return nil }
        var offset = 0
        if u.count >= 25, u[19] == 43 || u[19] == 45, let oh = n(20, 2), let om = n(23, 2) {
            offset = (oh * 3600 + om * 60) * (u[19] == 45 ? -1 : 1)
        }
        // Days since 1970 (Howard Hinnant's civil calendar algorithm).
        let yy = mo <= 2 ? y - 1 : y
        let era = yy / 400, yoe = yy - era * 400
        let doy = (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let epochDays = era * 146097 + doe - 719468
        return Date(timeIntervalSince1970: Double(epochDays * 86400 + h * 3600 + mi * 60 + sec - offset))
    }
}

// MARK: - Sun

nonisolated enum SolarTimes {
    /* Sunrise and sunset from the standard solar equations, good to about a minute or two. */
    static func compute(date: Date, latitude: Double, longitude: Double,
                        calendar: Calendar) -> (sunrise: Date, sunset: Date)? {
        guard let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) else { return nil }
        let rad = Double.pi / 180
        let n = ((noon.timeIntervalSince1970 / 86400 + 2440587.5) - 2451545.0 + 0.0008 + longitude / 360).rounded()
        let meanNoon = n - longitude / 360
        let m = (357.5291 + 0.98560028 * meanNoon).truncatingRemainder(dividingBy: 360)
        let c = 1.9148 * sin(m * rad) + 0.02 * sin(2 * m * rad) + 0.0003 * sin(3 * m * rad)
        let l = (m + c + 180 + 102.9372).truncatingRemainder(dividingBy: 360)
        let transit = 2451545.0 + meanNoon + 0.0053 * sin(m * rad) - 0.0069 * sin(2 * l * rad)
        let decl = asin(sin(l * rad) * sin(23.4397 * rad))
        let cosH = (sin(-0.833 * rad) - sin(latitude * rad) * sin(decl)) / (cos(latitude * rad) * cos(decl))
        guard abs(cosH) <= 1 else { return nil }
        let half = acos(cosH) / rad / 360
        func day(_ j: Double) -> Date { Date(timeIntervalSince1970: (j - 2440587.5) * 86400) }
        return (day(transit - half), day(transit + half))
    }
}
