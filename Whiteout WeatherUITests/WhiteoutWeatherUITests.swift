/* WhiteoutWeatherUITests.swift
 * Walks the app the way a skier would, against live NOAA data.
 * Set SHOTS to a folder to keep a picture of every step.
 */

import XCTest

final class WhiteoutWeatherUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    // MARK: Helpers

    private static let resorts: [(String, Double, Double)] = [
        ("Stevens Pass", 47.7448, -121.09), ("Crystal Mountain", 46.9282, -121.5073), ("White Pass", 46.638, -121.3924),
        ("Mission Ridge", 47.2928, -120.3997), ("Mt. Baker", 48.8599, -121.6731),
    ]

    /* Starts on a given list of resorts without touching what is really saved. */
    private func launch(saved: Bool = true, page: String? = nil, extra: [String] = []) {
        let ids = (0..<5).map { "00000000-0000-0000-0000-00000000000\($0)" }
        let list = zip(ids, Self.resorts).map {
            ["id": $0, "name": $1.0, "latitude": $1.1, "longitude": $1.2, "isSkiResort": true] as [String: Any]
        }
        let data = try! JSONSerialization.data(withJSONObject: saved ? list : [])
        app.launchArguments = ["-hasLaunched", "YES", "-savedLocations", "<" + data.map { String(format: "%02x", $0) }.joined() + ">",
                               "-lastPage", page ?? ids[1]] + extra
        app.launch()
    }

    private func shot(_ name: String) {
        let image = app.screenshot()
        if let folder = ProcessInfo.processInfo.environment["SHOTS"] {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: folder).appending(path: "\(name).png"))
        }
    }

    private func day(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS 'snow'", prefix)).firstMatch
    }

    private var week: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Top gust'")).firstMatch
    }

    private func header(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS 'this week'", name)).firstMatch
    }

    /* The bar, held by its page marks. */
    private var bar: XCUIElement { app.descendants(matching: .any)["Page"].firstMatch }
    private var weekIsUp: Bool { week.exists && week.isHittable }

    // MARK: The board

    @MainActor func testBoardWeekAndSwipe() {
        launch()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 20))
        shot("01-board")

        // Every column answers across its full height, including the empty part above a short bar.
        let days = app.buttons.matching(NSPredicate(format: "(label CONTAINS 'of snow' OR label CONTAINS 'no new snow') AND NOT label CONTAINS 'this week' AND NOT label CONTAINS 'in 7 days'"))
        XCTAssertEqual(days.count, 7)
        for (i, height) in [(6, 0.06), (3, 0.3), (5, 0.06), (1, 0.95), (0, 0.06)] {
            let d = days.element(boundBy: i)
            d.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: height)).tap()
            XCTAssertTrue(d.isSelected, "\(d.label) at \(height)")
        }
        days.element(boundBy: 3).tap()
        sleep(1)
        shot("02-quiet-day")
        days.element(boundBy: 1).tap()
        shot("02-sunday")

        header("Crystal Mountain").tap()
        XCTAssertTrue(week.waitForExistence(timeout: 3))
        sleep(1)
        shot("03-week")
        XCTAssertTrue(weekIsUp)
        app.buttons["Close the week"].tap()
        sleep(1)
        XCTAssertFalse(weekIsUp)

        // The bar stays exactly where it is while the resorts slide by.
        let before = bar.frame
        bar.swipeLeft()
        XCTAssertTrue(header("White Pass").waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertEqual(bar.frame, before)
        XCTAssertTrue(header("White Pass").isHittable)
        shot("04-swiped")

        // Everything about the day is on the page. Only a warning folds, and there isn't always one.
        let warning = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Warning' OR label ENDSWITH 'Advisory' OR label ENDSWITH 'Watch'")).firstMatch
        if warning.exists {
            warning.tap()
            sleep(1)
            shot("05-warning")
            XCTAssertEqual(warning.value as? String, "Open")
            warning.tap()
            sleep(1)
        }
        app.swipeUp()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Hourly"].exists)
        shot("05-scrolled")

        // A row in the week turns the page to its day and puts the week away. Pulled from the snowbank this time.
        days.element(boundBy: 5).swipeUp()
        XCTAssertTrue(week.waitForExistence(timeout: 3))
        sleep(1)
        app.buttons.matching(NSPredicate(format: "label CONTAINS ', high '")).element(boundBy: 4).tap()
        sleep(1)
        XCTAssertTrue(days.element(boundBy: 4).isSelected)
        shot("06-picked")
    }

    /* Pet him, wait for his thought, follow it to the resort. */
    @MainActor func testWhiteoutTalks() {
        launch()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 20))
        sleep(6)
        app.buttons["Lodge, all resorts"].tap()
        sleep(1)
        let dog = app.buttons["Whiteout, the lodge dog"]
        let said = app.buttons["What Whiteout said"]
        var lines: [String] = []
        for i in 0..<3 {
            dog.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.4)).tap()
            if i == 0 { usleep(500_000); shot("15-thinking") }
            sleep(6)
            XCTAssertTrue(said.exists)
            lines.append(said.label)
            shot("16-said-\(i)")
        }
        XCTAssertEqual(Set(lines).count, 3, "\(lines)")
        // By position: on iOS 18 the tool's tap on the element itself never arrives, though a real touch does.
        said.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
        sleep(2)
        shot("17-followed")
        XCTAssertTrue(app.buttons["Search"].isHittable)
        XCTAssertFalse(said.exists)
    }

    @MainActor func testPullDockUp() {
        launch()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 20))
        sleep(1)
        // Opens from the page marks, closes from the handle on top of the week.
        func pull(_ dy: CGFloat, _ speed: XCUIGestureVelocity, hold: Double = 0) {
            let grip = isOpen() ? app.buttons["Close the week"] : bar
            let from = grip.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(.init(dx: 0, dy: dy)), withVelocity: speed, thenHoldForDuration: hold)
            sleep(1)
        }
        func isOpen() -> Bool { weekIsUp }

        pull(-60, .fast)
        XCTAssertTrue(isOpen(), "A short flick opens it")
        shot("07-pulled")
        pull(50, .fast)
        XCTAssertFalse(isOpen(), "A short flick closes it")
        pull(-130, .slow, hold: 0.4)
        XCTAssertTrue(isOpen(), "Halfway, then let go, opens it")
        pull(130, .slow, hold: 0.4)
        XCTAssertFalse(isOpen(), "Halfway down, then let go, closes it")
        pull(-30, .slow, hold: 0.4)
        XCTAssertFalse(isOpen(), "A nudge does nothing, and isn't a tap")
    }

    /* Sideways on the board is the day. On the bar it is the resort. */
    @MainActor func testSwipesAndDots() {
        launch()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 20))
        let days = app.buttons.matching(NSPredicate(format: "(label CONTAINS 'of snow' OR label CONTAINS 'no new snow') AND NOT label CONTAINS 'this week' AND NOT label CONTAINS 'in 7 days'"))
        XCTAssertTrue(days.element(boundBy: 0).isSelected)
        app.swipeLeft()
        XCTAssertTrue(days.element(boundBy: 1).isSelected)
        // Starting on the snowbank turns the day too, without also being a tap.
        days.element(boundBy: 5).swipeLeft()
        XCTAssertTrue(days.element(boundBy: 2).isSelected)
        // A quick swipe back is a day, never the system's zoom back to the Lodge, even on the first day.
        app.swipeRight()
        app.swipeRight()
        app.swipeRight()
        XCTAssertTrue(days.element(boundBy: 0).isSelected)
        XCTAssertTrue(header("Crystal Mountain").exists)

        // Six marks, 34 points each: location, then the five resorts. Straight to the one that was touched.
        let dots = app.descendants(matching: .any)["Page"].firstMatch
        func tapDot(_ i: Int) {
            dots.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).withOffset(.init(dx: (CGFloat(i) - 2.5) * 34, dy: 0)).tap()
            sleep(1)
        }
        tapDot(5)
        XCTAssertTrue((dots.value as? String ?? "").hasPrefix("Mt. Baker"), "\(dots.value ?? "")")
        shot("08-dot")
        tapDot(1)
        XCTAssertTrue((dots.value as? String ?? "").hasPrefix("Stevens Pass"), "\(dots.value ?? "")")
        dots.swipeLeft()
        sleep(1)
        XCTAssertTrue((dots.value as? String ?? "").hasPrefix("Crystal Mountain"), "\(dots.value ?? "")")
    }

    /* Pull down or pinch, and Apple's zoom drops the resort back into its row. */
    @MainActor func testBackToTheLodge() {
        launch()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 20))
        sleep(1)
        let edit = app.buttons["Settings"]
        func pull(from y: CGFloat, by dy: CGFloat, _ speed: XCUIGestureVelocity, hold: Double = 0) {
            let from = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0)).withOffset(.init(dx: 0, dy: y))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(.init(dx: 0, dy: dy)), withVelocity: speed, thenHoldForDuration: hold)
            sleep(1)
        }
        // On iPad the tool calls covered buttons hittable, so go by whether the bar has left its place.
        let place = bar.frame
        func isOnLodge() -> Bool {
            (!bar.exists || bar.frame != place) && edit.isHittable
        }
        func reopen() {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Crystal Mountain' AND label CONTAINS 'in 7 days'")).firstMatch.tap()
            sleep(1)
            XCTAssertFalse(isOnLodge())
        }

        pull(from: 250, by: 50, .slow, hold: 0.4)
        XCTAssertFalse(isOnLodge(), "A small pull springs back")
        pull(from: 250, by: 120, .fast)     // by hand 85 points is enough. The tool's flick lands slower.
        XCTAssertTrue(isOnLodge(), "A flick down from the page")
        shot("09-lodge")
        // Here a pull refreshes everything.
        pull(from: 300, by: 330, 500)
        XCTAssertTrue(isOnLodge())
        // While the refresh is still running, a touch only stops the list. Give NOAA time to answer.
        sleep(4)
        reopen()

        // Scrolled down, a pull only scrolls. The grab bar still works.
        app.swipeUp()
        sleep(1)
        pull(from: 300, by: 60, .slow, hold: 0.2)
        XCTAssertFalse(isOnLodge(), "Not at the top yet")
        pull(from: 62, by: 220, .slow)
        XCTAssertTrue(isOnLodge(), "The grab bar")
        reopen()
        app.swipeDown()
        sleep(1)
        if !isOnLodge() { app.swipeDown(); sleep(1) }
        XCTAssertTrue(isOnLodge())
        reopen()

        app.pinch(withScale: 0.85, velocity: -0.4)
        sleep(1)
        XCTAssertFalse(isOnLodge(), "A small pinch springs back")
        app.pinch(withScale: 0.4, velocity: -2)
        sleep(1)
        XCTAssertTrue(isOnLodge(), "A pinch")
    }

    // MARK: Home

    @MainActor func testHomeOpensAResort() {
        launch()
        app.buttons["Lodge, all resorts"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'White Pass'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        sleep(2)
        // The closed page is gone, Lodge button and all.
        XCTAssertFalse(app.buttons["Lodge, all resorts"].exists)
        shot("10-home")
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Units"].waitForExistence(timeout: 3))
        sleep(1)
        shot("14-settings")
        app.buttons["Done"].tap()
        sleep(1)
        row.tap()
        XCTAssertTrue(header("White Pass").waitForExistence(timeout: 10))
        sleep(1)
        XCTAssertTrue(header("White Pass").isHittable)
        shot("11-opened")
        // The Lodge's buttons are covered. A touch where one was stays on the resort.
        let settings = app.buttons["Settings"].frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(.init(dx: settings.midX, dy: settings.midY)).tap()
        sleep(1)
        XCTAssertFalse(app.staticTexts["Units"].exists)
        // The resort's name may be what's there, and touching that raises the week.
        if weekIsUp { app.buttons["Close the week"].tap(); sleep(1) }
        XCTAssertTrue(header("White Pass").isHittable)
        app.buttons["Lodge, all resorts"].tap()
        sleep(1)
        XCTAssertTrue(app.buttons["Settings"].isHittable)
    }

    /* The Lodge is a real list: swipe a resort away, undo it, and drag to reorder. */
    @MainActor func testEditAndUndo() {
        launch()
        app.buttons["Lodge, all resorts"].tap()
        func row(_ name: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS 'in 7 days'", name)).firstMatch
        }
        XCTAssertTrue(row("White Pass").waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertFalse(app.buttons["Edit list"].exists)
        row("White Pass").swipeLeft()
        sleep(1)
        shot("12-swipe")
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 2))
        XCTAssertFalse(row("White Pass").exists)
        sleep(1)
        shot("13-undo")
        app.buttons["Undo"].tap()
        XCTAssertTrue(row("White Pass").waitForExistence(timeout: 2))
        sleep(1)

        // Hold Mt. Baker and drag it above Stevens Pass.
        let baker = row("Mt. Baker"), stevens = row("Stevens Pass")
        XCTAssertGreaterThan(baker.frame.minY, stevens.frame.minY)
        baker.press(forDuration: 0.8, thenDragTo: stevens, withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(1)
        shot("13-moved")
        XCTAssertLessThan(baker.frame.minY, stevens.frame.minY)
    }

    // MARK: Search

    @MainActor func testSearchFromAResort() {
        launch()
        app.buttons["Search"].tap()
        let field = app.textFields["Resort or town"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: 3), "Opening search is asking to type")
        shot("20-search")
        field.typeText("bachelor")
        let row = app.buttons["Mt. Bachelor, Oregon"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        sleep(2)
        shot("21-typed")
        app.buttons["Mt. Bachelor, Oregon"].tap()
        sleep(1)
        shot("22-added")
        row.tap()
        XCTAssertTrue(app.staticTexts["Mt. Bachelor"].waitForExistence(timeout: 5) || header("Mt. Bachelor").waitForExistence(timeout: 20))
        sleep(4)
        shot("23-new-resort")
    }

    @MainActor func testTownSearch() {
        launch()
        app.buttons["Search"].tap()
        let field = app.textFields["Resort or town"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("leavenworth")
        let town = app.buttons.matching(NSPredicate(format: "label CONTAINS 'WA' AND label CONTAINS 'United States'")).firstMatch
        XCTAssertTrue(town.waitForExistence(timeout: 8))
        shot("24-town")
        town.tap()
        sleep(2)
        XCTAssertTrue(field.exists, "Adding stays in Search, the same as for a resort")
        town.tap()
        XCTAssertTrue(header("Leavenworth").waitForExistence(timeout: 20))
        shot("25-town-added")
    }

    // MARK: Touch targets

    @MainActor func testNothingIsSmall() {
        launch()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 20))
        check("board")
        header("Crystal Mountain").tap()
        sleep(1)
        XCTAssertGreaterThanOrEqual(app.buttons["Close the week"].frame.height, 48)
        app.buttons["Close the week"].tap()
        sleep(1)
        app.buttons["Lodge, all resorts"].tap()
        sleep(1)
        check("home")
        app.buttons["Search resorts and towns"].tap()
        // The keyboard comes up by itself, and its keys are Apple's to size. Put it away first.
        if app.keyboards.element.waitForExistence(timeout: 3) { app.typeText("\n") }
        sleep(1)
        check("search")
    }

    private func check(_ screen: String) {
        let frame = app.frame
        for b in app.buttons.allElementsBoundByIndex where b.exists && b.isHittable && frame.contains(b.frame) {
            // On iPad the tool still lists the folded-away bar. testHomeOpensAResort checks that it can't be touched.
            if b.label == "Close the week" { continue }     // measured with the week up
            if screen != "board", b.label.contains("this week") || ["Lodge, all resorts", "Search"].contains(b.label) { continue }
            XCTAssertGreaterThanOrEqual(b.frame.height, 48, "\(screen): \(b.label)")
            XCTAssertGreaterThanOrEqual(b.frame.width, 44, "\(screen): \(b.label)")
        }
    }

    /* The week is taller than the screen with large text. It has to stop above the bar, scroll, and still close. */
    @MainActor func testLargeText() {
        launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        let h = header("Crystal Mountain")
        XCTAssertTrue(h.waitForExistence(timeout: 20))
        sleep(1)
        shot("40-large")
        h.tap()
        sleep(1)
        shot("41-large-week")
        app.swipeUp()
        sleep(1)
        shot("42-large-week-scrolled")
        app.buttons["Close the week"].tap()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 3))
        app.buttons["Lodge, all resorts"].tap()
        sleep(1)
        shot("43-large-home")
    }

    // MARK: First run

    @MainActor func testWelcome() {
        app.launchArguments = ["-hasLaunched", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["Get started"].waitForExistence(timeout: 5))
        shot("30-welcome")
    }

    // MARK: Speed

    @MainActor func testSwipingIsSmooth() {
        launch()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 20))
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric]) {
            app.swipeLeft(velocity: .fast); app.swipeRight(velocity: .fast)
        }
    }

    @MainActor func testLaunchSpeed() {
        measure(metrics: [XCTApplicationLaunchMetric()]) { launch() }
    }
}
