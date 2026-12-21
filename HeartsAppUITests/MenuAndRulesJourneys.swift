import XCTest

/// Settings, starting over, reporting, and leading the 2♣.
final class MenuAndRulesJourneys: JourneyTestCase {
    /// Settings open from the table's top-right corner, and closing them returns to the game.
    func testSettingsOpenAtTheTable() {
        launch()
        waitFor(element("home.play")).tap()
        waitFor(element("table.pass"))
        waitFor(element("table.settings")).tap()
        let buzz = waitFor(element("settings.buzzEveryCard"))
        XCTAssertEqual(buzz.value as? String, "Off", "buzz on every card is off by default")
        buzz.tap()
        XCTAssertEqual(buzz.value as? String, "On")
        element("settings.done").tap()
        XCTAssertTrue(waitFor(element("table.pass")).exists, "back at the table, game unchanged")
    }

    /// The league card on Home opens the Leagues & XP guide, and back returns Home.
    func testTheLeagueCardExplainsLPAndXP() {
        launch()
        waitFor(element("home.league")).tap()
        waitFor(element("guide"))
        XCTAssertTrue(waitFor(element("guide.lp")).exists, "the guide explains LP")
        element("guide.close").tap()
        XCTAssertTrue(waitFor(element("home.play")).exists, "back on Home")
    }

    /// Levels unlock looks: use one from the Level tab, and Settings shows it chosen (locked ones can't be).
    func testUsingALookYouUnlocked() {
        launch(extra: ["-progress", "bronze,3,0,3"])
        waitFor(element("home.league")).tap()
        waitFor(element("guide.tab.xp")).tap()
        let midnight = waitFor(element("guide.reward.table.midnight"))
        XCTAssertEqual(element("guide.reward.table.burgundy").value as? String, "Locked, level 6")
        midnight.buttons["Use"].firstMatch.tap()
        XCTAssertEqual(midnight.value as? String, "In use")
        // The track shows where you are; the rest of it is one tap away.
        XCTAssertFalse(element("guide.reward.avatar.crown").exists, "the far end of the track is folded away")
        element("guide.rewards.toggle").tap()
        XCTAssertTrue(waitFor(element("guide.reward.avatar.crown")).exists)
        element("guide.close").tap()
        waitFor(element("home.settings")).tap()
        XCTAssertTrue(waitFor(element("look.table.midnight")).isSelected, "the felt you picked is in use")
        XCTAssertFalse(element("look.table.burgundy").isEnabled, "a locked look can't be picked")
    }

    /// An avatar you pick in Settings is your face at the table.
    func testYourAvatarSitsAtTheTable() {
        launch(extra: ["-progress", "bronze,3,0,5"])
        waitFor(element("home.settings")).tap()
        XCTAssertTrue(waitFor(element("look.avatar.cool")).isSelected, "you start as 😎")
        element("look.avatar.cowboy").tap()
        XCTAssertTrue(element("look.avatar.cowboy").isSelected)
        element("settings.done").tap()
        waitFor(element("home.play")).tap()
        waitFor(element("table.pass"))
        XCTAssertTrue(app.staticTexts["🤠"].firstMatch.exists, "your seat shows the avatar you picked")
        XCTAssertFalse(app.staticTexts["😎"].firstMatch.exists)
    }

    func testSettingsArePersisted() {
        launch()
        waitFor(element("home.settings")).tap()
        let greyOut = waitFor(element("settings.greyOut"))
        XCTAssertEqual(greyOut.value as? String, "On")
        greyOut.tap()
        XCTAssertEqual(greyOut.value as? String, "Off")
        // Text size: Medium by default; choose Large.
        XCTAssertTrue(waitFor(element("Text size.Medium")).isSelected)
        element("Text size.Large").tap()
        XCTAssertTrue(element("Text size.Large").isSelected)
        element("settings.done").tap()

        app.terminate()
        launch(keepState: true)
        waitFor(element("home.settings")).tap()
        XCTAssertEqual(waitFor(element("settings.greyOut")).value as? String, "Off")
        XCTAssertTrue(waitFor(element("Text size.Large")).isSelected, "the text size is remembered")
    }

    /// TESTING ONLY feature: the flag on a hint opens a pre-filled GitHub issue in Safari.
    func testReportingAHintOpensAGitHubIssue() {
        launch()
        waitFor(element("home.play")).tap()
        waitFor(element("table.pass"))
        let hint = waitFor(element("table.hint"))
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: hint)
        waitForExpectations(timeout: 5)
        hint.tap()
        waitFor(element("table.hintBubble"), timeout: 15)
        waitFor(element("table.reportHint")).tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 15), "the flag should open the issue in Safari")
        app.activate()
        XCTAssertTrue(element("table.hintBubble").waitForExistence(timeout: 5), "the hint is still there when you come back")
    }

    /// Starting a new game over a ranked game in progress asks first. Keep Playing goes back into
    /// that game; confirming starts a fresh one.
    func testNewGameOverAGameInProgressAsksFirst() {
        launch()
        // Pass, so the game in progress is told apart from a fresh one (which deals the J♦ again).
        startGameAndPass()
        let start = NSPredicate(format: "label == 'Tap the 2♣ to start'")
        expectation(for: start, evaluatedWith: element("table.status"))
        waitForExpectations(timeout: 15)
        element("table.exit").tap()
        waitFor(element("home.newGame")).tap()

        // The game's own dialog, not a system alert.
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertEqual(waitFor(element("dialog.title")).label, "Are you sure you want to start a new game?")
        XCTAssertTrue(element("dialog.message").label.contains("last-place finish"))
        element("dialog.cancel").tap()
        XCTAssertTrue(waitFor(card("2-clubs")).exists, "Keep Playing goes back into your game")
        XCTAssertFalse(card("J-diamonds").exists, "it's the same game: the J♦ was passed")
        XCTAssertFalse(element("table.pass").exists)
        XCTAssertFalse(element("dialog.newGame").exists)

        element("table.exit").tap()
        waitFor(element("home.newGame")).tap()
        waitFor(element("dialog.newGame"))
        // Tapping outside the dialog just closes it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element("dialog.newGame"))
        waitForExpectations(timeout: 5)
        XCTAssertTrue(element("home.continue").exists, "your game is still there to continue")

        element("home.newGame").tap()
        waitFor(element("dialog.confirm")).tap()
        XCTAssertTrue(waitFor(element("table.pass")).exists, "a fresh game starts")
        XCTAssertTrue(card("J-diamonds").exists, "with a fresh deal")
    }

    func testPassingThenLeadingTheTwoOfClubs() {
        launch()
        startGameAndPass()
        // The game waits for you to start it.
        let start = NSPredicate(format: "label == 'Tap the 2♣ to start'")
        expectation(for: start, evaluatedWith: element("table.status"))
        waitForExpectations(timeout: 10)
        XCTAssertEqual(card("2-clubs").value as? String, "playable")

        // Any other card is refused with a reason.
        tapCard(card("4-diamonds"))
        XCTAssertEqual(waitFor(element("table.toast")).label, "Lead with the 2♣")
        XCTAssertTrue(card("4-diamonds").exists)

        tapCard(card("2-clubs"))
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: card("2-clubs"))
        waitForExpectations(timeout: 10)
    }
}
