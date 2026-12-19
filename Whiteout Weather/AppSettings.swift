/* AppSettings.swift
 * Whiteout Weather
 *
 * Units and time format. The app reads UserDefaults.standard, which is also where the
 * iOS Settings page writes, and mirrors both values to the App Group for the widgets.
 */

import Foundation
import Observation
import WidgetKit

enum UnitSystem: String { case us, metric }
enum TimeFormat: String { case twelve = "12", twentyFour = "24" }

@MainActor @Observable
final class AppSettings {
    static let shared = AppSettings()

    var unitSystem: UnitSystem { didSet { if unitSystem != oldValue { save() } } }
    var timeFormat: TimeFormat { didSet { if timeFormat != oldValue { save() } } }

    var units: Units { Units(isMetric: unitSystem == .metric, is24Hour: timeFormat == .twentyFour) }

    private static let group = UserDefaults(suiteName: ForecastCache.groupID)

    private init() {
        let d = UserDefaults.standard
        unitSystem = UnitSystem(rawValue: d.string(forKey: "unitSystem") ?? "") ?? .us
        timeFormat = TimeFormat(rawValue: d.string(forKey: "timeFormat") ?? "") ?? .twelve
    }

    private func save() {
        for d in [UserDefaults.standard, Self.group].compactMap(\.self) {
            d.set(unitSystem.rawValue, forKey: "unitSystem")
            d.set(timeFormat.rawValue, forKey: "timeFormat")
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /* Picks up changes made in the iOS Settings app. */
    func syncFromSystemSettings() {
        let d = UserDefaults.standard
        unitSystem = UnitSystem(rawValue: d.string(forKey: "unitSystem") ?? "") ?? .us
        timeFormat = TimeFormat(rawValue: d.string(forKey: "timeFormat") ?? "") ?? .twelve
        // Changed while the app was closed, nothing above looks different, but the widgets still have the old copy.
        if Self.sharedUnits() != units { save() }
    }

    /* For the widgets, which can only see the mirrored copy. */
    nonisolated static func sharedUnits() -> Units {
        let d = UserDefaults(suiteName: ForecastCache.groupID)
        return Units(isMetric: d?.string(forKey: "unitSystem") == "metric",
                     is24Hour: d?.string(forKey: "timeFormat") == "24")
    }
}
