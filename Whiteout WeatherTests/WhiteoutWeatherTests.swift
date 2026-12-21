/* WhiteoutWeatherTests.swift
 * Guards the parts where a quiet mistake would put a wrong number on the board.
 */

import Foundation
import Testing
@testable import Whiteout_Weather

struct SnowTextTests {
    @Test(arguments: [
        ("New snow accumulation of 14 to 20 inches possible.", 14.0, 20.0),
        ("Total daytime snow accumulation of 3 to 5 inches possible.", 3, 5),
        ("New snow accumulation of less than a half inch possible.", 0, 0.5),
        ("New snow accumulation of less than half an inch possible.", 0, 0.5),
        ("New snow accumulation of less than one inch possible.", 0, 1),
        ("New snow accumulation of around an inch possible.", 1, 1),
        ("New snow accumulation of around one inch possible.", 1, 1),
        ("New snow accumulation of around 2 inches possible.", 2, 2),
        ("Little or no snow accumulation expected.", 0, 0),
        ("New snow and sleet accumulation of 1 to 3 inches possible.", 1, 3),
        ("Snow. High near 20. Wind 13 to 21 mph. New snow accumulation of 6 to 10 inches possible.", 6, 10),
    ])
    func reads(_ text: String, _ low: Double, _ high: Double) {
        #expect(SnowText.range(in: text) == SnowRange(low: low, high: high))
    }

    @Test func silenceIsNotZero() {
        #expect(SnowText.range(in: "Snow likely. High near 26. Chance of precipitation is 80%.") == nil)
        #expect(SnowText.range(in: "Freezing rain. New ice accumulation of around a 0.1 of an inch possible.") == nil)
    }
}

struct TimeTests {
    @Test func durations() {
        #expect(ISODuration.parse("2026-12-19T12:00:00+00:00/PT6H")?.1 == 6)
        #expect(ISODuration.parse("2026-12-19T12:00:00+00:00/P1DT6H")?.1 == 30)
        #expect(ISODuration.parse("2026-12-19T12:00:00+00:00/P2D")?.1 == 48)
        #expect(ISODuration.parse("garbage") == nil)
    }

    @Test(arguments: ["2026-12-19T12:00:00+00:00", "2026-02-28T23:59:59-08:00", "2028-02-29T01:00:00-05:00", "2026-07-04T18:00:00-09:00"])
    func matchesFoundation(_ s: String) {
        #expect(ISODuration.date(s[...]) == ISO8601DateFormatter().date(from: s))
    }
}

struct BuilderTests {
    let tz = "America/Los_Angeles"

    /* 2026-12-19 in Seattle, 7 days of hours, 1 mm of snow an hour, a gale at 10pm every night. */
    func grid(from start: String = "2026-12-19T08:00:00+00:00", hours: Int = 180) -> GridResponse.Properties {
        let t0 = ISODuration.date(start[...])!
        let f = ISO8601DateFormatter()
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: tz)!
        func layer(_ v: (Date) -> Double) -> GridResponse.Layer {
            .init(values: (0..<hours).map { i in
                let d = t0.addingTimeInterval(Double(i) * 3600)
                return .init(validTime: f.string(from: d).replacingOccurrences(of: "Z", with: "+00:00") + "/PT1H", value: v(d))
            })
        }
        return .init(temperature: layer { _ in -5 }, apparentTemperature: layer { _ in -10 },
                     windGust: layer { cal.component(.hour, from: $0) == 22 ? 100 : 30 }, windSpeed: nil,
                     snowfallAmount: .init(values: [.init(validTime: "2026-12-19T08:00:00+00:00/P7DT12H", value: 180)]),
                     quantitativePrecipitation: nil, snowLevel: layer { _ in 600 }, weather: nil)
    }

    func period(_ name: String, _ start: String, day: Bool, _ text: String, _ temp: Double = 20) -> ForecastPeriod {
        ForecastPeriod(name: name, start: ISODuration.date(start[...])!, isDaytime: day, temperature: temp, short: "Snow", text: text)
    }

    func build(_ periods: [ForecastPeriod], now: String) throws -> Forecast {
        try ForecastBuilder.build(grid: grid(), periods: periods, alerts: [], latitude: 47.7, longitude: -121.1,
                                  timeZoneID: tz, now: ISODuration.date(now[...])!)
    }

    @Test func addsDayAndNight() throws {
        let f = try build([
            period("Today", "2026-12-19T06:00:00-08:00", day: true, "Snow. New snow accumulation of 1 to 3 inches possible.", 28),
            period("Tonight", "2026-12-19T18:00:00-08:00", day: false, "Snow. New snow accumulation of 5 to 9 inches possible.", 14),
        ], now: "2026-12-19T09:00:00-08:00")
        #expect(f.days[0].snow == SnowRange(low: 6, high: 12))
        #expect(!f.days[0].isEstimate)
        #expect(f.days[0].condition == "Snow tonight")
        #expect(f.days[0].high == 28 && f.days[0].low == 14)
    }

    @Test func eveningStartsWithTonight() throws {
        let f = try build([
            period("Tonight", "2026-12-19T18:00:00-08:00", day: false, "Snow. New snow accumulation of 5 to 9 inches possible."),
            period("Sunday", "2026-12-20T06:00:00-08:00", day: true, "Snow. New snow accumulation of 2 to 4 inches possible."),
        ], now: "2026-12-19T20:00:00-08:00")
        #expect(f.days[0].periods.map(\.name) == ["Tonight"])
        #expect(f.days[0].isNightOnly)
        #expect(f.days[1].periods.map(\.name) == ["Sunday"])
    }

    @Test func overnightBelongsToTheNewDay() throws {
        let f = try build([
            period("Overnight", "2026-12-20T01:00:00-08:00", day: false, "New snow accumulation of 1 to 2 inches possible."),
            period("Sunday", "2026-12-20T06:00:00-08:00", day: true, "New snow accumulation of 2 to 4 inches possible."),
            period("Sunday Night", "2026-12-20T18:00:00-08:00", day: false, "New snow accumulation of 3 to 5 inches possible."),
        ], now: "2026-12-20T01:30:00-08:00")
        #expect(f.days[0].periods.count == 3)
        #expect(f.days[0].snow == SnowRange(low: 6, high: 11))
        #expect(f.days[0].condition == "Snow tonight" && !f.days[0].isNightOnly)
    }

    @Test func hourTableCoversTheSameHoursAsTheTotal() throws {
        let f = try build([], now: "2026-12-19T18:00:00+00:00")
        for day in f.days[1..<5] {
            let start = day.date.addingTimeInterval(6 * 3600), end = start.addingTimeInterval(24 * 3600)
            #expect(day.blocks.first?.start == start)
            #expect(day.blocks.count == 8)
            #expect(day.blocks == day.blocks.sorted { $0.start < $1.start })
            let hourly = f.hours.filter { $0.date >= start && $0.date < end }.compactMap(\.snow).reduce(0, +)
            #expect(abs(day.blocks.compactMap(\.snow).reduce(0, +) - hourly) < 0.001)
        }
    }

    /* NOAA's amounts stop before its words do. That is a dash, not a zero. */
    @Test func unmeasuredSnowIsNotZero() throws {
        var g = grid()
        g.snowfallAmount = .init(values: [.init(validTime: "2026-12-19T08:00:00+00:00/P3DT6H", value: 80)])
        let f = try ForecastBuilder.build(grid: g, periods: [
            ForecastPeriod(name: "Thursday", start: ISODuration.date("2026-12-24T06:00:00-08:00"[...])!, isDaytime: true,
                           temperature: 20, short: "Sunny", text: "Sunny, with a high near 20."),
            ForecastPeriod(name: "Friday", start: ISODuration.date("2026-12-25T06:00:00-08:00"[...])!, isDaytime: true,
                           temperature: 20, short: "Snow Likely", text: "Snow likely. Mostly cloudy."),
        ], alerts: [], latitude: 47.7, longitude: -121.1, timeZoneID: tz, now: ISODuration.date("2026-12-19T09:00:00-08:00"[...])!)
        #expect(!f.days[1].isSnowMissing)
        #expect(!f.days[5].isSnowMissing && f.days[5].snow.high == 0, "Snow was never expected")
        #expect(f.days[6].isSnowMissing)
        #expect(Units().snowWithUnit(f.days[6]) == "–")
        #expect(Units().total(f.days).hasSuffix("+"))
        #expect(f.days[6].blocks.allSatisfy { $0.snow == nil })
    }

    @Test(arguments: [("Sunny", 0.0, "Bluebird"), ("Heavy Snow", 27, "Snowstorm"), ("Chance Snow", 3, "Snow"),
                      ("Rain And Snow", 2, "Mixed"), ("Mostly Cloudy", 0, "Cloudy"), ("Partly Sunny", 0, "Some sun")])
    func skyInAWord(_ short: String, _ high: Double, _ word: String) throws {
        var d = try build([], now: "2026-12-19T09:00:00-08:00").days[1]
        d.condition = short; d.snow = SnowRange(low: 0, high: high)
        #expect(SkySymbol.verdict(d, isToday: false).words == word)
    }

    @Test func bluebirdDayKeepsItsNameWhenTheNightSnows() throws {
        var d = try build([
            ForecastPeriod(name: "Today", start: ISODuration.date("2026-12-19T06:00:00-08:00"[...])!, isDaytime: true, temperature: 20, short: "Sunny", text: "Sunny."),
            period("Tonight", "2026-12-19T18:00:00-08:00", day: false, "Snow. New snow accumulation of 2 to 4 inches possible."),
        ], now: "2026-12-19T09:00:00-08:00").days[0]
        #expect(SkySymbol.verdict(d, isToday: true) == ("sun.max.fill", "Bluebird, snow tonight"))
        d.condition = "Heavy Snow tonight"; d.snow = SnowRange(low: 10, high: 17)
        #expect(SkySymbol.verdict(d, isToday: true).words == "Bluebird, snow tonight")
        d.condition = "Snow tonight"
        d.isNightOnly = true
        #expect(d.condition == "Snow tonight")
    }

    @Test func backupWordsNeverSetTheSnow() throws {
        let now = ISODuration.date("2026-12-19T09:00:00-08:00"[...])!
        let words = [
            period("Today", "2026-12-19T06:00:00-08:00", day: true, "Snow. New snow accumulation of 90 to 99 inches possible."),
            period("Tonight", "2026-12-19T18:00:00-08:00", day: false, "Snow. New snow accumulation of 90 to 99 inches possible."),
        ]
        func make(_ backup: Bool) throws -> Forecast {
            try ForecastBuilder.build(grid: grid(), periods: words, alerts: [], latitude: 47.7, longitude: -121.1,
                                      timeZoneID: tz, isBackupWording: backup, now: now)
        }
        let backup = try make(true), website = try make(false)
        #expect(website.days[0].snow.low == 180)
        #expect(backup.days[0].snow.high < 90 && !backup.days[0].periods.isEmpty)

        // The website's words stand in for six hours, minus any period that has ended. Backup words never do.
        #expect(website.reusableWords(at: now.addingTimeInterval(3600))?.count == 2)
        #expect(website.reusableWords(at: now.addingTimeInterval(5.9 * 3600))?.count == 2)
        #expect(website.reusableWords(at: now.addingTimeInterval(7 * 3600)) == nil)
        #expect(backup.reusableWords(at: now) == nil)
        #expect(backup.isStale(at: now.addingTimeInterval(120)) && !website.isStale(at: now.addingTimeInterval(120)))
    }

    @Test func failedAlertCheckKeepsTheWarning() throws {
        let warning = NWSAlert(id: "1", event: "Winter Storm Warning", severity: NWSAlertSeverity("Severe"), description: "", ends: nil)
        let f = try build([], now: "2026-12-19T09:00:00-08:00").adding([warning])
        #expect(f.adding(nil).alerts.count == 1 && !f.adding(nil).didCheckAlerts)
        #expect(f.adding([]).alerts.isEmpty && f.adding([]).didCheckAlerts)
    }

    @Test func eveningGalesAreTooLateForLifts() throws {
        let f = try build([], now: "2026-12-19T20:00:00-08:00")
        #expect(f.days[0].gust > 45 && !f.days[0].hasWindHoldRisk)
    }

    @Test func windHoldMatchesTheNumberShown() throws {
        var d = try build([], now: "2026-12-19T09:00:00-08:00").days[1]
        d.gust = 44.9997
        #expect(d.hasWindHoldRisk)
        d.gust = 44.4
        #expect(!d.hasWindHoldRisk)
    }

    @Test func nightGalesDoNotHoldLifts() throws {
        let f = try build([], now: "2026-12-19T00:30:00-08:00")
        #expect(f.days[1].gust < 20)
        #expect(!f.days[1].hasWindHoldRisk)
    }

    @Test func estimatesOnlyWhereNOAAIsSilent() throws {
        let f = try build([
            period("Sunday", "2026-12-20T06:00:00-08:00", day: true, "Sunny. Little or no snow accumulation expected."),
        ], now: "2026-12-19T09:00:00-08:00")
        #expect(f.days[1].snow.high == 0 && !f.days[1].isEstimate)
        #expect(f.days[2].isEstimate)
        // 24 hours at 1 mm is 0.94 inches.
        #expect(f.days[2].snow == SnowRange(low: 0, high: 2))
    }

    @Test func savedForecastDropsYesterday() throws {
        let f = try build([], now: "2026-12-19T09:00:00-08:00")
        let next = ISODuration.date("2026-12-20T07:00:00-08:00"[...])!
        #expect(f.days.count == 7)
        #expect(f.upcoming(from: next).count == 6)
        #expect(Units.dayName(f.upcoming(from: next)[0].date, in: f, short: false, now: next) == "Today")
    }

    @Test func sunTimesMatchAlmanac() throws {
        let d = try build([], now: "2026-12-19T09:00:00-08:00").days[0]
        // sunrise-sunset.org for 47.7 N 121.1 W: 7:49:05am and 4:14:11pm.
        let rise = ISODuration.date("2026-12-19T07:49:05-08:00"[...])!, set = ISODuration.date("2026-12-19T16:14:11-08:00"[...])!
        #expect(abs(d.sunrise!.timeIntervalSince(rise)) < 120)
        #expect(abs(d.sunset!.timeIntervalSince(set)) < 120)
    }
}

struct FormatTests {
    let us = Units(), metric = Units(isMetric: true, is24Hour: true)

    @Test func ranges() {
        #expect(us.range(SnowRange(low: 17, high: 27)) == "17–27")
        #expect(us.range(SnowRange(low: 0, high: 0.5)) == "<1")
        #expect(us.range(SnowRange(low: 0, high: 1)) == "<1")
        #expect(us.range(.none) == "0")
        #expect(us.range(SnowRange(low: 1, high: 1)) == "1")
        #expect(metric.range(SnowRange(low: 17, high: 27)) == "43–69")
        #expect(us.spoken(SnowRange(low: 17, high: 27)) == "17 to 27 inches of snow")
    }

    @Test func temperatures() {
        #expect(us.span(14, 20) == "14–20°")
        #expect(us.span(-4, 12) == "−4 to 12°")
        #expect(metric.degrees(32) == "0°")
    }
}

@MainActor struct SearchTests {
    @Test func findsMountSpellings() {
        for q in ["mt baker", "Mt. Baker", "mount baker"] { #expect(ResortSearch.matches(q).first?.name == "Mt. Baker") }
    }
    @Test(arguments: ["summit at", "alpental"])
    func findsSnoqualmieByItsOtherNames(_ q: String) { #expect(ResortSearch.matches(q).contains { $0.name == "Snoqualmie Pass" }) }
    @Test func aliasesPointAtRealResorts() {
        let names = Set(skiResorts.map(\.name))
        for n in ResortSearch.aliases.keys { #expect(names.contains(n), "\(n)") }
    }
    @Test func oregonIsThere() { #expect(ResortSearch.matches("oregon").count >= 8) }
}

struct ProseTests {
    @Test func headlineKeepsEveryWord() {
        let a = Prose.split("Snow. The snow could be heavy at times. High near 20.")
        #expect(a.lead == "Snow. The snow could be heavy at times." && a.rest == "High near 20.")
        let b = Prose.split("Mostly sunny, with a high near 18.")
        #expect(b.lead == "Mostly sunny, with a high near 18." && b.rest.isEmpty)
        #expect(Prose.split("Snow.").lead == "Snow.")
    }

    @Test func alertHeadersBecomeTitles() {
        let parts = Prose.sections(ofAlert: "* WHAT...Heavy snow above\n2,500 feet.\n\n* ADDITIONAL DETAILS...Travel could\nbe hard.\n\nIf you must travel, carry\nwater.")
        #expect(parts == [.init(title: "What", text: "Heavy snow above 2,500 feet."),
                          .init(title: "Additional details", text: "Travel could be hard."),
                          .init(title: nil, text: "If you must travel, carry water.")])
    }

    @Test func plainAlertsStayWhole() {
        #expect(Prose.sections(ofAlert: "Snow showers...some heavy...are moving in.").first?.title == nil)
    }
}

struct WhiteoutTests {
    private func day(_ offset: Double, snow: SnowRange, estimate: Bool = false, sky: String = "Snow", high: Double = 30) -> ForecastDay {
        ForecastDay(date: Calendar.current.startOfDay(for: .now).addingTimeInterval(offset * 86400 + 7200), snow: snow, isEstimate: estimate,
                    isSnowMissing: false, rain: 0, high: high, low: 10, gust: 10, isAfterLifts: false, feelsLike: 12, snowLevel: nil,
                    condition: sky, isNightOnly: false, periods: [], blocks: [], sunrise: nil, sunset: nil)
    }
    private func place(_ name: String, _ days: [ForecastDay]) -> (id: String, name: String, forecast: Forecast) {
        (name, name, Forecast(latitude: 0, longitude: 0, timeZoneID: TimeZone.current.identifier, fetchedAt: .now, hours: [], days: days, alerts: []))
    }

    @Test func saysOnlyWhatTheForecastSays() {
        let all = Highlight.find(in: [place("Alta", [day(0, snow: .none, sky: "Cloudy"), day(1, snow: .init(low: 7, high: 11), estimate: true), day(2, snow: .none, sky: "Sunny", high: 19)])], units: Units())
        #expect(Set(all.map(\.kind)) == [.storm, .sunAfterSnow])
        let storm = all.first { $0.kind == .storm }!
        #expect(storm.dayIndex == 1)
        // An estimate is never passed off as NOAA's own number.
        #expect(storm.news.allSatisfy { $0.contains("about 7 to 11 inches") && $0.contains("Alta") })
    }

    @Test func warningsStayOnTheirOwnDays() {
        var f = place("Alta", [day(0, snow: .none), day(1, snow: .none), day(2, snow: .none)]).forecast
        f.alerts = [NWSAlert(id: "1", event: "Winter Storm Warning", severity: .severe, description: "", ends: f.days[1].date.addingTimeInterval(3600))]
        let now = f.days[0].date
        #expect(f.days.map { f.alerts(on: $0, at: now).count } == [1, 1, 0])
    }

    @Test func dryListIsQuiet() {
        let all = Highlight.find(in: [place("Alta", [day(0, snow: .none, sky: "Cloudy")])], units: Units())
        #expect(all.map(\.kind) == [.quiet])
    }

    @Test func doesNotRepeatHimself() {
        let all = Highlight.find(in: [place("Alta", (0..<5).map { day(Double($0), snow: .init(low: 6, high: 9)) })], units: Units())
        var said: [String] = []
        for _ in all { said.append(Highlight.pick(from: all, avoiding: said)!.id) }
        #expect(Set(said).count == all.count)
        #expect(Highlight.pick(from: all, avoiding: said)!.id != said.last)
    }

    @Test func changesTheSubject() {
        // Snow, then sun, then cold: after snow news he moves on if there's anything else to say.
        let all = Highlight.find(in: [place("Alta", [day(0, snow: .init(low: 8, high: 12)), day(1, snow: .init(low: 6, high: 9)),
                                                     day(2, snow: .none, sky: "Sunny", high: 19)])], units: Units())
        for _ in 0..<20 {
            let next = Highlight.pick(from: all, avoiding: [all.first { $0.kind == .storm }!.id])!
            #expect(next.kind != .storm)
        }
    }

    @Test func warningsAreSaidPlainly() async {
        let h = Highlight(kind: .alert, placeID: "a", dayIndex: 0, news: ["Alta has a Winter Storm Warning up."], weight: 1, id: "alert a")
        for _ in 0..<10 {
            let line = await WhiteoutVoice.say(h)
            #expect(WhiteoutVoice.thoughts(.alert).contains { line.hasSuffix($0) }, "\(line)")
            #expect(line.hasPrefix("Alta"))
        }
    }

    @Test func remarksCarryNoFacts() {
        for kind in Highlight.Kind.allCases { for t in WhiteoutVoice.thoughts(kind) { #expect(WhiteoutVoice.isJustARemark(t), "\(t)") } }
        #expect(!WhiteoutVoice.isJustARemark("Another 10 coming Friday."))
        #expect(!WhiteoutVoice.isJustARemark("The wind will pick up."))
    }
}
