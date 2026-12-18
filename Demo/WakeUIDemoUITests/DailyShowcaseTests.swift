import XCTest

@MainActor
final class DailyShowcaseTests: XCTestCase {
    private func launch(_ scene: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-showcase", scene]
        app.launchEnvironment["MTL_DEBUG_LAYER"] = "1"
        app.launchEnvironment["METAL_DEVICE_WRAPPER_TYPE"] = "1"
        app.launch()
        return app
    }

    private func capture(_ title: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = title
        item.lifetime = .keepAlways
        add(item)
    }

    func testRecordSelectionStaysSilent() {
        let app = launch("player")
        let title = app.staticTexts["dailySong"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertEqual(title.label, "Halcyon")
        app.buttons["dailyNext"].tap()
        XCTAssertEqual(title.label, "Glass Tide")
        XCTAssertEqual(app.buttons["dailyPlay"].label, "Play music")
        capture("Now Playing • Glass Tide")
        app.buttons["dailyPrevious"].tap()
        XCTAssertEqual(title.label, "Halcyon")
    }

    func testWeatherCitySelectionAndSwipe() {
        let app = launch("weather")
        let city = app.staticTexts["dailyCity"]
        XCTAssertTrue(city.waitForExistence(timeout: 8))
        XCTAssertEqual(city.label, "Bergen")
        app.buttons["weatherCity1"].tap()
        XCTAssertEqual(city.label, "Lisbon")
        app.swipeLeft()
        XCTAssertEqual(city.label, "Sapporo")
        capture("Weather • snow")
    }

    func testBreathingPaceAndReset() {
        let app = launch("breathe")
        let reset = app.buttons["breathReset"]
        XCTAssertTrue(reset.waitForExistence(timeout: 8))
        let pace = app.segmentedControls.firstMatch.buttons.element(boundBy: 3)
        pace.tap()
        XCTAssertTrue(pace.isSelected)
        reset.tap()
        XCTAssertEqual(app.staticTexts["breathCount"].label, "0 complete")
        XCTAssertEqual(app.staticTexts["breathPhase"].label, "Inhale")
        capture("Breathing • inhale")
    }

    func testFitnessKeepsSeparateGoals() {
        let app = launch("fitness")
        let climb = app.buttons["dailyMetric2"]
        let current = app.staticTexts["dailyValue"]
        XCTAssertTrue(climb.waitForExistence(timeout: 8))
        let move = current.label
        climb.tap()
        let initial = current.label
        app.sliders["dailyProgress"].adjust(toNormalizedSliderPosition: 0.95)
        XCTAssertNotEqual(current.label, initial)
        capture("Fitness • climb")
        app.buttons["dailyMetric0"].tap()
        XCTAssertEqual(current.label, move)
    }

    func testDiveToTwilight() {
        let app = launch("depths")
        let deeper = app.buttons["oceanDiveNext"]
        XCTAssertTrue(deeper.waitForExistence(timeout: 8))
        let meter = app.staticTexts["oceanMeter"]
        XCTAssertEqual(meter.label, "0 m")
        deeper.tap()
        let arrived = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "180 m"), object: meter)
        wait(for: [arrived], timeout: 8)
        capture("Ocean Depths • moon jelly")
    }
}
