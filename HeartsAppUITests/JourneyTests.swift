import XCTest

/// End-to-end journeys through the real app, driven like a player would.
///
/// Every launch passes `-uitest`, which runs the app against a private sandbox (its own preferences,
/// progress and saved game) that starts empty, so these tests never touch real data.
/// `-seed 4` deals you the 2♣ (you also hold J♦ 9♠ 8♠, which the tests pass).
@MainActor
final class JourneyTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(seed: Int = 4, keepState: Bool = false, extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "\(seed)"] + (keepState ? ["-keepState"] : []) + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id]
    }

    private func card(_ id: String) -> XCUIElement { element("hand.\(id)") }

    /// Cards in the hand overlap, so tap the visible left edge rather than the center.
    private func tapCard(_ card: XCUIElement) {
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.6)).tap()
    }

    @discardableResult
    private func waitFor(_ element: XCUIElement, timeout: TimeInterval = 10,
                         file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "\(element) never appeared", file: file, line: line)
        return element
    }

    private func statusText() -> String {
        let status = element("table.status")
        return status.exists ? status.label : ""
    }

    /// From Home: start a ranked game and pass J♦ 9♠ 8♠ (keeping the 2♣).
    private func startGameAndPass() {
        waitFor(element("home.play")).tap()
        waitFor(card("J-diamonds"))
        for id in ["J-diamonds", "9-spades", "8-spades"] { tapCard(card(id)) }
        let pass = element("table.pass")
        XCTAssertTrue(pass.isEnabled)
        pass.tap()
    }

    /// Plays your first playable card each turn until the hand summary appears.
    private func playOutHand() {
        let next = element("summary.nextHand")
        let playAgain = element("summary.playAgain")
        let deadline = Date().addingTimeInterval(120)
        while !next.exists && !playAgain.exists && Date() < deadline {
            let playable = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH 'hand.' AND value BEGINSWITH 'playable'"))
            if playable.count > 0 {
                tapCard(playable.element(boundBy: 0))
            } else if statusText().contains("tap to continue") {
                // Tap the table, like a player would, to skip the pause on a finished trick.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            } else {
                _ = next.waitForExistence(timeout: 0.3)
            }
        }
        if !next.exists && !playAgain.exists { print("TREE:\n\(app.debugDescription)") }
        XCTAssertTrue(next.exists || playAgain.exists, "hand never finished")
    }

    // MARK: - Journeys

    func testFirstLaunchShowsPlayAndBronzeLeague() {
        launch()
        waitFor(element("home.play"))
        XCTAssertFalse(element("home.continue").exists)
        XCTAssertTrue(element("home.league").label.contains("Bronze"))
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

    func testCoachToggleAndHint() {
        launch()
        waitFor(element("home.play")).tap()
        let coach = waitFor(element("table.coach"))
        XCTAssertEqual(coach.label, "Coach on")

        // Let the table finish sliding in before tapping.
        waitFor(element("table.pass"))
        let hint = waitFor(element("table.hint"))
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: hint)
        waitForExpectations(timeout: 5)
        hint.tap()
        waitFor(element("table.hintBubble"), timeout: 15)
        XCTAssertEqual(hint.label, "Hide hint", "the button must update along with the bubble")

        coach.tap()
        XCTAssertEqual(coach.label, "Coach off")
        XCTAssertFalse(element("table.hint").exists)
        XCTAssertFalse(element("table.hintBubble").exists)
    }

    /// Reported bug: select two cards, ask for a hint. The count must match the raised cards,
    /// and hinted-but-unselected cards must not look selected.
    func testHintWhileSelectingPassKeepsCountAndRaisedCardsInStep() {
        launch()
        waitFor(element("home.play")).tap()
        waitFor(element("table.pass"))
        let baseline = waitFor(card("2-clubs")).frame.minY
        tapCard(card("J-diamonds"))
        tapCard(card("9-spades"))
        XCTAssertEqual(element("table.pass").label, "Pass 2/3")

        let hint = waitFor(element("table.hint"))
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: hint)
        waitForExpectations(timeout: 5)
        hint.tap()
        waitFor(element("table.hintBubble"), timeout: 15)
        XCTAssertEqual(element("table.pass").label, "Pass 2/3", "asking for a hint must not change your selection")

        let hand = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'hand.'"))
        for i in 0..<hand.count {
            let c = hand.element(boundBy: i)
            let value = c.value as? String ?? ""
            let raised = c.frame.minY < baseline - 5
            XCTAssertEqual(raised, value.hasPrefix("selected"), "\(c.identifier) is \(value) but raised=\(raised)")
        }

        // Deselecting brings the card back down, hint or not.
        tapCard(card("9-spades"))
        XCTAssertEqual(element("table.pass").label, "Pass 1/3")
        let deadline = Date().addingTimeInterval(3)
        while card("9-spades").frame.minY < baseline - 1 && Date() < deadline { usleep(100_000) }
        XCTAssertEqual(card("9-spades").frame.minY, baseline, accuracy: 1)
    }

    /// A hint only outlines the suggested card: no card moves, so the whole hand stays visible.
    func testHintDuringPlayLeavesEveryCardInPlace() {
        launch()
        startGameAndPass()
        expectation(for: NSPredicate(format: "label == 'Tap the 2♣ to start'"), evaluatedWith: element("table.status"))
        waitForExpectations(timeout: 10)

        let hand = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'hand.'"))
        // Wait for received cards to finish settling into the hand.
        var before: [String: CGRect] = [:]
        let deadline = Date().addingTimeInterval(5)
        repeat {
            usleep(300_000)
            let snapshot = Dictionary(uniqueKeysWithValues: (0..<hand.count).map {
                let c = hand.element(boundBy: $0); return (c.identifier, c.frame)
            })
            if snapshot == before { break }
            before = snapshot
        } while Date() < deadline
        XCTAssertEqual(before.count, 13)

        let hint = waitFor(element("table.hint"))
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: hint)
        waitForExpectations(timeout: 5)
        hint.tap()
        waitFor(element("table.hintBubble"), timeout: 15)
        let hinted = hand.matching(NSPredicate(format: "value CONTAINS 'hinted'"))
        XCTAssertGreaterThan(hinted.count, 0, "the hint should mark a card")
        usleep(500_000) // let any (unwanted) lift animation finish
        for (id, frame) in before {
            let now = element(id).frame
            XCTAssertEqual(now.minX, frame.minX, accuracy: 1, "\(id) moved sideways")
            // The 2♣ bobs on its own to prompt "Tap the 2♣ to start"; that's not the hint.
            if id != "hand.2-clubs" {
                XCTAssertEqual(now.minY, frame.minY, accuracy: 1, "\(id) moved up or down")
            }
        }
    }

    /// The moon wording in a hint is a link with an ⓘ: tapping it explains the moon without closing the hint.
    func testMoonHintExplainsTheMoonOnTap() {
        launch(extra: ["-demoMoonHint"])
        waitFor(element("home.play")).tap()
        waitFor(element("table.pass"))
        let hint = waitFor(element("table.hint"))
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: hint)
        waitForExpectations(timeout: 5)
        hint.tap()
        let bubble = waitFor(element("table.hintBubble"))
        let link = bubble.links.firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5), "the moon wording should be a link")
        XCTAssertTrue(link.label.contains("moon"), link.label)
        link.tap()
        let info = waitFor(element("moonInfo"))
        XCTAssertTrue(info.label.contains("all 13 hearts and the Q♠"), info.label)
        XCTAssertTrue(bubble.exists, "tapping the link must not close the hint")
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

    func testSettingsArePersisted() {
        launch()
        waitFor(element("home.settings")).tap()
        let greyOut = waitFor(element("settings.greyOut"))
        XCTAssertEqual(greyOut.value as? String, "1")
        greyOut.switches.firstMatch.tap()
        XCTAssertEqual(greyOut.value as? String, "0")
        element("settings.done").tap()

        app.terminate()
        launch(keepState: true)
        waitFor(element("home.settings")).tap()
        XCTAssertEqual(waitFor(element("settings.greyOut")).value as? String, "0")
    }

    func testPracticeMenuStartsAGame() {
        launch()
        waitFor(element("home.practice")).tap()
        waitFor(app.buttons["Expert"]).tap()
        waitFor(element("table.pass"))
    }
}
