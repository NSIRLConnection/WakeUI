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

    func testCheckoutValidatesAndRevealsReceipt() {
        let app = launch("checkout")
        let pay = app.buttons["checkoutPay"]
        XCTAssertTrue(pay.waitForExistence(timeout: 8))
        XCTAssertEqual(pay.label, "Pay $24.00")
        pay.tap()
        let error = app.descendants(matching: .any)["checkoutError"]
        XCTAssertTrue(error.waitForExistence(timeout: 3))
        app.buttons["checkoutSample"].tap()
        XCTAssertFalse(error.exists)
        app.switches["checkoutGift"].tap()
        XCTAssertEqual(pay.label, "Pay $28.00")
        capture("Checkout • sample order")

        // Playing the automated purchase must not submit the interactive form.
        app.buttons["cinematicMode"].tap()
        let receipt = app.staticTexts["checkoutReceipt"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 5))
        app.buttons["stopCinema"].tap()
        XCTAssertTrue(pay.waitForExistence(timeout: 4))
        XCTAssertEqual(pay.label, "Pay $28.00")
        pay.tap()
        XCTAssertTrue(receipt.waitForExistence(timeout: 5))
        XCTAssertEqual(pay.label, "Start again")
        capture("Checkout • receipt")
        pay.tap()
        XCTAssertTrue(app.textFields["checkoutCard"].waitForExistence(timeout: 3))
        XCTAssertEqual(pay.label, "Pay $24.00")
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
        let position = app.sliders["Track position"]
        position.adjust(toNormalizedSliderPosition: 0.55)
        let before = position.normalizedSliderPosition
        app.buttons["cinematicMode"].tap()
        let preview = app.descendants(matching: .any)["previewSong"]
        let advanced = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Afterglow'"), object: preview)
        wait(for: [advanced], timeout: 10)
        app.buttons["stopCinema"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 4))
        XCTAssertEqual(title.label, "Glass Tide")
        XCTAssertEqual(position.normalizedSliderPosition, before, accuracy: 0.01)
        XCTAssertEqual(app.buttons["dailyPlay"].label, "Play music")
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
        app.buttons["cinematicMode"].tap()
        let advanced = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Kyoto'"), object: city)
        wait(for: [advanced], timeout: 9)
        app.buttons["stopCinema"].tap()
        XCTAssertTrue(app.buttons["weatherCity2"].waitForExistence(timeout: 4))
        XCTAssertEqual(city.label, "Sapporo")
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

        let preview = app.buttons["cinematicMode"]
        preview.tap()
        XCTAssertTrue(app.descendants(matching: .any)["oceanPreview2"].waitForExistence(timeout: 9))
        app.buttons["stopCinema"].tap()
        XCTAssertTrue(deeper.waitForExistence(timeout: 4))
        XCTAssertEqual(meter.label, "180 m")

        // A fresh preview starts at the surface without changing the interactive dive.
        preview.tap()
        let surface = app.descendants(matching: .any)["oceanPreview0"]
        XCTAssertTrue(surface.exists || surface.waitForExistence(timeout: 1))
        app.buttons["stopCinema"].tap()
        XCTAssertTrue(deeper.waitForExistence(timeout: 4))
        XCTAssertEqual(meter.label, "180 m")
    }
}
