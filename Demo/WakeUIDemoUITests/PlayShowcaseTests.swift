import XCTest

@MainActor
final class PlayShowcaseTests: XCTestCase {
    private func launch(_ scene: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-showcase", scene]
        app.launchEnvironment["MTL_DEBUG_LAYER"] = "1"
        app.launchEnvironment["METAL_DEVICE_WRAPPER_TYPE"] = "1"
        app.launch()
        let playback = app.buttons["scenePlayback"]
        XCTAssertTrue(playback.waitForExistence(timeout: 8))
        if playback.label == "Resume" { playback.tap() }
        return app
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testPaperBoatsLaunchMoveStoneAndReset() {
        let app = launch("boats")
        let launch = app.buttons["boatsLaunch"]
        let count = app.staticTexts["boatsAfloat"]
        XCTAssertTrue(launch.waitForExistence(timeout: 5))
        XCTAssertEqual(count.label, "4 afloat")
        launch.tap()
        XCTAssertEqual(count.label, "5 afloat")
        let stone = app.descendants(matching: .any)["riverStone0"]
        let start = stone.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let initial = stone.value as? String
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 76, dy: -30)))
        XCTAssertNotEqual(stone.value as? String, initial)
        capture("Paper Boats • steering the fleet")
        app.buttons["cinematicMode"].tap()
        app.buttons["stopCinema"].tap()
        XCTAssertTrue(launch.waitForExistence(timeout: 5))
        XCTAssertEqual(count.label, "5 afloat")
        app.buttons["boatsReset"].tap()
        XCTAssertEqual(stone.value as? String, initial)
        XCTAssertEqual(count.label, "4 afloat")
    }

    func testFeedSchoolAndPause() {
        let app = launch("aquarium")
        let pond = app.buttons["pond"]
        XCTAssertTrue(pond.waitForExistence(timeout: 4))
        pond.coordinate(withNormalizedOffset: CGVector(dx: 0.63, dy: 0.47)).tap()
        XCTAssertEqual(pond.value as? String, "Feedings 1")
        capture("Koi feeding")
        app.buttons["scenePlayback"].tap()
        pond.tap()
        XCTAssertEqual(pond.value as? String, "Feedings 1")
    }

    func testGalaxyMergeAndSeparate() {
        let app = launch("galaxy")
        let merge = app.buttons["galaxyMerge"]
        XCTAssertTrue(merge.waitForExistence(timeout: 4))
        merge.tap()
        XCTAssertEqual(merge.label, "Separate")
        capture("Two galaxies merging")
        merge.tap()
        XCTAssertEqual(merge.label, "Merge")
    }

    func testServeInBothModesAndReset() {
        let app = launch("pong")
        let serve = app.buttons["pongServe"]
        XCTAssertTrue(serve.waitForExistence(timeout: 4))
        serve.tap()
        XCTAssertTrue(serve.waitForNonExistence(timeout: 3))
        app.buttons["Versus"].tap()
        XCTAssertTrue(serve.waitForExistence(timeout: 3))
        serve.tap()
        XCTAssertTrue(serve.waitForNonExistence(timeout: 3))
        let point = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.73))
        point.press(forDuration: 0.1, thenDragTo: point.withOffset(CGVector(dx: 80, dy: 0)))
        capture("Local two-player rally")
        app.buttons["pongReset"].tap()
        XCTAssertTrue(serve.waitForExistence(timeout: 3))
    }

    func testRearrangeOpenAndCloseGlassTile() {
        let app = launch("launcher")
        let first = app.buttons["launcherTide"]
        let second = app.buttons["launcherBloom"]
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        let origin = first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let target = second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        origin.press(forDuration: 0.15, thenDragTo: target)
        XCTAssertEqual(first.value as? String, "Position 2")
        capture("Rearranged glass tiles")
        first.tap()
        let close = app.buttons["launcherClose"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        app.buttons["launcherBurst"].tap()
        close.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        XCTAssertEqual(first.value as? String, "Position 2")
    }
}
