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
        XCTAssertTrue(element("table.handInfo").label.contains("Hand 2"))
        XCTAssertTrue(element("table.handInfo").label.contains("right"))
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
}
