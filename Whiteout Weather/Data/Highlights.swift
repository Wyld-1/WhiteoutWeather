/* Highlights.swift
 * Whiteout Weather
 *
 * The things worth telling someone about their own mountains this week, found by plain arithmetic.
 * Every number, day and resort Whiteout says is written here, so it is always the forecast's.
 */

import Foundation

nonisolated struct Highlight: Sendable, Equatable {
    enum Kind: String, Sendable, CaseIterable { case deep, storm, overnight, sunAfterSnow, coldSun, sun, cold, wind, rain, alert, bigWeek, quiet }

    var kind: Kind
    var placeID: String
    var dayIndex: Int
    var news: [String]          // the same fact, said a few ways
    var weight: Double
    var id: String

    static func find(in places: [(id: String, name: String, forecast: Forecast)], units u: Units, now: Date = .now) -> [Highlight] {
        var all: [Highlight] = []
        var weeks: [(id: String, name: String, total: SnowRange, best: Int, isEstimate: Bool)] = []

        for (id, name, f) in places {
            let days = f.upcoming(from: now)
            guard !days.isEmpty else { continue }
            weeks.append((id, name, days.reduce(.none) { $0 + $1.snow },
                          days.indices.max { days[$0].snow.high < days[$1].snow.high } ?? 0, days.contains(where: \.isEstimate)))

            for (i, d) in days.enumerated() {
                let full = Units.dayName(d.date, in: f, short: false, now: now)
                let isToday = full == "Today"
                let when = isToday ? (d.isNightOnly ? "tonight" : "today") : full
                let on = isToday ? when : "on \(when)"
                let start = isToday ? when.capitalized : when
                let about = d.isEstimate ? "about " : ""
                let sky = SkySymbol.verdict(d, isToday: isToday).words
                let isSunny = !d.isNightOnly && (sky.hasPrefix("Bluebird") || sky.hasPrefix("Sunny") || sky.hasPrefix("Mostly sunny"))
                func add(_ kind: Kind, _ weight: Double, _ news: [String]) {
                    all.append(.init(kind: kind, placeID: id, dayIndex: i, news: news, weight: weight, id: "\(kind.rawValue) \(id) \(when)"))
                }

                if d.snow.high >= 6 {
                    let n = about + amount(d.snow, u)
                    add(d.snow.low >= 12 ? .deep : .storm, 2 + min(3, d.snow.high / 10), [
                        "\(name) gets \(n) \(on).", "\(start) brings \(n) to \(name).", "I smell snow: \(n) at \(name) \(on).",
                    ])
                }
                // Only NOAA's own words split a day from its night.
                if f.isBackupWording != true, !d.isNightOnly, let night = d.periods.first(where: { !$0.isDaytime }),
                   let r = SnowText.range(in: night.text), r.high >= 2 {
                    let late = isToday ? "tonight" : "\(when) night"
                    let n = amount(r, u)
                    add(.overnight, 3, [
                        "\(name) gets \(n) \(late).", "\(isToday ? "Tonight" : late), \(n) at \(name).", "While you sleep \(late), \(name) gets \(n).",
                    ])
                }
                if isSunny {
                    let high = u.degrees(d.high)
                    if i > 0, days[i - 1].snow.high >= 4 {
                        add(.sunAfterSnow, 4, [
                            "\(name) clears up \(on) with fresh snow on the ground.", "Snow first, then sun at \(name) \(on).",
                            "\(start) is sunny at \(name), right after a snowy day.",
                        ])
                    } else if d.high <= 28 {
                        add(.coldSun, 3, [
                            "\(name) is cold and sunny \(on), high of \(high).", "\(start) is a cold bluebird day at \(name), high of \(high).",
                        ])
                    } else {
                        add(.sun, 1.5, ["\(name) is sunny \(on), high of \(high).", "\(start) looks sunny at \(name), high of \(high)."])
                    }
                }
                if d.feelsLike <= 0, !d.isAfterLifts {
                    let t = u.degrees(d.feelsLike)
                    add(.cold, 1.5, ["It'll feel like \(t) at \(name) \(on).", "\(start) feels like \(t) at \(name)."])
                }
                if d.hasWindHoldRisk {
                    let g = "\(u.speed(d.gust)) \(u.speedUnit)"
                    add(.wind, 2, ["Gusts hit \(g) at \(name) \(on).", "\(start) is blowing \(g) at \(name)."])
                }
                if d.rain >= 0.1 {
                    add(.rain, 1.5, ["\(name) gets some rain \(on).", "\(start) has rain at \(name)."])
                }
            }
            if let a = f.activeAlerts(at: now).first {
                all.append(.init(kind: .alert, placeID: id, dayIndex: 0, news: [
                    "There's a \(a.event) at \(name) right now.", "\(name) has a \(a.event) up.",
                ], weight: 1.5, id: "alert \(id) \(a.event)"))
            }
        }

        // Comparing the list is only news when there is a list, and a winner.
        let ranked = weeks.sorted { $0.total.low + $0.total.high > $1.total.low + $1.total.high }
        if ranked.count > 1, let top = ranked.first, top.total.high >= 4, top.total != ranked[1].total {
            let n = (top.isEstimate ? "about " : "") + amount(top.total, u)
            all.append(.init(kind: .bigWeek, placeID: top.id, dayIndex: top.best, news: [
                "\(top.name) wins the week with \(n).", "Most snow on your list this week: \(top.name), \(n).",
            ], weight: 3, id: "bigWeek \(top.id)"))
        }
        if let first = ranked.first, first.total.high < 1 {
            all.append(.init(kind: .quiet, placeID: first.id, dayIndex: 0, news: [
                "Hardly any new snow on your list this week.", "It's a quiet week. Almost no new snow anywhere on your list.",
            ], weight: 4, id: "quiet"))
        }
        return all
    }

    private static func amount(_ r: SnowRange, _ u: Units) -> String { u.spoken(r).replacingOccurrences(of: " of snow", with: "") }

    /* Something he hasn't said lately, and a different kind of news from last time: snow, sun, cold and wind take turns.
     * Bigger news is a little more likely, but only a little. */
    static func pick(from all: [Highlight], avoiding recent: [String]) -> Highlight? {
        let fresh = all.filter { !recent.contains($0.id) }
        // Everything has been said: start over, but never the same thing twice running.
        var pool = fresh.isEmpty ? (all.count > 1 ? all.filter { $0.id != recent.last } : all) : fresh
        let lastKind = recent.last?.split(separator: " ").first.map(String.init)
        let newKind = pool.filter { $0.kind.rawValue != lastKind }
        if !newKind.isEmpty { pool = newKind }
        guard !pool.isEmpty else { return nil }
        var x = Double.random(in: 0..<pool.map { $0.weight.squareRoot() }.reduce(0, +))
        for h in pool {
            x -= h.weight.squareRoot()
            if x < 0 { return h }
        }
        return pool.last
    }
}
