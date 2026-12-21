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
    var weekPull: CGFloat = 0       // a finger on the bar, as a share of the week's height
    var showsSettings = false
    // Measured by the bar, read by the gestures.
    @ObservationIgnored var barHeight: CGFloat = 0
    @ObservationIgnored var driftHeight: CGFloat = 0
    @ObservationIgnored var weekHeight: CGFloat = 300
    @ObservationIgnored var weekScrolls = false
    var dayIndex = 0
    var pageID: String? {
        didSet {
            if pageID != oldValue { previousPageID = oldValue }
            if let pageID { UserDefaults.standard.set(pageID, forKey: "lastPage") }
        }
    }
    private(set) var previousPageID: String?

    private var searchCameFrom: Screen = .board

    /* Home is showing, even if Search is over it. */
    var isHome: Bool { screen == .home || (screen == .search && searchCameFrom == .home) }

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
        // One beat for the pager to turn while it is hidden, so the right resort grows out of the row.
        Task { show(.board) }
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

    var hasWeek: Bool { !(places.place(pageID)?.forecast?.upcoming().isEmpty ?? true) }

    func dragWeek(up: CGFloat) {
        let share = up / max(1, weekHeight)
        weekPull = weekIsOpen ? max(-1, share) : max(0, share)
    }

    /* Goes by where the finger was headed, so a short flick carries all the way and a slow nudge doesn't.
     * A slow drag only has to get a third of the way. */
    func releaseWeek(velocity: CGFloat) {
        // In points, so a taller week doesn't take a harder flick.
        let headed = weekPull * weekHeight + velocity * 0.15, enough = min(weekHeight, 300) * 0.35
        let open = weekIsOpen ? headed > -enough : headed > enough
        if open != weekIsOpen { Haptics.expand() }
        withAnimation(Motion.unroll) { weekPull = 0; weekIsOpen = open }
    }

    /* The system has already zoomed the page back into its row: only the state follows. */
    func closeBoard() {
        guard screen == .board else { return }
        screen = .home
        closeWeek(haptic: false)
    }

    func pickDay(_ i: Int) {
        guard i != dayIndex else { return }
        Haptics.select()
        withAnimation(.snappy(duration: 0.2)) { dayIndex = i }
    }

    func stepDay(_ by: Int) {
        let count = places.place(pageID)?.forecast?.upcoming().count ?? 0
        let next = min(dayIndex, count - 1) + by
        guard (0..<count).contains(next) else { return }
        pickDay(next)
    }

    func goTo(page index: Int) {
        let pages = places.pages
        guard pages.indices.contains(index), pages[index].id != pageID else { return }
        Haptics.select()
        withAnimation(Motion.screen) { pageID = pages[index].id }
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
