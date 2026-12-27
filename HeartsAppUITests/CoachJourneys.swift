import XCTest

/// The coach at the table: hints and the moon explainer.
final class CoachJourneys: JourneyTestCase {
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

    /// A new player who sits on their first pass sees the hint button pulse; picking a card stops it.
    func testSittingOnYourFirstPassPulsesTheHintButton() {
        launch(extra: ["-hintNudgeDelay", "6"])
        waitFor(element("home.play")).tap()
        waitFor(element("table.pass"))
        let hint = waitFor(element("table.hint"))
        XCTAssertNotEqual(hint.value as? String, "suggested", "not straight away")
        expectation(for: NSPredicate(format: "value == 'suggested'"), evaluatedWith: hint)
        waitForExpectations(timeout: 15)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "hint-nudge"
        shot.lifetime = .keepAlways
        add(shot)

        tapCard(card("J-diamonds"))
        expectation(for: NSPredicate(format: "value != 'suggested'"), evaluatedWith: hint)
        waitForExpectations(timeout: 5)
    }

    /// Reported bug: select two cards, ask for a hint. The count must match the raised cards,
    /// and hinted-but-unselected cards must not look selected.
    func testHintWhileSelectingPassKeepsCountAndRaisedCardsInStep() {
        launch()
        waitFor(element("home.play")).tap()
        waitFor(element("table.pass"))
        waitFor(card("2-clubs"))
        // Cards sit at different heights in the fan: compare each with where it rests.
        let hand = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'hand.'"))
        var resting: [String: CGFloat] = [:]
        for i in 0..<hand.count { let c = hand.element(boundBy: i); resting[c.identifier] = c.frame.minY }
        tapCard(card("J-diamonds"))
        tapCard(card("9-spades"))
        XCTAssertTrue(element("table.pass").label.hasSuffix("· 2/3"), element("table.pass").label)

        let hint = waitFor(element("table.hint"))
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: hint)
        waitForExpectations(timeout: 5)
        hint.tap()
        waitFor(element("table.hintBubble"), timeout: 15)
        XCTAssertTrue(element("table.pass").label.hasSuffix("· 2/3"), "asking for a hint must not change your selection")

        for i in 0..<hand.count {
            let c = hand.element(boundBy: i)
            let value = c.value as? String ?? ""
            let raised = c.frame.minY < (resting[c.identifier] ?? 0) - 5
            XCTAssertEqual(raised, value.hasPrefix("selected"), "\(c.identifier) is \(value) but raised=\(raised)")
        }

        // Deselecting brings the card back down, hint or not.
        tapCard(card("9-spades"))
        XCTAssertTrue(element("table.pass").label.hasSuffix("· 1/3"), element("table.pass").label)
        let deadline = Date().addingTimeInterval(3)
        let nine = resting["hand.9-spades"] ?? 0
        while card("9-spades").frame.minY < nine - 1 && Date() < deadline { usleep(100_000) }
        XCTAssertEqual(card("9-spades").frame.minY, nine, accuracy: 1)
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
        // The 2♣ bobs on its own to prompt "Tap the 2♣ to start" (along its tilt in the fan, so a little
        // sideways too); that's not the hint.
        for (id, frame) in before where id != "hand.2-clubs" {
            let now = element(id).frame
            XCTAssertEqual(now.minX, frame.minX, accuracy: 1, "\(id) moved sideways")
            XCTAssertEqual(now.minY, frame.minY, accuracy: 1, "\(id) moved up or down")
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
}
