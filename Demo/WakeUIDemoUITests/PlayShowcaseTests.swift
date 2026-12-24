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

    func testPinkBoatClearsDraggedStoneAndResumesDrifting() throws {
        let app = launch("boats")
        app.buttons["scenePlayback"].tap()
        app.buttons["boatsReset"].tap()

        // The reset fleet has one pink hull. Measure its visible area so this
        // checks the rendered boat, even if the binding itself hasn't moved.
        func pinkHull() throws -> (center: CGPoint, area: Int) {
            let shot = try XCTUnwrap(app.screenshot().image.cgImage)
            let width = Int(app.frame.width), height = Int(app.frame.height)
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: 4 * width, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(shot, in: CGRect(x: 0, y: 0, width: width, height: height))
            let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            var x = 0, y = 0, area = 0
            for i in 0..<(width * height) {
                let r = Int(pixels[i * 4]), g = Int(pixels[i * 4 + 1]), b = Int(pixels[i * 4 + 2])
                if r > 140 && r > b + 50 && b > g + 12 {
                    x += i % width
                    y += i / width
                    area += 1
                }
            }
            return (CGPoint(x: x / max(1, area), y: y / max(1, area)), area)
        }

        let before = try pinkHull()
        XCTAssertGreaterThan(before.area, 100)
        let stone = app.descendants(matching: .any)["riverStone1"]
        let center = stone.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let target = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: before.center.x, dy: before.center.y))
        center.press(forDuration: 0.1, thenDragTo: target)
        let rock = stone.frame
        XCTAssertLessThan(hypot(rock.midX - before.center.x, rock.midY - before.center.y), rock.width / 4)
        let after = try pinkHull()
        XCTAssertGreaterThan(after.area, before.area * 9 / 10)
        XCTAssertGreaterThan(hypot(rock.midX - after.center.x, rock.midY - after.center.y), rock.width * 0.75)
        capture("Paper Boats • hull clear of stone")

        // A visual offset alone can hide the bug while the drift sample remains
        // stuck in the stone's zero-velocity core. Check that it sails away.
        app.buttons["scenePlayback"].tap()
        let deadline = ContinuousClock.now + .seconds(4)
        while .now < deadline {
            let moved = try pinkHull()
            let travel = hypot(moved.center.x - after.center.x, moved.center.y - after.center.y)
            if moved.area > 100 && travel > rock.width / 3 { return }
        }
        XCTFail("The pink boat did not resume drifting after the stone moved over it.")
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
