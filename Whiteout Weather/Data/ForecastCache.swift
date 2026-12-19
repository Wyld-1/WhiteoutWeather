/* ForecastCache.swift
 * Whiteout Weather
 *
 * Whole forecasts saved as files in the shared App Group container.
 * The app opens straight onto the last one; the widgets read the same files.
 */

import Foundation

nonisolated enum ForecastCache {
    static let groupID = "group.weather.widgetinfo"

    private static let folder: URL = {
        let fm = FileManager.default
        let root = fm.containerURL(forSecurityApplicationGroupIdentifier: groupID)
            ?? fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = root.appending(path: "Forecasts", directoryHint: .isDirectory)
        try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func load(_ id: String) -> Forecast? {
        guard let data = try? Data(contentsOf: folder.appending(path: "\(id).json")) else { return nil }
        return try? JSONDecoder().decode(Forecast.self, from: data)
    }

    /* The last forecast, unless it was made for somewhere else. Only "current" ever moves. */
    static func load(_ id: String, near latitude: Double?, _ longitude: Double?) -> Forecast? {
        guard let f = load(id) else { return nil }
        guard let latitude, let longitude else { return f }
        return max(abs(f.latitude - latitude), abs(f.longitude - longitude)) < 0.25 ? f : nil
    }

    /* Clears out places that were removed. */
    static func prune(keeping ids: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.pathExtension == "json" && !ids.contains(f.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: f)
        }
    }

    static func save(_ forecast: Forecast, id: String) {
        guard let data = try? JSONEncoder().encode(forecast) else { return }
        try? data.write(to: folder.appending(path: "\(id).json"), options: .atomic)
    }

    static func delete(_ id: String) {
        try? FileManager.default.removeItem(at: folder.appending(path: "\(id).json"))
    }
}

/* The list of places, shared with the widgets. Keys are unchanged from version 1 so
 * widgets people already placed keep working. */
nonisolated enum PlaceRegistry {
    private static var defaults: UserDefaults? { UserDefaults(suiteName: ForecastCache.groupID) }

    static func write(_ places: [(id: String, name: String, latitude: Double, longitude: Double)]) {
        guard let defaults else { return }
        // The current location lives in the same dictionary and must survive a rewrite.
        let current = coordinates["current"]
        var coords = Dictionary(uniqueKeysWithValues: places.map { ($0.id, "\($0.latitude),\($0.longitude)") })
        coords["current"] = current
        defaults.set(coords, forKey: "saved_location_coords")
        defaults.set(Dictionary(uniqueKeysWithValues: places.map { ($0.id, $0.name) }), forKey: "saved_location_names")
        defaults.set(places.map(\.id), forKey: "ordered_location_ids")
    }

    static func writeCurrent(latitude: Double, longitude: Double) {
        var coords = coordinates
        coords["current"] = "\(latitude),\(longitude)"
        defaults?.set(coords, forKey: "saved_location_coords")
    }

    static var currentName: String? {
        get { defaults?.string(forKey: "current_location_name") }
        set { defaults?.set(newValue, forKey: "current_location_name") }
    }

    static func coordinate(_ id: String) -> (latitude: Double, longitude: Double)? {
        guard let p = coordinates[id]?.split(separator: ","), p.count == 2,
              let lat = Double(p[0]), let lon = Double(p[1]) else { return nil }
        return (lat, lon)
    }

    static func name(_ id: String) -> String? {
        id == "current" ? currentName : (defaults?.dictionary(forKey: "saved_location_names") as? [String: String])?[id]
    }

    static var allIDs: [String] { Array(coordinates.keys) }

    private static var coordinates: [String: String] {
        defaults?.dictionary(forKey: "saved_location_coords") as? [String: String] ?? [:]
    }
}
