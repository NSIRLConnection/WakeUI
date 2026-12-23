import XCTest

@MainActor
final class BenchTests: XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-showBench"]
        app.launchEnvironment["MTL_DEBUG_LAYER"] = "1"
        app.launchEnvironment["METAL_DEVICE_WRAPPER_TYPE"] = "1"
        app.launch()
        return app
    }

    func testResizingInterruptsRun() {
        let app = launch()
        let run = app.buttons["benchRun"]
        XCTAssertTrue(run.waitForExistence(timeout: 8))
        let setup = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        setup.name = "Bench setup"
        setup.lifetime = .keepAlways
        add(setup)
        if !run.isHittable { app.swipeUp() }
        run.tap()
        XCTAssertTrue(app.buttons["benchCancel"].waitForExistence(timeout: 6))
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.staticTexts["benchNotice"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["benchExport"].exists)
    }

    func testCancelAndMeasureOneRate() {
        let app = launch()
        let run = app.buttons["benchRun"]
        XCTAssertTrue(run.waitForExistence(timeout: 8))
        if !run.isHittable { app.swipeUp() }
        run.tap()
        let cancel = app.buttons["benchCancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 6))
        cancel.tap()
        XCTAssertTrue(app.staticTexts["benchNotice"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["benchExport"].exists)

        // A 60 Hz display still exercises all samples at a requested 120 fps.
        let picker = app.segmentedControls.firstMatch
        let rate = picker.buttons.element(boundBy: 3)
        if !rate.isHittable { app.swipeUp() }
        rate.tap()
        XCTAssertTrue(rate.isSelected)
        if !run.isHittable { app.swipeUp() }
        run.tap()
        XCTAssertTrue(cancel.waitForExistence(timeout: 6))
        let summary = app.staticTexts["benchSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 75))
        XCTAssertTrue(summary.label.contains("720"))
        let conditions = app.staticTexts["benchConditions"].label
        XCTAssertTrue(conditions.contains("once per block"))
        XCTAssertTrue(conditions.contains("Thermal state"))
        XCTAssertTrue(conditions.contains("Low Power Mode"))
        XCTAssertTrue(app.buttons["benchExport"].isEnabled)
        let result = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        result.name = "Bench • one requested rate"
        result.lifetime = .keepAlways
        add(result)
        app.buttons["benchReset"].tap()
        XCTAssertTrue(run.waitForExistence(timeout: 4))
    }
}
