import XCTest

/// Playing hands: start, play out, exit and continue, practice.
final class GameJourneys: JourneyTestCase {
    func testFirstLaunchShowsPlayAndBronzeLeague() {
        launch()
        waitFor(element("home.play"))
        XCTAssertFalse(element("home.continue").exists)
        XCTAssertTrue(element("home.league").label.contains("Bronze"))
    }

    func testPlayAFullHandAndStartTheNext() {
        launch()
        startGameAndPass()
        playOutHand()
        element("summary.nextHand").tap()
        waitFor(element("table.pass"))
        XCTAssertEqual(element("table.handInfo").label, "Hand 2")
        // Hand 2 passes right: the button names that player, and their seat says it gets your cards.
        XCTAssertTrue(element("table.pass").label.hasPrefix("Pass to "), element("table.pass").label)
        XCTAssertTrue(element("seat.3").label.contains("Gets your cards"), element("seat.3").label)
        XCTAssertFalse(element("seat.1").label.contains("Gets your cards"))

        // The scoreboard now has a row for the hand just played.
        element("table.scoreboard").tap()
        waitFor(element("scoreboard.hand.1"))
        XCTAssertFalse(element("scoreboard.empty").exists)
        XCTAssertFalse(element("scoreboard.hand.2").exists)
        element("scoreboard.close").tap()
        XCTAssertTrue(element("scoreboard").waitForNonExistence(timeout: 5))
    }

    func testScoreboardOpensFromTheTopBarAndCloses() {
        launch()
        waitFor(element("home.play")).tap()
        waitFor(element("table.pass"))

        // The hand's status sits in the middle of the screen, whatever the buttons beside it.
        let info = element("table.handInfo")
        XCTAssertEqual(info.frame.midX, app.windows.firstMatch.frame.midX, accuracy: 1)
        // Scores are on the scoreboard, not under each player.
        for seat in 1...3 {
            XCTAssertFalse(element("seat.\(seat)").label.contains("pts"), "seat \(seat) shows no score")
        }
        // The scoreboard is beside the exit button, left of the status.
        let button = element("table.scoreboard")
        XCTAssertLessThan(button.frame.maxX, info.frame.minX)
        XCTAssertGreaterThan(button.frame.minX, element("table.exit").frame.maxX)

        button.tap()
        waitFor(element("scoreboard"))
        for seat in 0...3 {
            XCTAssertTrue(element("scoreboard.total.\(seat)").exists)
        }
        XCTAssertTrue(element("scoreboard.empty").exists, "no hands finished yet")
        element("scoreboard.close").tap()
        XCTAssertTrue(element("scoreboard").waitForNonExistence(timeout: 5))

        // Tapping the dimmed table around it closes it too, and the game carries on.
        button.tap()
        waitFor(element("scoreboard"))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssertTrue(element("scoreboard").waitForNonExistence(timeout: 5))
        XCTAssertTrue(element("table.pass").exists)
    }

    func testExitAndContinueResumesTheGame() {
        launch()
        startGameAndPass()
        tapCard(waitFor(card("2-clubs")))
        element("table.exit").tap()
        waitFor(element("home.continue"))
        XCTAssertTrue(element("home.newGame").exists)

        // Still there after the app is closed and reopened.
        app.terminate()
        launch(keepState: true)
        waitFor(element("home.continue")).tap()
        waitFor(element("table.handInfo"))
        XCTAssertFalse(card("2-clubs").exists, "the 2♣ was already played")
    }

    func testPracticeMenuStartsAGame() {
        launch()
        waitFor(element("home.practice")).tap()
        waitFor(element("dialog.practice"))
        element("practice.Expert").tap()
        waitFor(element("table.pass"))
    }

    /// Practice has its own saved game: starting one never asks about (or forfeits) your ranked game,
    /// and coming back to Practice offers to continue it.
    func testPracticeKeepsItsOwnGame() {
        launch()
        startGameAndPass()
        tapCard(waitFor(card("2-clubs")))
        element("table.exit").tap()

        // A practice game starts straight away: the ranked game in progress isn't touched.
        waitFor(element("home.practice")).tap()
        XCTAssertFalse(element("practice.continue").exists, "no practice game yet")
        element("practice.Expert").tap()
        XCTAssertFalse(element("dialog.newGame").exists, "no prompt about the ranked game")
        waitFor(element("table.pass"))
        element("table.exit").tap()
        XCTAssertTrue(waitFor(element("home.continue")).exists, "the ranked game is still there")

        // Back to Practice: continue it, or pick a tier and be asked first.
        waitFor(element("home.practice")).tap()
        XCTAssertTrue(waitFor(element("practice.continue")).label.contains("Expert"))
        element("practice.Rookie").tap()
        XCTAssertTrue(waitFor(element("dialog.message")).label.contains("practice game"))
        XCTAssertFalse(element("dialog.message").label.contains("last-place"), "no forfeit in practice")
        element("dialog.cancel").tap()
        XCTAssertTrue(waitFor(element("table.pass")).exists, "Keep Playing goes back into the practice game")
        element("table.exit").tap()

        // Through the restart, both games are kept, and Continue on Home is still the ranked one.
        app.terminate()
        launch(keepState: true)
        waitFor(element("home.practice")).tap()
        XCTAssertTrue(waitFor(element("practice.continue")).exists)
        element("practice.cancel").tap()
        waitFor(element("home.continue")).tap()
        waitFor(element("table.handInfo"))
        XCTAssertFalse(card("2-clubs").exists, "the ranked game, where the 2♣ was already played")
    }

    /// After a finished game, leaving the results shows a full-screen ad, then Home (with its banner).
    /// Never during play: no banner at the table.
    func testAFinishedGameShowsAnAdOnTheWayOut() {
        launch(extra: ["-ads", "-adsGamesFinished", "2", "-autopilot", "-record"])
        XCTAssertFalse(element("ad.banner").exists, "no banner at the table")
        let home = element("summary.home")
        XCTAssertTrue(home.waitForExistence(timeout: 240), "the autopilot finishes the game")
        home.tap()
        XCTAssertTrue(waitFor(element("ad.interstitial")).exists, "a full-screen ad on the way out")
        element("ad.close").tap()
        XCTAssertTrue(waitFor(element("home.play")).exists, "then Home")
        XCTAssertTrue(element("ad.banner").exists, "with a banner at the bottom")
    }
}
