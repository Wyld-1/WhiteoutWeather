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
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Average'")).firstMatch
    }

    private func header(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS 'this week'", name)).firstMatch
    }

    // MARK: The board

    @MainActor func testBoardWeekAndSwipe() {
        launch()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 20))
        shot("01-board")

        // Every column answers across its full height, including the empty part above a short bar.
        let days = app.buttons.matching(NSPredicate(format: "(label CONTAINS 'of snow' OR label CONTAINS 'no new snow') AND NOT label CONTAINS 'this week'"))
        XCTAssertEqual(days.count, 7)
        for (i, height) in [(6, 0.06), (3, 0.3), (5, 0.06), (1, 0.95), (0, 0.06)] {
            let d = days.element(boundBy: i)
            d.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: height)).tap()
            XCTAssertTrue(d.isSelected, "\(d.label) at \(height)")
        }
        days.element(boundBy: 1).tap()
        shot("02-sunday")

        header("Crystal Mountain").tap()
        XCTAssertTrue(week.waitForExistence(timeout: 3))
        sleep(1)
        shot("03-week")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Crystal Mountain'")).firstMatch.tap()
        sleep(1)

        // The dock stays exactly where it is. Only its words change.
        let before = header("Crystal Mountain").frame
        app.swipeLeft()
        XCTAssertTrue(header("White Pass").waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertEqual(header("White Pass").frame, before)
        XCTAssertTrue(header("White Pass").isHittable)
        shot("04-swiped")

        // Opened here, the menus are open on the next resort and after a relaunch.
        app.buttons["NOAA forecast"].tap()
        sleep(1)
        app.swipeUp()
        sleep(1)
        shot("05-words")
        app.swipeRight()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertEqual(app.buttons["NOAA forecast"].value as? String, "Open")
        app.buttons["NOAA forecast"].tap()
        app.buttons["Hour by hour"].tap()
        sleep(1)
        app.terminate()
        launch()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 20))
        XCTAssertEqual(app.buttons["NOAA forecast"].value as? String, "Closed")
        XCTAssertEqual(app.buttons["Hour by hour"].value as? String, "Open")
        app.swipeUp()
        sleep(1)
        shot("06-hours")
        app.buttons["Hour by hour"].tap()
    }

    @MainActor func testPullDockUp() {
        launch()
        let h = header("Crystal Mountain")
        XCTAssertTrue(h.waitForExistence(timeout: 20))
        let top = h.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 0.5))
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(.init(dx: 0, dy: -350)))
        sleep(1)
        XCTAssertTrue(week.exists)
        shot("07-pulled")
    }

    // MARK: Home

    @MainActor func testHomeOpensAResort() {
        launch()
        app.buttons["Home, all resorts"].tap()
        let baker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mt. Baker'")).firstMatch
        XCTAssertTrue(baker.waitForExistence(timeout: 5))
        sleep(6)
        shot("10-home")
        baker.tap()
        XCTAssertTrue(header("Mt. Baker").waitForExistence(timeout: 10))
        sleep(1)
        XCTAssertTrue(header("Mt. Baker").isHittable)
        shot("11-opened")
    }

    @MainActor func testEditAndUndo() {
        launch()
        app.buttons["Home, all resorts"].tap()
        let edit = app.buttons["Edit list"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        for _ in 0..<3 where !edit.isHittable { app.swipeUp() }
        edit.tap()
        sleep(1)
        shot("12-edit")
        app.buttons["Remove White Pass"].tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["Remove White Pass"].exists)
        sleep(1)
        shot("13-undo")
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.buttons["Remove White Pass"].waitForExistence(timeout: 2))
    }

    // MARK: Search

    @MainActor func testSearchFromAResort() {
        launch()
        app.buttons["Search"].tap()
        let field = app.textFields["Resort or town"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertFalse(app.keyboards.element.exists, "The keyboard should wait to be asked for")
        shot("20-search")
        field.tap()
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
        app.buttons["Home, all resorts"].tap()
        sleep(1)
        check("home")
        app.buttons["Search resorts and towns"].tap()
        sleep(1)
        check("search")
    }

    private func check(_ screen: String) {
        let frame = app.frame
        for b in app.buttons.allElementsBoundByIndex where b.exists && b.isHittable && frame.contains(b.frame) {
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
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Crystal Mountain'")).firstMatch.tap()
        XCTAssertTrue(header("Crystal Mountain").waitForExistence(timeout: 3))
        app.buttons["Home, all resorts"].tap()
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
