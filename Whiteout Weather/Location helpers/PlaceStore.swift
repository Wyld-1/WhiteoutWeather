/* PlaceStore.swift
 * Whiteout Weather
 *
 * The user's resorts and towns, their forecasts, and when those get refreshed.
 */

internal import CoreLocation
import Observation
import SwiftUI
import WidgetKit

struct SavedLocation: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var latitude: Double
    var longitude: Double
    var isSkiResort: Bool = false
}

/* One page. Each is observed on its own, so refreshing Stevens never redraws Baker. */
@MainActor @Observable
final class Place: Identifiable {
    let id: String
    let isCurrent: Bool
    let isResort: Bool
    var name: String
    var latitude: Double?
    var longitude: Double?
    var forecast: Forecast?
    var error: ForecastError?
    var isLoading = false

    init(_ s: SavedLocation) {
        id = s.id.uuidString; name = s.name; latitude = s.latitude; longitude = s.longitude
        isResort = s.isSkiResort; isCurrent = false
    }
    init() {
        id = "current"; isCurrent = true; isResort = false
        name = PlaceRegistry.currentName ?? ""
        if let c = PlaceRegistry.coordinate("current") { latitude = c.latitude; longitude = c.longitude }
    }

    var title: String { isCurrent ? "My location" : name }

    /* Wind holds only mean something where there are lifts. */
    func hasWindHoldRisk(_ day: ForecastDay) -> Bool { isResort && day.hasWindHoldRisk }
}

@MainActor @Observable
final class PlaceStore {
    private(set) var saved: [Place] = []
    let current = Place()
    let location = LocationManager()

    @ObservationIgnored private var records: [SavedLocation] = []
    @ObservationIgnored private let key = "savedLocations"

    /* My location first, then resorts in the user's order. */
    var pages: [Place] { location.state == .denied ? saved : [current] + saved }

    init(selectedID: String?) {
        if let data = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([SavedLocation].self, from: data) { records = list }
        saved = records.map(Place.init)
        writeRegistry()

        // The page about to be seen loads now. The rest load off the main thread.
        let first = place(selectedID) ?? current
        first.forecast = ForecastCache.load(first.id, near: first.latitude, first.longitude)
        let others = ([current] + saved).filter { $0 !== first }
        Task {
            for p in others {
                let id = p.id, lat = p.latitude, lon = p.longitude
                let f = await Task.detached(priority: .userInitiated) { ForecastCache.load(id, near: lat, lon) }.value
                if p.forecast == nil, p.latitude == lat, p.longitude == lon { p.forecast = f }
            }
            let ids = Set(others.map(\.id) + [first.id])
            Task.detached(priority: .background) { ForecastCache.prune(keeping: ids) }
        }
        location.onFix = { [weak self] in self?.moved(to: $0) }
    }

    func place(_ id: String?) -> Place? {
        id == "current" ? current : saved.first { $0.id == id }
    }

    // MARK: Editing the list

    func isSaved(name: String, _ lat: Double, _ lon: Double) -> Place? {
        // Neighboring ski areas can be a couple of kilometers apart, so distance alone is not enough.
        saved.first { p in
            guard let a = p.latitude, let b = p.longitude else { return false }
            let d = max(abs(a - lat), abs(b - lon))
            return d < 0.003 || (p.name == name && d < 0.1)
        }
    }

    @discardableResult
    func add(name: String, latitude: Double, longitude: Double, isResort: Bool) -> Place {
        if let existing = isSaved(name: name, latitude, longitude) { return existing }
        let record = SavedLocation(id: UUID(), name: name, latitude: latitude, longitude: longitude, isSkiResort: isResort)
        let place = Place(record)
        records.append(record)
        saved.append(place)
        persist()
        Task { await refresh(place) }
        return place
    }

    /* Returns what is needed to put it back. */
    func remove(_ place: Place) -> (Place, SavedLocation, Int)? {
        guard let i = saved.firstIndex(where: { $0 === place }) else { return nil }
        let removed = (saved.remove(at: i), records.remove(at: i), i)
        persist()
        return removed
    }

    func restore(_ removed: (Place, SavedLocation, Int)) {
        let i = min(removed.2, saved.count)
        saved.insert(removed.0, at: i)
        records.insert(removed.1, at: i)
        if let f = removed.0.forecast { ForecastCache.save(f, id: removed.0.id) }
        persist()
    }

    func move(_ place: Place, by step: Int) {
        guard let i = saved.firstIndex(where: { $0 === place }), saved.indices.contains(i + step) else { return }
        saved.swapAt(i, i + step)
        records.swapAt(i, i + step)
        persist()
    }

    func move(from source: IndexSet, to destination: Int) {
        saved.move(fromOffsets: source, toOffset: destination)
        records.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func moveToTop(_ place: Place) {
        guard let i = saved.firstIndex(where: { $0 === place }) else { return }
        move(from: [i], to: 0)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) { UserDefaults.standard.set(data, forKey: key) }
        writeRegistry()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func writeRegistry() {
        PlaceRegistry.write(records.map { ($0.id.uuidString, $0.name, $0.latitude, $0.longitude) })
    }

    // MARK: Refreshing

    func refresh(_ place: Place, force: Bool = false) async {
        guard !place.isLoading else { return }
        if !force, let f = place.forecast, !f.isStale(), place.error == nil { return }
        place.isLoading = true
        defer { place.isLoading = false }
        // The phone may move on while a request is in flight. If it has, go again for the new spot.
        while let lat = place.latitude, let lon = place.longitude, !Task.isCancelled {
            func hasMoved() -> Bool { place.latitude != lat || place.longitude != lon }
            do {
                let id = place.id
                let alerts = Task { await NOAAClient.shared.alerts(latitude: lat, longitude: lon) }
                defer { alerts.cancel() }
                let conditions = try await NOAAClient.shared.conditions(latitude: lat, longitude: lon, previous: place.forecast)
                // Alerts are usually a moment behind, and arriving together keeps the page from jumping.
                // If they are slow, the forecast doesn't wait for them.
                let early = Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    if !Task.isCancelled, !hasMoved() { place.forecast = conditions; place.error = nil }
                }
                let forecast = conditions.adding(await alerts.value)
                early.cancel()
                if hasMoved() { continue }
                place.forecast = forecast
                place.error = nil
                if self.place(id) != nil { Task.detached(priority: .utility) { ForecastCache.save(forecast, id: id) } }
            } catch is CancellationError {
            } catch {
                if hasMoved() { continue }
                place.error = error as? ForecastError ?? .noaaDown
            }
            return
        }
    }

    /* The visible page first, then everything else a few at a time. */
    func refreshAll(startingWith id: String?, force: Bool = false) async {
        let first = place(id)
        if let first { await refresh(first, force: force) }
        var queue = pages.filter { $0 !== first }[...]
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<3 {
                guard let p = queue.popFirst() else { break }
                group.addTask { await self.refresh(p, force: force) }
            }
            while await group.next() != nil {
                if let p = queue.popFirst() { group.addTask { await self.refresh(p, force: force) } }
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func moved(to c: CLLocationCoordinate2D) {
        let change = max(abs((current.latitude ?? 999) - c.latitude), abs((current.longitude ?? 999) - c.longitude))
        // Under about a kilometer is the same forecast.
        guard change > 0.01 || current.name.isEmpty || current.forecast == nil else { return }
        if change > 0.25 { current.forecast = nil }
        if change > 0.01 { current.latitude = c.latitude; current.longitude = c.longitude }
        PlaceRegistry.writeCurrent(latitude: c.latitude, longitude: c.longitude)
        Task { await refresh(current, force: change > 0.01) }
        Task {
            let marks = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude))
            // A slow answer for where the phone used to be is no use.
            guard current.latitude.map({ abs($0 - c.latitude) <= 0.01 }) ?? false,
                  let m = marks?.first, let name = m.locality ?? m.subAdministrativeArea ?? m.administrativeArea else { return }
            current.name = name
            PlaceRegistry.currentName = name
        }
    }
}
