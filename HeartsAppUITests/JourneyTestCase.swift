import XCTest

/// End-to-end journeys through the real app, driven like a player would.
///
/// Every launch passes `-uitest`, which runs the app against a private sandbox (its own preferences,
/// progress and saved game) that starts empty, so these tests never touch real data.
/// `-seed 4` deals you the 2♣ (you also hold J♦ 9♠ 8♠, which the tests pass).
///
/// Shared setup and helpers. The journeys are split into a few classes so Xcode can run them in
/// parallel on copies of the simulator (it parallelizes by class).
@MainActor
class JourneyTestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
    }

    func launch(seed: Int = 4, keepState: Bool = false, extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "\(seed)"] + (keepState ? ["-keepState"] : []) + extra
        app.launch()
    }

    func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id]
    }

    func card(_ id: String) -> XCUIElement { element("hand.\(id)") }

    /// Cards in the hand overlap, so tap the visible left edge rather than the center.
    /// Taps the part of a card you can see. Cards overlap and tilt in the fan, so a card's center is
    /// under its neighbor: aim halfway across its visible strip (up to where the next card begins),
    /// half-way down, nudged right for the tilt.
    func tapCard(_ card: XCUIElement) {
        let hand = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'hand.'"))
        let frames = (0..<hand.count).map { hand.element(boundBy: $0).frame }.sorted { $0.minX < $1.minX }
        let frame = card.frame
        let next = frames.first { $0.minX > frame.minX + 1 }
        let x = next.map { frame.minX + ($0.minX - frame.minX) / 2 + 4 } ?? frame.midX
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: frame.midY)).tap()
    }

    @discardableResult
    func waitFor(_ element: XCUIElement, timeout: TimeInterval = 10,
                         file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "\(element) never appeared", file: file, line: line)
        return element
    }

    func statusText() -> String {
        let status = element("table.status")
        return status.exists ? status.label : ""
    }

    /// From Home: start a ranked game and pass J♦ 9♠ 8♠ (keeping the 2♣).
    func startGameAndPass() {
        waitFor(element("home.play")).tap()
        waitFor(card("J-diamonds"))
        for id in ["J-diamonds", "9-spades", "8-spades"] {
            tapCard(card(id))
            XCTAssertEqual(card(id).value as? String, "selected", "tapping \(id) should select it, not a neighbor")
        }
        let pass = element("table.pass")
        XCTAssertTrue(pass.isEnabled)
        pass.tap()
    }

    /// Plays your first playable card each turn until the hand summary appears.
    func playOutHand() {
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
}
