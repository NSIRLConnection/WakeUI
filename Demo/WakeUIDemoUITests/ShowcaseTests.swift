import XCTest

@MainActor
final class ShowcaseTests: XCTestCase {
    private func launch(_ scene: String? = nil) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        if let scene { app.launchArguments = ["-showcase", scene] }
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

    func testBrowserAndCinema() {
        let app = launch()
        let open = app.buttons["openShowcase"]
        XCTAssertTrue(open.waitForExistence(timeout: 6))
        open.tap()
        let card = app.buttons["showcase.aquarium"]
        XCTAssertTrue(card.waitForExistence(timeout: 6))
        capture("Showcase browser")
        app.buttons["Apps"].tap()
        XCTAssertFalse(card.exists)
        app.buttons["Experiments"].tap()
        card.tap()
        let pause = app.buttons["scenePlayback"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        XCTAssertEqual(pause.label, "Resume")
        pause.tap()
        app.buttons["cinematicMode"].tap()
        let stop = app.buttons["stopCinema"]
        XCTAssertTrue(stop.waitForExistence(timeout: 4))
        capture("Cinematic Mode")
        stop.tap()
        app.buttons["backToShowcases"].tap()
        app.buttons["playTour"].tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 4))
        stop.tap()
        app.buttons["closeShowcases"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }

    func testGalleryAndWallpaper() {
        let app = launch("gallery")
        let next = app.buttons["Next photo"]
        XCTAssertTrue(next.waitForExistence(timeout: 6))
        next.tap()
        XCTAssertEqual(app.staticTexts["galleryTitle"].label, "Southern Ring")
        app.sliders["Refraction"].adjust(toNormalizedSliderPosition: 0.4)
        capture("Gallery")
        app.buttons["cinematicMode"].tap()
        let exit = app.buttons["stopCinema"]
        XCTAssertTrue(exit.waitForExistence(timeout: 4))
        exit.tap()
        XCTAssertEqual(app.staticTexts["galleryTitle"].label, "Southern Ring")
        app.buttons["scenePlayback"].tap()
        app.buttons["exportScene"].tap()
        app.buttons["Export wallpaper"].tap()
        XCTAssertTrue(app.buttons["shareArtwork"].waitForExistence(timeout: 10))
        capture("Gallery wallpaper")
        app.buttons["Done"].tap()
        let previous = app.buttons["Previous photo"]
        XCTAssertTrue(previous.waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["scenePlayback"].label, "Resume")
        previous.tap()
        XCTAssertEqual(app.staticTexts["galleryTitle"].label, "Cosmic Cliffs")
    }

    func testPaintAndRecord() {
        let app = launch("canvas")
        let pin = app.buttons["brush.Stone"]
        XCTAssertTrue(pin.waitForExistence(timeout: 8))
        pin.tap()
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.44))
        center.tap()
        let undo = app.buttons["Undo pin"]
        XCTAssertTrue(undo.isEnabled)
        app.buttons["brush.Source"].tap()
        center.withOffset(CGVector(dx: 80, dy: 55)).tap()
        undo.tap()
        app.buttons["brush.Whirl"].tap()
        center.press(forDuration: 0.1, thenDragTo: center.withOffset(CGVector(dx: 70, dy: -160)))
        capture("Canvas tools")
        app.buttons["exportScene"].tap()
        app.buttons["Record 12 seconds"].tap()
        XCTAssertTrue(app.buttons["shareArtwork"].waitForExistence(timeout: 26))
        capture("Canvas movie")
        app.buttons["Done"].tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        app.buttons["Clear canvas"].tap()
        XCTAssertFalse(undo.isEnabled)
    }

    func testCancelMovieInLandscape() {
        let app = launch("canvas")
        let export = app.buttons["exportScene"]
        XCTAssertTrue(export.waitForExistence(timeout: 6))
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["brush.Paint"].isHittable)
        capture("Landscape canvas")
        export.tap()
        app.buttons["Record 12 seconds"].tap()
        let cancel = app.buttons["cancelRecording"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(export.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["shareArtwork"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testInterruptedMovieReturnsToScene() {
        let app = launch("canvas")
        let export = app.buttons["exportScene"]
        XCTAssertTrue(export.waitForExistence(timeout: 6))
        export.tap()
        app.buttons["Record 12 seconds"].tap()
        XCTAssertTrue(app.buttons["cancelRecording"].waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        app.activate()
        let alert = app.alerts["Couldn’t export"]
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        alert.buttons["OK"].tap()
        XCTAssertTrue(export.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["shareArtwork"].exists)
        export.tap()
        app.buttons["Export wallpaper"].tap()
        XCTAssertTrue(app.buttons["shareArtwork"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()
    }

    func testRecordTour() {
        let app = launch("browser")
        let record = app.buttons["recordTour"]
        XCTAssertTrue(record.waitForExistence(timeout: 6))
        record.tap()
        app.buttons["Record 54 seconds"].tap()
        XCTAssertTrue(app.buttons["shareArtwork"].waitForExistence(timeout: 85))
        capture("Tour preview")
        app.buttons["Done"].tap()
        XCTAssertTrue(record.waitForExistence(timeout: 5))
    }
}
