// Pairing with the camera off, the whole way a person goes, against `node test/fixtures/compliance-bot.ts`
// (BOT, CODE: the pair code it prints). The camera never asked about: Scan the code asks; Don't Allow → the connect
// screen says camera access is off (not that the phone has no camera) and offers Open Settings → Settings opens → back
// in the app it checks again and, still off, still says so → Connect to a server address pairs with the bot.
// With SHOTS set, each step's screenshot goes there as ios-pair-<step>-<SHOTS_THEME>.png.
import XCTest

final class CameraDeniedTests: XCTestCase {
    let env = ProcessInfo.processInfo.environment
    let app = XCUIApplication()
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let OFF = "Camera access is off for Boop. In Settings, open Boop (under Apps) and turn on Camera to scan the code, or paste the code from the computer instead."
    let NONE = "This phone has no camera to scan with. Paste the code from the computer instead."

    override func setUp() {
        super.setUp()
        _ = QAPassTests.skipQuiescence
    }

    private func id(_ s: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: s).firstMatch }
    // by predicate: a query by string is limited to 128 characters, and the notice is longer
    private func text(_ s: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label == %@", s)).firstMatch }
    private func shot(_ step: String) {
        guard let dir = env["SHOTS"] else { return }
        let name = "ios-pair-\(step)-\(env["SHOTS_THEME"] ?? "light").png"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
    }

    func testCameraOffSaysWhyOpensSettingsChecksAgainAndAnotherWayInPairs() throws {
        let bot = try XCTUnwrap(env["BOT"], "BOT: the stand-in bot's address"), code = try XCTUnwrap(env["CODE"], "CODE: its pair code")
        app.resetAuthorizationStatus(for: .camera)
        app.launch()
        XCTAssertTrue(id("own-computer").waitForExistence(timeout: 20), app.debugDescription)
        id("own-computer").tap()
        XCTAssertTrue(id("scan").waitForExistence(timeout: 10))
        id("scan").tap()

        // never asked: the system asks
        let dontAllow = springboard.alerts.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        XCTAssertTrue(dontAllow.waitForExistence(timeout: 10), "the system's camera question: \(springboard.debugDescription)")
        dontAllow.tap()

        // off: the reason, and Settings; not "no camera"; the other ways in stay
        XCTAssertTrue(text(OFF).waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(text(NONE).exists)
        XCTAssertTrue(id("open-settings").exists)
        XCTAssertTrue(id("paste-code").exists)
        shot("camera-off")

        id("open-settings").tap()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 10), "Settings opens")
        sleep(2)
        shot("settings")

        // back, still off: checked again, still says so
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(text(OFF).waitForExistence(timeout: 5), app.debugDescription)
        shot("back")

        // the other way in: the server's address and code
        id("connect-server").tap()
        XCTAssertTrue(id("address").waitForExistence(timeout: 5))
        id("address").tap(); id("address").typeText(bot)
        id("code").tap(); id("code").typeText(code)
        id("connect").tap()
        let allow = springboard.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 10) { allow.tap() }
        let paired = NSPredicate(format: "exists == false")
        expectation(for: paired, evaluatedWith: id("connect"), handler: nil)
        waitForExpectations(timeout: 20)
        // paired: the first-run age question of a new computer
        XCTAssertTrue(id("age-adult").waitForExistence(timeout: 10), app.debugDescription)
        sleep(1)
        shot("connected")
    }
}
