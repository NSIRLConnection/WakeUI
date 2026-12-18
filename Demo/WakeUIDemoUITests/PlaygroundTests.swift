import XCTest

@MainActor
final class PlaygroundTests: XCTestCase {
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        // Exercise simulator GPU limits even when running from the command line.
        app.launchEnvironment["MTL_DEBUG_LAYER"] = "1"
        app.launchEnvironment["METAL_DEVICE_WRAPPER_TYPE"] = "1"
        app.launch()
        return app
    }

    private func capture(_ title: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = title
        image.lifetime = .keepAlways
        add(image)
    }

    func testMovePauseAndReset() throws {
        let app = launch()
        let playback = app.buttons["playback"]
        XCTAssertTrue(playback.waitForExistence(timeout: 6))
        let original = playback.frame
        let initialTitle = playback.label
        let point = playback.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        point.press(forDuration: 0.15, thenDragTo: point.withOffset(CGVector(dx: -48, dy: -60)))
        XCTAssertLessThan(playback.frame.midX, original.midX - 25)
        XCTAssertLessThan(playback.frame.midY, original.midY - 35)
        XCTAssertEqual(playback.label, initialTitle, "A drag should not also toggle playback")
        capture("Moved obstacle")
        playback.tap()
        XCTAssertNotEqual(playback.label, initialTitle)
        playback.tap()
        XCTAssertEqual(playback.label, initialTitle)
        app.buttons["reset"].tap()
        XCTAssertEqual(playback.frame.midX, original.midX, accuracy: 2)
        XCTAssertEqual(playback.frame.midY, original.midY, accuracy: 2)
    }

    func testModesAndConfiguration() throws {
        let app = launch()
        let emitter = app.buttons["Emitter"]
        XCTAssertTrue(emitter.waitForExistence(timeout: 6))
        emitter.tap()
        XCTAssertTrue(emitter.isSelected)
        capture("Ink emitter")
        app.buttons["settings"].tap()
        let palette = app.buttons["Ember"]
        XCTAssertTrue(palette.waitForExistence(timeout: 3))
        palette.tap()
        XCTAssertTrue(palette.isSelected)
        capture("Settings")
        app.sliders["Speed"].adjust(toNormalizedSliderPosition: 0.7)
        app.buttons["Done"].tap()
        let attractor = app.buttons["Attractor"]
        attractor.tap()
        XCTAssertTrue(attractor.isSelected)
        capture("Attractor")
        app.buttons["reset"].tap()
        XCTAssertTrue(app.buttons["Obstacle"].isSelected)
    }

    func testTextMovementEditingAndReset() throws {
        let app = launch()
        let textMode = app.buttons["Text"]
        XCTAssertTrue(textMode.waitForExistence(timeout: 6))
        textMode.tap()
        let word = app.staticTexts["letterWord"]
        XCTAssertTrue(word.waitForExistence(timeout: 3))
        XCTAssertEqual(word.label, "WAKE")
        capture("Letter contours")

        let playback = app.buttons["playback"]
        let initialTitle = playback.label
        let original = word.frame.midY
        let center = word.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.1, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -65)))
        XCTAssertLessThan(word.frame.midY, original - 35)
        XCTAssertEqual(playback.label, initialTitle)
        playback.tap()
        XCTAssertNotEqual(playback.label, initialTitle)

        app.buttons["editText"].tap()
        let alert = app.alerts.firstMatch
        let field = alert.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "FLOW")
        alert.buttons["Apply"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        XCTAssertEqual(word.label, "FLOW")
        capture("Edited text while paused")

        app.buttons["reset"].tap()
        XCTAssertTrue(app.buttons["Obstacle"].isSelected)
        textMode.tap()
        XCTAssertEqual(word.label, "WAKE")
        XCTAssertEqual(word.frame.midY, original, accuracy: 2)
    }

    func testSymbolSelectionAndImageMovement() throws {
        let app = launch(["-showSymbol"])
        let symbol = app.images["symbolObstacle"]
        XCTAssertTrue(symbol.waitForExistence(timeout: 6))
        XCTAssertEqual(symbol.label, "Airplane")
        capture("Airplane contours")
        app.buttons["chooseSymbol"].tap()
        app.buttons["Star"].tap()
        XCTAssertEqual(symbol.label, "Star")
        capture("Hollow symbol")
        app.buttons["Image"].tap()
        let koi = app.images["imageObstacle"]
        XCTAssertTrue(koi.waitForExistence(timeout: 3))
        XCTAssertEqual(koi.label, "Koi")
        XCTAssertTrue(app.buttons["pickImage"].exists)
        capture("Transparent koi")
        let origin = koi.frame.midY
        let center = koi.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.15, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -60)))
        XCTAssertLessThan(koi.frame.midY, origin - 25)
        app.buttons["Symbol"].tap()
        XCTAssertEqual(symbol.label, "Star")
        app.buttons["reset"].tap()
        XCTAssertTrue(app.buttons["Obstacle"].isSelected)
        app.buttons["Symbol"].tap()
        XCTAssertEqual(symbol.label, "Airplane")
    }

    func testRotationKeepsControlReachable() throws {
        let app = launch()
        let button = app.buttons["playback"]
        XCTAssertTrue(button.waitForExistence(timeout: 6))
        let point = button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        point.press(forDuration: 0.1, thenDragTo: point.withOffset(CGVector(dx: 0, dy: -app.frame.height * 0.37)))
        let device = XCUIDevice.shared
        defer { device.orientation = .portrait }
        device.orientation = .landscapeLeft
        let original = button.label
        button.tap()
        XCTAssertNotEqual(button.label, original)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertTrue(button.isHittable)
        XCTAssertGreaterThan(button.frame.minY, app.buttons["reset"].frame.maxY - 1)
        capture("Landscape")
    }

    func testStyleAndTouchSettingsKeepPlaybackInteractive() throws {
        let app = launch()
        let playback = app.buttons["playback"]
        XCTAssertTrue(playback.waitForExistence(timeout: 6))
        app.buttons["settings"].tap()
        let styles = app.buttons["stylePicker"]
        XCTAssertTrue(styles.waitForExistence(timeout: 3))
        styles.tap()
        app.buttons["Particles"].tap()
        app.buttons["touchPicker"].tap()
        app.buttons["Inject"].tap()
        app.buttons["Done"].tap()
        let finger = app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.31))
        finger.press(forDuration: 0.1, thenDragTo: finger.withOffset(CGVector(dx: 125, dy: 0)))
        let title = playback.label
        playback.tap()
        XCTAssertNotEqual(playback.label, title)
        capture("Particles and touch")
    }

    func testStudioTouchScrollingAndReturn() throws {
        let app = launch(["-showSymbol", "-style", "ink"])
        let studio = app.buttons["openStudio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 6))
        studio.tap()
        let pulse = app.buttons["pulse"]
        XCTAssertTrue(pulse.waitForExistence(timeout: 3))
        let playback = app.buttons["playback"]
        if !pulse.isEnabled { playback.tap() }
        let vortex = app.buttons["Vortex"]
        vortex.tap()
        XCTAssertTrue(vortex.isSelected)
        pulse.tap()
        capture("Vortex pulse")
        playback.tap()
        XCTAssertFalse(pulse.isEnabled)
        playback.tap()

        app.buttons["Scroll"].tap()
        let marker = app.staticTexts["depth2"]
        XCTAssertTrue(marker.waitForExistence(timeout: 3))
        let start = marker.frame.midY
        let finger = app.coordinate(withNormalizedOffset: CGVector(dx: 0.67, dy: 0.58))
        finger.press(forDuration: 0.12, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: -90)))
        XCTAssertLessThan(marker.frame.midY, start - 35)
        capture("Scroll current")
        app.buttons["Tilt"].tap()
        app.buttons["gust"].tap()
        app.buttons["closeStudio"].tap()
        XCTAssertTrue(app.buttons["Symbol"].isSelected)
        XCTAssertEqual(app.images["symbolObstacle"].label, "Airplane")
    }

    func testAnimatedShapesAndGlass() throws {
        let app = launch(["-showShapes", "-style", "silk"])
        let animation = app.buttons["shapeAnimation"]
        XCTAssertTrue(animation.waitForExistence(timeout: 6))
        if !animation.isEnabled { app.buttons["playback"].tap() }
        capture("Animated shape")
        animation.tap()
        XCTAssertEqual(animation.label, "Animate")
        app.buttons["Orbit"].tap()
        XCTAssertTrue(app.buttons["Orbit"].isSelected)
        capture("Composite contour")
        animation.tap()
        XCTAssertEqual(animation.label, "Freeze")

        app.buttons["Glass"].tap()
        let reveal = app.sliders["Reveal"]
        let refraction = app.sliders["Refraction"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 3))
        let start = reveal.value as? String
        reveal.adjust(toNormalizedSliderPosition: 0.4)
        XCTAssertNotEqual(reveal.value as? String, start)
        refraction.adjust(toNormalizedSliderPosition: 0.75)
        capture("Refracted image")
        app.buttons["Flow"].tap()
        let ring = app.descendants(matching: .any).matching(identifier: "flowRing").firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 3))
        let x = ring.frame.midX
        let center = ring.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.1, thenDragTo: center.withOffset(CGVector(dx: 60, dy: 0)))
        XCTAssertGreaterThan(ring.frame.midX, x + 28)
        capture("Backdrop and ring")
        app.buttons["reset"].tap()
        XCTAssertTrue(app.buttons["Touch"].isSelected)
    }
}
