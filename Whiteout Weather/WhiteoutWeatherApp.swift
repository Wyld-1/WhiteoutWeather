/* WhiteoutWeatherApp.swift
 * Whiteout Weather
 *
 * Entry point: launch, widget links, and keeping forecasts fresh in the foreground and background.
 */

import SwiftUI
import WidgetKit
import BackgroundTasks

@main
struct WhiteoutWeatherApp: App {
    private nonisolated static let refreshID = "com.wildcat.weather.refresh"

    @State private var app = AppState()
    @State private var showWelcome = !UserDefaults.standard.bool(forKey: "hasLaunched")
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView(app: app).accessibilityHidden(showWelcome)
                if showWelcome {
                    WelcomeView {
                        UserDefaults.standard.set(true, forKey: "hasLaunched")
                        withAnimation(Motion.screen) { showWelcome = false }
                        app.places.location.locate()
                    }
                    .transition(.opacity)
                }
            }
            .preferredColorScheme(.dark)
            .onOpenURL(perform: follow)
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await stayFresh()
            }
            .onChange(of: scenePhase) { old, new in
                if new == .background { Self.scheduleRefresh() }
            }
        }
        .backgroundTask(.appRefresh(Self.refreshID)) { await Self.refreshInBackground() }
    }

    /* Runs while the app is on screen: now, then every fifteen minutes. */
    private func stayFresh() async {
        Haptics.prepare()
        app.settings.syncFromSystemSettings()
        // Opening the app tomorrow should start on tomorrow.
        let today = Calendar.current.startOfDay(for: .now).timeIntervalSince1970
        if UserDefaults.standard.double(forKey: "lastDayOpened") != today {
            UserDefaults.standard.set(today, forKey: "lastDayOpened")
            app.dayIndex = 0
        }
        while !Task.isCancelled {
            if !showWelcome { app.places.location.locate() }
            await app.places.refreshAll(startingWith: app.pageID)
            try? await Task.sleep(for: .seconds(15 * 60 + 5))
        }
    }

    /* wildcat-weather://location/{id}, sent by the widgets. */
    private func follow(_ url: URL) {
        guard url.host == "location", let place = app.places.place(url.lastPathComponent),
              app.places.pages.contains(where: { $0.id == place.id }) else { return }
        app.pageID = place.id
        app.screen = .board
        app.dayIndex = 0
    }

    // MARK: Background

    private nonisolated static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private nonisolated static func refreshInBackground() async {
        scheduleRefresh()
        await withTaskGroup(of: Void.self) { group in
            for id in PlaceRegistry.allIDs {
                guard let c = PlaceRegistry.coordinate(id) else { continue }
                group.addTask {
                    if let f = try? await NOAAClient.shared.forecast(latitude: c.latitude, longitude: c.longitude,
                                                                           previous: ForecastCache.load(id)) {
                        ForecastCache.save(f, id: id)
                    }
                }
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}
