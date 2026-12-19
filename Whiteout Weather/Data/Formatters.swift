/* Formatters.swift
 * Whiteout Weather
 *
 * Every number on screen is written here, so the board, Home, the week panel
 * and the widgets can never disagree.
 */

import Foundation

nonisolated struct Units: Equatable, Sendable {
    var isMetric = false
    var is24Hour = false

    // MARK: Snow

    var snowUnit: String { isMetric ? " cm" : "″" }

    private func depth(_ inches: Double) -> Double { isMetric ? inches * 2.54 : inches }

    /* "17–27", "<1", "0" */
    func range(_ r: SnowRange) -> String {
        guard r.high > 0 else { return "0" }
        let low = depth(r.low).rounded(), high = depth(r.high).rounded()
        if r.low < 1, r.high <= 1 { return isMetric && high > 1 ? "0–\(Int(high))" : "<1" }
        return low == high ? "\(Int(high))" : "\(Int(low))–\(Int(high))"
    }

    func rangeWithUnit(_ r: SnowRange) -> String { range(r) + snowUnit }

    /* A day whose snow NOAA hasn't measured out yet is a dash, never a zero. */
    func snow(_ d: ForecastDay) -> String { d.isSnowMissing && d.snow.high == 0 ? "–" : range(d.snow) }
    func snowWithUnit(_ d: ForecastDay) -> String { d.isSnowMissing && d.snow.high == 0 ? "–" : rangeWithUnit(d.snow) }

    /* "3–8″", or "3–8″+" when there is snow coming that NOAA hasn't measured out yet. */
    func total(_ days: [ForecastDay]) -> String {
        let sum = days.reduce(SnowRange.none) { $0 + $1.snow }
        guard days.contains(where: \.isSnowMissing) else { return rangeWithUnit(sum) }
        return sum.high == 0 ? "–" : rangeWithUnit(sum) + "+"
    }
    func spokenTotal(_ days: [ForecastDay]) -> String {
        let sum = days.reduce(SnowRange.none) { $0 + $1.snow }
        guard days.contains(where: \.isSnowMissing) else { return spoken(sum) }
        return sum.high == 0 ? "snow amount not forecast yet" : "at least " + spoken(sum)
    }
    func spoken(_ d: ForecastDay) -> String {
        d.isSnowMissing && d.snow.high == 0 ? "snow amount not forecast yet" : spoken(d.snow)
    }

    func spoken(_ r: SnowRange) -> String {
        let unit = isMetric ? "centimeters" : "inches"
        let text = range(r)
        if text == "0" { return "no new snow" }
        if text == "<1" { return isMetric ? "less than one centimeter of snow" : "less than one inch of snow" }
        return text.replacingOccurrences(of: "–", with: " to ") + " \(unit) of snow"
    }

    func amount(_ inches: Double?) -> String {
        guard let inches else { return "–" }
        guard depth(inches) >= 0.05 else { return "0" }
        return String(format: "%.1f", depth(inches)) + snowUnit
    }

    func rain(_ inches: Double) -> String {
        isMetric ? "\(Int((inches * 25.4).rounded())) mm" : String(format: "%.2f in", inches)
    }

    // MARK: Temperature

    func degrees(_ f: Double) -> String { "\(number(f))°" }

    func span(_ low: Double, _ high: Double) -> String {
        let a = number(low), b = number(high)
        if a == b { return "\(a)°" }
        return a.hasPrefix("−") || b.hasPrefix("−") ? "\(a) to \(b)°" : "\(a)–\(b)°"
    }

    private func number(_ f: Double) -> String {
        let v = Int((isMetric ? (f - 32) * 5 / 9 : f).rounded())
        return v < 0 ? "−\(-v)" : "\(v)"
    }

    // MARK: Wind and height

    var speedUnit: String { isMetric ? "km/h" : "mph" }
    func speed(_ mph: Double) -> String { "\(Int((isMetric ? mph * 1.60934 : mph).rounded()))" }

    var heightUnit: String { isMetric ? "m" : "ft" }
    func height(_ feet: Double) -> String {
        let v = isMetric ? feet / 3.28084 : feet
        let step: Double = isMetric ? 50 : 100
        return Int((v / step).rounded() * step).formatted(.number)
    }

    // MARK: Time

    func hour(_ d: Date, _ tz: TimeZone) -> String { Self.format(d, is24Hour ? "HH:mm" : "ha", tz).lowercased() }
    func clock(_ d: Date, _ tz: TimeZone) -> String { Self.format(d, is24Hour ? "HH:mm" : "h:mma", tz).lowercased() }

    static func dayName(_ date: Date, in f: Forecast, short: Bool, now: Date = .now) -> String {
        if f.calendar.isDate(date, inSameDayAs: now) { return "Today" }
        return format(date, short ? "EEE" : "EEEE", f.timeZone)
    }

    // DateFormatter is slow to create and safe to reuse once configured.
    nonisolated(unsafe) private static var formatters: [String: DateFormatter] = [:]
    private static let lock = NSLock()

    private static func format(_ d: Date, _ pattern: String, _ tz: TimeZone) -> String {
        let key = pattern + tz.identifier
        lock.lock(); defer { lock.unlock() }
        if let f = formatters[key] { return f.string(from: d) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = pattern
        f.timeZone = tz
        formatters[key] = f
        return f.string(from: d)
    }
}

// MARK: - Sky symbols

nonisolated enum SkySymbol {
    /* The day in a word or two. A clear day with snow after dark is still a bluebird day. */
    static func verdict(_ d: ForecastDay, isToday: Bool) -> (symbol: String, words: String) {
        let day = d.periods.first { $0.isDaytime }?.short
        let snowyNight = d.condition.hasSuffix("tonight") || d.condition.hasSuffix("at night")
        let main = word(d.condition, snow: d.snow.high, isNight: d.isNightOnly)
        guard snowyNight, let day else { return (name(for: d.condition, isNight: d.isNightOnly), main) }
        let later = isToday ? "tonight" : "at night"
        let daytime = word(day, snow: 0, isNight: false)
        if daytime == "Snow" || daytime == "Mixed" { return (name(for: d.condition, isNight: false), "\(main) \(later)") }
        // Grey all day and then snow: the snow is the story. Sun or rain first is worth saying.
        if daytime == "Cloudy" { return (name(for: d.condition, isNight: false), "\(main) \(later)") }
        let first = daytime == "Mostly sunny" ? "Sunny" : daytime
        let then = main == "Snowstorm" ? "snow" : main.lowercased()
        return (name(for: day, isNight: false), "\(first), \(then) \(later)")
    }

    private static func word(_ condition: String, snow: Double, isNight: Bool) -> String {
        let c = condition.lowercased()
        func has(_ words: String...) -> Bool { words.contains { c.contains($0) } }
        if has("thunder", "t-storm") { return "Thunder" }
        if has("blizzard") { return "Blizzard" }
        if has("freezing", "sleet", "wintry") || c == "ice" { return "Icy" }
        if has("snow", "flurries") {
            if has("rain", "drizzle") { return "Mixed" }
            return snow >= 8 ? "Snowstorm" : "Snow"
        }
        if has("rain", "shower", "drizzle") { return "Rain" }
        if has("smoke", "haze") { return "Smoky" }
        if has("fog") { return "Foggy" }
        if has("mostly sunny") { return "Mostly sunny" }
        if has("partly") { return isNight ? "Some cloud" : "Some sun" }
        if has("cloud", "overcast") { return "Cloudy" }
        if has("sunny", "clear", "fair") { return isNight ? "Clear" : "Bluebird" }
        if has("wind", "breezy", "blustery") { return "Windy" }
        return condition
    }

    /* SF Symbol for a NOAA short forecast. The worst weather in the phrase wins. */
    static func name(for condition: String, isNight: Bool) -> String {
        let c = condition.lowercased()
        func has(_ words: String...) -> Bool { words.contains { c.contains($0) } }
        if has("thunder", "t-storm") { return "cloud.bolt.rain.fill" }
        if has("blizzard", "blowing snow") { return "wind.snow" }
        if has("freezing", "sleet", "ice", "wintry") { return "cloud.sleet.fill" }
        if has("snow", "flurries"), has("rain", "showers and snow", "drizzle") { return "cloud.sleet.fill" }
        if has("snow", "flurries") { return "cloud.snow.fill" }
        if has("heavy rain") { return "cloud.heavyrain.fill" }
        if has("drizzle") { return "cloud.drizzle.fill" }
        if has("rain", "shower") { return "cloud.rain.fill" }
        if has("smoke", "haze") { return "smoke.fill" }
        if has("fog") { return "cloud.fog.fill" }
        if has("mostly cloudy", "overcast") || c == "cloudy" { return "cloud.fill" }
        if has("partly", "mostly sunny", "mostly clear", "increasing", "decreasing", "gradual", "becoming") {
            return isNight ? "cloud.moon.fill" : "cloud.sun.fill"
        }
        if has("cloud") { return "cloud.fill" }
        if has("wind", "breezy", "blustery") { return "wind" }
        return isNight ? "moon.stars.fill" : "sun.max.fill"
    }
}
