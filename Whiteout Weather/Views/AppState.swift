/* AppState.swift
 * Whiteout Weather
 *
 * What is on screen right now: which page, which day, what is open.
 */

import SwiftUI

@MainActor @Observable
final class AppState {
    enum Screen { case board, home, search }

    let places: PlaceStore
    let settings = AppSettings.shared

    var screen: Screen = .board
    var weekIsOpen = false
    // The two menus. Remembered between launches, and the same for every day and resort.
    var wordsAreOpen = UserDefaults.standard.bool(forKey: "wordsAreOpen") { didSet { UserDefaults.standard.set(wordsAreOpen, forKey: "wordsAreOpen") } }
    var hoursAreOpen = UserDefaults.standard.bool(forKey: "hoursAreOpen") { didSet { UserDefaults.standard.set(hoursAreOpen, forKey: "hoursAreOpen") } }
    var weekPull: CGFloat = 0       // a finger on the dock, as a share of the week's height
    var dayIndex = 0
    var pageID: String? { didSet { if let pageID { UserDefaults.standard.set(pageID, forKey: "lastPage") } } }

    @ObservationIgnored private var searchCameFrom: Screen = .board

    init() {
        let last = UserDefaults.standard.string(forKey: "lastPage")
        let store = PlaceStore(selectedID: last)
        places = store
        pageID = store.pages.contains { $0.id == last } ? last : store.pages.first?.id
    }

    var units: Units { settings.units }

    func openHome() { show(.home) }
    func openSearch() { searchCameFrom = screen == .search ? .board : screen; show(.search) }
    func closeSearch() { show(searchCameFrom) }

    func show(_ next: Screen) {
        Haptics.tap()
        withAnimation(Motion.screen) { screen = next }
        if next != .board { closeWeek(haptic: false) }
    }

    func open(_ place: Place) {
        pageID = place.id
        show(.board)
    }

    /* 0 folded, 1 open. Everything that moves with the dock follows this. */
    var weekProgress: CGFloat { min(1, max(0, (weekIsOpen ? 1 : 0) + weekPull)) }

    func setWeek(open: Bool) {
        guard open != weekIsOpen else { return }
        Haptics.expand()
        withAnimation(Motion.unroll) { weekIsOpen = open }
    }

    func closeWeek(haptic: Bool = true) {
        guard weekIsOpen else { return }
        if haptic { setWeek(open: false) } else { withAnimation(Motion.unroll) { weekIsOpen = false } }
    }

    /* One page left or right. */
    func step(_ by: Int) {
        let pages = places.pages
        guard let i = pages.firstIndex(where: { $0.id == pageID }), pages.indices.contains(i + by) else { return }
        Haptics.select()
        withAnimation(Motion.screen) { pageID = pages[i + by].id }
    }

    /* Keeps the page valid after a removal or a location change. */
    func repairPage() {
        if places.pages.contains(where: { $0.id == pageID }) { return }
        pageID = places.pages.first?.id
    }
}

enum Motion {
    static var reduced: Bool { UIAccessibility.isReduceMotionEnabled }
    static var screen: Animation { reduced ? .easeInOut(duration: 0.18) : .spring(duration: 0.34, bounce: 0) }
    static var unroll: Animation { reduced ? .easeInOut(duration: 0.18) : .spring(duration: 0.42, bounce: 0.12) }
}
