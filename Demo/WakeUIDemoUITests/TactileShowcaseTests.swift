import XCTest

@MainActor
final class TactileShowcaseTests: XCTestCase {
    private func launch(_ id: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-showcase", id]
        app.launchEnvironment["MTL_DEBUG_LAYER"] = "1"
        app.launchEnvironment["METAL_DEVICE_WRAPPER_TYPE"] = "1"
        app.launch()
        return app
    }

    private func capture(_ name: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = name
        item.lifetime = .keepAlways
        add(item)
    }

    func testTypeSpecimen() {
        let app = launch("type")
        let next = app.buttons["typeNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        app.buttons["Mono"].tap()
        app.sliders["Weight"].adjust(toNormalizedSliderPosition: 1)
        app.sliders["Tracking"].adjust(toNormalizedSliderPosition: 0.65)
        next.tap()
        let word = app.staticTexts.matching(NSPredicate(format: "identifier == 'typeSpecimen' AND label == 'DRIFT'"))
        XCTAssertTrue(word.firstMatch.waitForExistence(timeout: 3))
        capture("Type • DRIFT")
    }

    func testClockFormatAndCity() {
        let app = launch("clock")
        XCTAssertTrue(app.staticTexts["clockSecond"].waitForExistence(timeout: 8))
        app.buttons["12h"].tap()
        let suffix = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["AM", "PM"]))
        XCTAssertTrue(suffix.firstMatch.waitForExistence(timeout: 3))
        app.buttons["clockCity"].tap()
        app.buttons["Tokyo"].tap()
        XCTAssertTrue(app.buttons["clockCity"].label.contains("Tokyo"))
        capture("Clock • Tokyo")
    }

    func testInvisibleInkBrushAndReveal() {
        let app = launch("invisible")
        let reveal = app.buttons["inkReveal"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 8))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.44))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.44))
        start.press(forDuration: 0.1, thenDragTo: end)
        capture("Invisible • brush")
        reveal.tap()
        XCTAssertEqual(reveal.label, "Hide")
        app.buttons["inkNext"].tap()
        XCTAssertEqual(reveal.label, "Reveal")
        reveal.tap()
        XCTAssertTrue(app.staticTexts["Bird"].waitForExistence(timeout: 3))
        app.buttons["inkErase"].tap()
        XCTAssertEqual(reveal.label, "Reveal")
    }

    func testKeyboardInsertionAndDelete() {
        let app = launch("keyboard")
        let word = app.staticTexts["keyboardWord"]
        XCTAssertTrue(word.waitForExistence(timeout: 8))
        app.buttons["keyboardClear"].tap()
        for key in ["A", "B", "Left", "C"] { app.buttons["key" + key].tap() }
        XCTAssertEqual(word.label, "ACB")
        app.buttons["keyDelete"].tap()
        XCTAssertEqual(word.label, "AB")
        capture("Keyboard • insertion point")
    }

    func testTunnelComparison() {
        let app = launch("tunnel")
        let compare = app.buttons["tunnelCompare"]
        XCTAssertTrue(compare.waitForExistence(timeout: 8))
        compare.tap()
        let lane = app.buttons["tunnelB"]
        XCTAssertTrue(lane.waitForExistence(timeout: 3))
        lane.tap()
        app.buttons["Custom"].tap()
        app.buttons["tunnelUse"].tap()
        XCTAssertTrue(lane.label.contains("Custom"))
        app.sliders["Angle"].adjust(toNormalizedSliderPosition: 0.3)
        app.buttons["tunnelDye"].tap()
        capture("Tunnel • compare custom silhouette")
        compare.tap()
        XCTAssertTrue(lane.waitForNonExistence(timeout: 3))
    }
}
