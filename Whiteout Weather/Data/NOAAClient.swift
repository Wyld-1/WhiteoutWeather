/* NOAAClient.swift
 * Whiteout Weather
 *
 * All networking. Three requests run side by side: the written forecast, the numeric
 * grid and the alerts. Used by the app, background refresh and the widgets.
 */

import Foundation

nonisolated enum ForecastError: Error, Equatable {
    case outsideUS
    case offline
    case noaaDown

    var title: String {
        switch self {
        case .outsideUS: "NOAA doesn't cover this spot"
        case .offline:   "No connection"
        case .noaaDown:  "NOAA isn't answering"
        }
    }
    var message: String {
        switch self {
        case .outsideUS: "Its forecasts stop at the US border."
        case .offline:   "The forecast will load when you have signal."
        case .noaaDown:  "Its servers do this now and then. Try again in a minute."
        }
    }
}

nonisolated struct NOAAClient: Sendable {
    static let shared = NOAAClient()

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        // Forecasts are kept by ForecastCache. NOAA lets its replies be reused for up to an hour,
        // which would turn a pull to refresh into nothing at all.
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 12
        c.timeoutIntervalForResource = 25
        c.httpAdditionalHeaders = ["User-Agent": "WhiteoutWeather/2.0 (iOS)"]
        return URLSession(configuration: c)
    }()

    /* Everything at once, for the widgets and background refresh, where nobody is watching. */
    @concurrent
    func forecast(latitude: Double, longitude: Double, previous: Forecast? = nil) async throws -> Forecast {
        async let alerts = alerts(latitude: latitude, longitude: longitude)
        return try await conditions(latitude: latitude, longitude: longitude, previous: previous).adding(await alerts)
    }

    /* The forecast without waiting on new alerts. Carries over the ones in `previous`. */
    @concurrent
    func conditions(latitude: Double, longitude: Double, previous: Forecast? = nil) async throws -> Forecast {
        let lat = Self.trim(latitude), lon = Self.trim(longitude)
        async let written = website(lat, lon)
        let (point, g) = try await pointAndGrid(lat, lon)

        let nearby = previous.map { max(abs($0.latitude - latitude), abs($0.longitude - longitude)) < 0.02 } ?? false
        // The website's wording comes first, then its last wording if that is recent.
        // The data service is the last resort: good words, but its snow ranges can't be trusted.
        var periods = (try? await written) ?? []
        var wordsFetchedAt = Date.now
        var isBackup = false
        if periods.isEmpty, nearby, let previous, let words = previous.reusableWords() {
            periods = words
            wordsFetchedAt = previous.wordsFetchedAt ?? .now
        } else if periods.isEmpty {
            periods = (try? await apiPeriods(point.forecast)) ?? []
            isBackup = true
        }
        try Task.checkCancellation()
        do {
            return try ForecastBuilder.build(grid: g.properties, periods: periods,
                                             alerts: nearby ? previous?.activeAlerts() ?? [] : [],
                                             latitude: latitude, longitude: longitude, timeZoneID: point.timeZone,
                                             isBackupWording: isBackup, wordsFetchedAt: wordsFetchedAt)
        } catch { throw ForecastError.noaaDown }
    }

    /* nil means they couldn't be checked, which is not the same as none. */
    @concurrent
    func alerts(latitude: Double, longitude: Double) async -> [NWSAlert]? {
        let lat = Self.trim(latitude), lon = Self.trim(longitude)
        let r: AlertsResponse? = try? await get(URL(string: "https://api.weather.gov/alerts/active?point=\(lat),\(lon)")!)
        return r?.alerts
    }

    // MARK: Requests

    private func pointAndGrid(_ lat: String, _ lon: String) async throws -> (PointInfo, GridResponse) {
        let p = try await point(lat, lon)
        do { return (p, try await get(p.forecastGridData)) } catch ForecastError.outsideUS {
            // The place exists but its saved grid square doesn't: NOAA re-drew the map. Look it up again.
            let fresh = try await point(lat, lon, ignoringSaved: true)
            do { return (fresh, try await get(fresh.forecastGridData)) } catch ForecastError.outsideUS { throw ForecastError.noaaDown }
        }
    }

    private func point(_ lat: String, _ lon: String, ignoringSaved: Bool = false) async throws -> PointInfo {
        let key = "noaa-point-\(lat),\(lon)"
        let defaults = UserDefaults(suiteName: ForecastCache.groupID) ?? .standard
        // NOAA occasionally re-draws its grid, so the lookup is kept for a month, not forever.
        if !ignoringSaved, let data = defaults.data(forKey: key), let saved = try? JSONDecoder().decode(PointInfo.self, from: data),
           Date.now.timeIntervalSince(saved.savedAt ?? .distantPast) < 30 * 86400 { return saved }
        let response: PointResponse = try await get(URL(string: "https://api.weather.gov/points/\(lat),\(lon)")!)
        var info = response.properties
        info.savedAt = .now
        if let data = try? JSONEncoder().encode(info) { defaults.set(data, forKey: key) }
        return info
    }

    private func website(_ lat: String, _ lon: String) async throws -> [ForecastPeriod] {
        let r: WebsiteResponse = try await get(
            URL(string: "https://forecast.weather.gov/MapClick.php?lat=\(lat)&lon=\(lon)&FcstType=json")!)
        return r.periods
    }

    private func apiPeriods(_ url: URL) async throws -> [ForecastPeriod] {
        let r: APIForecastResponse = try await get(url)
        return r.properties.periods.compactMap { p in
            guard let start = ISODuration.date(p.startTime[...]) else { return nil }
            return ForecastPeriod(name: p.name, start: start, isDaytime: p.isDaytime, temperature: p.temperature,
                                  short: p.shortForecast, text: p.detailedForecast)
        }
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        for attempt in 0..<2 {
            do {
                let (data, response) = try await session.data(from: url)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 404 { throw ForecastError.outsideUS }
                guard status == 200 else { throw ForecastError.noaaDown }
                return try JSONDecoder().decode(T.self, from: data)
            } catch let error as ForecastError where error == .outsideUS {
                throw error
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(error.code) {
                throw ForecastError.offline
            } catch let error as URLError where error.code == .timedOut {
                // Already waited long enough.
                throw ForecastError.noaaDown
            } catch {
                // NOAA returns short-lived 500s often enough that one retry is worth it.
                guard attempt == 0 else { throw ForecastError.noaaDown }
                try await Task.sleep(for: .milliseconds(400))
            }
        }
        throw ForecastError.noaaDown
    }

    /* NOAA redirects coordinates with more than four decimals or trailing zeros. */
    static func trim(_ v: Double) -> String {
        var s = String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}

// MARK: - Response shapes

nonisolated private struct PointResponse: Decodable { let properties: PointInfo }

nonisolated private struct PointInfo: Codable {
    let forecastGridData: URL
    let forecast: URL
    let timeZone: String
    var savedAt: Date?
}

nonisolated struct GridResponse: Decodable, Sendable {
    let properties: Properties

    struct Properties: Decodable, Sendable {
        var temperature: Layer?
        var apparentTemperature: Layer?
        var windGust: Layer?
        var windSpeed: Layer?
        var snowfallAmount: Layer?
        var quantitativePrecipitation: Layer?
        var snowLevel: Layer?
        var weather: WeatherLayer?
    }
    struct Layer: Decodable, Sendable { let values: [Value] }
    struct Value: Decodable, Sendable { let validTime: String; let value: Double? }
    struct WeatherLayer: Decodable, Sendable { let values: [WeatherValue] }
    struct WeatherValue: Decodable, Sendable { let validTime: String; let value: [Weather] }
    struct Weather: Decodable, Sendable {
        let coverage: String?
        let weather: String?
        // "slight_chance" is left out: a one-in-five drizzle should not read as a rain day.
        var isRain: Bool { (weather?.contains("rain") ?? false) && coverage != "slight_chance" && coverage != "isolated" }
    }
}

nonisolated private struct APIForecastResponse: Decodable {
    let properties: Properties
    struct Properties: Decodable { let periods: [Period] }
    struct Period: Decodable {
        let name, startTime, shortForecast, detailedForecast: String
        let isDaytime: Bool
        let temperature: Double?
    }
}

nonisolated struct WebsiteResponse: Decodable {
    let time: Time
    let data: Fields
    struct Time: Decodable { let startPeriodName, startValidTime, tempLabel: [String] }
    struct Fields: Decodable { let temperature, weather, text: [String?] }

    var periods: [ForecastPeriod] {
        let n = [time.startPeriodName.count, time.startValidTime.count, time.tempLabel.count, data.text.count].min() ?? 0
        return (0..<n).compactMap { i in
            guard let start = ISODuration.date(time.startValidTime[i][...]),
                  let text = data.text[i]?.cleaned, !text.isEmpty else { return nil }
            return ForecastPeriod(
                name: time.startPeriodName[i], start: start, isDaytime: time.tempLabel[i] == "High",
                temperature: data.temperature.indices.contains(i) ? data.temperature[i].flatMap(Double.init) : nil,
                short: data.weather.indices.contains(i) ? (data.weather[i]?.cleaned ?? "") : "", text: text)
        }
    }
}

nonisolated private extension String {
    var cleaned: String {
        replacingOccurrences(of: "&amp;", with: "&")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

nonisolated private struct AlertsResponse: Decodable {
    let features: [Feature]
    struct Feature: Decodable { let properties: Properties }
    struct Properties: Decodable {
        let id, event, status, messageType: String
        let severity: String?
        let headline, description, instruction, ends, expires: String?
    }

    var alerts: [NWSAlert] {
        var seen = Set<String>()
        return features.map(\.properties)
            .filter { $0.status == "Actual" && ["Alert", "Update"].contains($0.messageType) }
            .map { p in
                NWSAlert(id: p.id, event: p.event, severity: NWSAlertSeverity(p.severity),
                         description: [p.description, p.instruction].compactMap(\.self).joined(separator: "\n\n"),
                         ends: (p.ends ?? p.expires).flatMap { ISODuration.date($0[...]) })
            }
            .sorted { $0.severity < $1.severity }
            .filter { seen.insert($0.event).inserted }
    }
}
