import Foundation
import Testing
@testable import Hearts
@testable import HeartsEngine

@MainActor
@Suite("Game controller", .serialized, .timeLimit(.minutes(2)))
struct GameControllerTests {

    // MARK: - Setup

    @Test func seatsYouFirstWithThreeDistinctOpponents() {
        let game = makeGame(tiers: [.rookie, .casual, .solid])
        #expect(game.players.count == 4)
        #expect(game.players[0].name == "You")
        #expect(game.players[0].tier == nil)
        #expect(Set(game.players.map(\.name)).count == 4)
        #expect(game.players[1...].map(\.tier) == [.rookie, .casual, .solid])
    }

    @Test func sameSeedGivesSameOpponentsAndDeal() {
        let a = makeGame(seed: 99), b = makeGame(seed: 99)
        #expect(a.players.map(\.name) == b.players.map(\.name))
        #expect(a.state == b.state)
    }

    @Test func startsInPassingWithCPUsAlreadyPassed() async {
        let game = makeGame()
        game.start()
        await game.settle()
        #expect(game.state.phase == .passing)
        #expect(game.isPassing)
        #expect(game.state.passes[1...].allSatisfy { $0 != nil })
        #expect(game.statusText == "Pick 3 cards to pass to \(game.players[1].name)")
        // Who gets your cards, by name, not "left" or an arrow.
        #expect(game.passRecipient == 1)
        #expect(game.passButtonTitle == "Pass to \(game.players[1].name) · 0/3")
        for card in game.myHand.prefix(2) { game.togglePass(card) }
        #expect(game.passButtonTitle == "Pass to \(game.players[1].name) · 2/3")
        game.togglePass(game.myHand[2])
        #expect(game.passButtonTitle == "Pass to \(game.players[1].name)")
        game.confirmPass()
        #expect(game.passRecipient == nil) // passed: nobody is marked any more
        await game.settle()
    }

    // MARK: - Passing

    @Test func passSelectionIsCappedAtThreeAndToggles() async {
        let game = makeGame()
        game.start()
        await game.settle()
        let hand = game.myHand
        for card in hand.prefix(4) { game.togglePass(card) }
        #expect(game.selectedPass == Set(hand.prefix(3)))
        game.togglePass(hand[0])
        #expect(game.selectedPass == Set(hand[1...2]))
    }

    @Test func confirmPassNeedsExactlyThreeCards() async {
        let game = makeGame()
        game.start()
        await game.settle()
        game.togglePass(game.myHand[0])
        game.confirmPass()
        await game.settle()
        #expect(game.state.phase == .passing)
        #expect(game.isPassing)
    }

    @Test func passingExchangesCardsAndHighlightsTheNewOnes() async {
        let game = makeGame()
        game.start()
        await game.settle()
        let passed = Set(game.myHand.filter { $0 != .twoOfClubs }.prefix(3))
        await game.passThree()
        #expect(game.state.phase == .playing)
        #expect(game.myHand.count == 13)
        #expect(passed.isDisjoint(with: game.myHand))
        #expect(game.recentlyReceived == Set(game.state.received[0]))
        #expect(game.recentlyReceived.count == 3)
        #expect(game.recentlyReceived.isSubset(of: Set(game.myHand)))
        #expect(game.handOverride == nil)
        #expect(game.passFlight == nil && game.cardsInFlight.isEmpty && game.cardsArriving.isEmpty)
        // Everyone's cards gathered in the middle before going to their receivers.
        #expect(game.passFlightLog == [.lifted, .gathered, .dealt])
        #expect(game.passBanner == nil)
        #expect(!game.isBusy)
    }

    @Test func cannotPassOnceTheHandIsBeingPlayed() async {
        let game = makeGame()
        game.setStateForTesting(position(deal(you: cards("3c 4c 5c 6c 7c 8c 9c 10c Jc Qc Kc Ac 2d"))))
        game.togglePass(game.myHand[0])
        #expect(game.selectedPass.isEmpty)
    }

    // MARK: - The 2♣ and forced moves

    @Test func gameWaitsForYouToLeadTheTwoOfClubs() async {
        let game = makeGame(seed: youHoldTwoOfClubs)
        game.start()
        await game.settle()
        await game.passThree()
        #expect(game.mustLeadTwoOfClubs)
        #expect(game.statusText == "Tap the 2♣ to start")
        #expect(game.state.currentTrick?.plays.isEmpty == true)
        #expect(game.legalCards == [.twoOfClubs])
    }

    @Test func twoOfClubsIsNeverAutoPlayedEvenWithAutoPlayOn() async {
        let game = makeGame(seed: youHoldTwoOfClubs, autoPlay: true)
        game.start()
        await game.settle()
        await game.passThree()
        #expect(game.mustLeadTwoOfClubs)
        #expect(game.myHand.contains(.twoOfClubs))
    }

    @Test func forcedMoveIsNotAutoPlayedByDefault() async {
        // You hold a single club, so it's your only legal card on the first trick.
        let mine = cards("3c 2d 3d 4d 5d 6d 7d 8d 9d 10d Jd Qd Kd")
        let game = makeGame()
        game.setStateForTesting(position(deal(you: mine, twoOfClubsSeat: 1)))
        game.start()
        await game.settle()
        #expect(game.isMyTurn)
        #expect(game.legalCards == [Card(.three, .clubs)])
        #expect(game.myHand.count == 13)
    }

    @Test func forcedMoveIsAutoPlayedWhenTurnedOn() async {
        let mine = cards("3c 2d 3d 4d 5d 6d 7d 8d 9d 10d Jd Qd Kd")
        let game = makeGame(autoPlay: true)
        game.setStateForTesting(position(deal(you: mine, twoOfClubsSeat: 1)))
        game.start()
        await game.settle()
        let firstTrick = game.state.completedTricks.first
        #expect(firstTrick?.plays.contains { $0.seat == 0 && $0.card == Card(.three, .clubs) } == true)
    }

    // MARK: - Greying out

    @Test func offTurnOnFirstTrickGreysEverythingButTheTwoOfClubs() async {
        let game = makeGame(seed: youHoldTwoOfClubs)
        game.start()
        await game.settle()
        await game.passThree()
        // On your turn with the 2♣ to lead, only it is playable.
        #expect(game.dimmedCards == Set(game.myHand).subtracting([.twoOfClubs]))
    }

    @Test func firstTrickGreysPenaltyCardsWhenYouLackTheTwo() {
        let mine = cards("Qs 2h 3h 4h 3c 4c 5c 2d 3d 4d 2s 3s 4s")
        let game = makeGame()
        game.setStateForTesting(position(deal(you: mine, twoOfClubsSeat: 1)))
        // Seat 1 leads; it's not your turn yet.
        #expect(!game.isMyTurn)
        #expect(game.dimmedCards == Set(cards("Qs 2h 3h 4h")))
    }

    @Test func nothingGreyedWhenYouHoldOnlyPenaltyCardsOffTurn() {
        let mine = cards("Qs 2h 3h 4h 5h 6h 7h 8h 9h 10h Jh Qh Kh")
        let game = makeGame()
        game.setStateForTesting(position(deal(you: mine, twoOfClubsSeat: 1)))
        #expect(game.dimmedCards.isEmpty)
    }

    @Test func onYourTurnIllegalCardsAreGreyed() async {
        let mine = cards("3c 2d 3d 4d 5d 6d 7d 8d 9d 10d Jd Qd Kd")
        let game = makeGame()
        game.setStateForTesting(position(deal(you: mine, twoOfClubsSeat: 1)))
        game.start()
        await game.settle()
        #expect(game.dimmedCards == Set(mine).subtracting([Card(.three, .clubs)]))
    }

    @Test func greyingCanBeSwitchedOff() async {
        let defaults = freshDefaults()
        defaults.set(false, forKey: "play.greyOut")
        let game = makeGame(seed: youHoldTwoOfClubs, defaults: defaults)
        #expect(!game.greyOutUnplayable)
        game.start()
        await game.settle()
        await game.passThree()
        #expect(game.dimmedCards.isEmpty)
        #expect(game.legalCards == [.twoOfClubs]) // the rules still apply
    }

    @Test func nothingGreyedWhilePassing() async {
        let game = makeGame()
        game.start()
        await game.settle()
        #expect(game.dimmedCards.isEmpty)
    }

    // MARK: - Playing

    @Test func illegalPlayIsRejectedWithAReason() async {
        let game = makeGame(seed: youHoldTwoOfClubs)
        game.start()
        await game.settle()
        await game.passThree()
        let other = game.myHand.first { $0 != .twoOfClubs }!
        game.play(other)
        await game.settle()
        #expect(game.myHand.contains(other))
        #expect(game.toast == "Lead with the 2♣")
    }

    @Test func mustFollowSuitMessage() async {
        let mine = cards("3c 2d 3d 4d 5d 6d 7d 8d 9d 10d Jd Qd Kd")
        let game = makeGame()
        game.setStateForTesting(position(deal(you: mine, twoOfClubsSeat: 1)))
        game.start()
        await game.settle()
        game.play(Card(.two, .diamonds))
        #expect(game.toast == "You must follow ♣")
    }

    @Test func playingTheTwoOfClubsStartsTheTrickAndCPUsAnswer() async {
        let game = makeGame(seed: youHoldTwoOfClubs)
        game.start()
        await game.settle()
        await game.passThree()
        game.play(.twoOfClubs)
        await game.settle()
        #expect(!game.myHand.contains(.twoOfClubs))
        #expect(game.state.completedTricks.count >= 1)
        #expect(game.state.completedTricks[0].plays[0].card == .twoOfClubs)
        #expect(game.isMyTurn || game.state.phase != .playing)
    }

    @Test func playingOutAHandShowsTheSummary() async {
        let game = makeGame()
        game.start()
        await game.settle()
        await game.passThree()
        await game.playOutHand()
        #expect(game.state.phase == .handOver)
        #expect(game.showHandSummary)
        #expect(game.lastHandResult != nil)
        #expect(game.lastHandResult?.rawPoints.reduce(0, +) == 26)
        #expect(game.statusText == "Hand over")
    }

    @Test func haulCountsEveryHeartAndTheQueenOnce() async {
        let game = makeGame()
        game.start()
        await game.settle()
        await game.passThree()
        await game.playOutHand()
        let hauls = (0..<4).map(game.haul(for:))
        #expect(hauls.map(\.hearts).reduce(0, +) == 13)
        #expect(hauls.filter(\.queen).count == 1)
        #expect(hauls.allSatisfy { !$0.jack }) // J♦ is off in standard rules
        let raw = game.lastHandResult!.rawPoints
        for seat in 0..<4 {
            #expect(hauls[seat].hearts + (hauls[seat].queen ? 13 : 0) == raw[seat])
            #expect(hauls[seat].isEmpty == (raw[seat] == 0))
        }
    }

    @Test func jackOfDiamondsShowsInTheHaulWhenTheRuleIsOn() async {
        var rules = RuleSet.standard
        rules.jackOfDiamonds = true
        let game = makeGame(rules: rules)
        game.start()
        await game.settle()
        await game.passThree()
        await game.playOutHand()
        #expect((0..<4).map(game.haul(for:)).filter(\.jack).count == 1)
    }

    @Test func nextHandRotatesThePassDirection() async {
        let game = makeGame()
        game.start()
        await game.settle()
        await game.passThree()
        await game.playOutHand()
        game.nextHand()
        await game.settle()
        #expect(!game.showHandSummary)
        #expect(game.state.handNumber == 1)
        #expect(game.isPassing)
        #expect(game.statusText == "Pick 3 cards to pass to \(game.players[3].name)")
        #expect(game.passRecipient == 3)
        #expect(game.recentlyReceived.isEmpty)
    }

    @Test func nextHandDoesNothingMidHand() async {
        let game = makeGame()
        game.start()
        await game.settle()
        game.nextHand()
        #expect(game.state.handNumber == 0)
    }

    @Test func holdHandSkipsPassing() async {
        let game = makeGame()
        game.start()
        await game.settle()
        for _ in 0..<3 {
            if game.isPassing { await game.passThree() }
            await game.playOutHand()
            guard game.state.phase == .handOver else { return } // game ended early: nothing to check
            game.nextHand()
            await game.settle()
        }
        #expect(game.state.passDirection == .hold)
        #expect(game.state.phase == .playing)
        #expect(!game.isPassing)
    }

    // MARK: - Trick pause

    @Test func finishedTrickIsHeldUntilTapped() async {
        let game = makeGame(trickPause: 60, timeScale: 1)
        let mine = cards("3c 2d 3d 4d 5d 6d 7d 8d 9d 10d Jd Qd Kd")
        game.setStateForTesting(position(deal(you: mine, twoOfClubsSeat: 1)))
        game.start()
        await game.settle()
        game.play(Card(.three, .clubs))
        // Wait for the trick to complete and be held on screen.
        for _ in 0..<200 where !game.isHoldingTrick { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(game.isHoldingTrick)
        #expect(game.statusText.contains("the trick · tap to continue"))
        let before = ContinuousClock.now
        game.skipTrickPause()
        await game.settle()
        #expect(!game.isHoldingTrick)
        #expect(ContinuousClock.now - before < .seconds(30))
    }

    // MARK: - Status text

    @Test func noFlashingStatusWhileCPUsPlay() {
        let mine = cards("Qs 2h 3h 4h 3c 4c 5c 2d 3d 4d 2s 3s 4s")
        let game = makeGame()
        game.setStateForTesting(position(deal(you: mine, twoOfClubsSeat: 1)))
        #expect(game.statusText == "")
        // VoiceOver still hears whose turn it is.
        #expect(game.turnAnnouncement == "\(game.players[1].name) is playing")
    }

    @Test func noYourTurnTextButVoiceOverHearsIt() async {
        let mine = cards("3c 4c 2d 3d 4d 5d 6d 7d 8d 9d 10d Jd Qd")
        let game = makeGame()
        game.setStateForTesting(position(deal(you: mine, twoOfClubsSeat: 1)))
        game.start()
        await game.settle()
        #expect(game.isMyTurn)
        #expect(game.statusText == "")
        #expect(game.turnAnnouncement == "Your turn")
    }

    // MARK: - No-pass hands

    /// Plays hands until the fourth (a no-pass hand) has been dealt.
    private func gameAtNoPassHand() async -> GameController {
        let game = makeGame()
        game.start()
        await game.settle()
        while game.state.handNumber < 3 {
            if game.isPassing { await game.passThree() }
            await game.playOutHand()
            game.nextHand()
            await game.settle()
        }
        return game
    }

    /// Reported: a no-pass hand started abruptly. It now waits, like a passing hand, until you tap Start round.
    @Test func noPassHandWaitsForYouToStart() async {
        let game = await gameAtNoPassHand()
        #expect(game.state.passDirection == .hold)
        #expect(game.awaitingHoldStart)
        #expect(game.statusText == "No passing this round")
        // Nobody plays, not even a CPU holding the 2♣, and nothing is greyed out or playable yet.
        #expect(game.state.currentTrick?.plays.isEmpty == true)
        #expect(!game.isMyTurn)
        #expect(game.dimmedCards.isEmpty)
        #expect(!game.canAskForHint)
        let card = game.myHand[0]
        game.play(card)
        await game.settle()
        #expect(game.myHand.contains(card), "a card tap doesn't skip the prompt")

        game.startRound()
        await game.settle()
        #expect(!game.awaitingHoldStart)
        if game.state.hands[0].contains(.twoOfClubs) {
            #expect(game.mustLeadTwoOfClubs)
        } else {
            #expect(game.state.currentTrick?.plays.isEmpty == false || game.state.completedTricks.count > 0)
        }
    }

    @Test func resumingAnUnstartedNoPassHandShowsThePromptAgain() async {
        let saved = await gameAtNoPassHand().state
        let game = makeGame()
        game.setStateForTesting(saved)
        game.start()
        await game.settle()
        #expect(game.awaitingHoldStart)
        #expect(game.state.currentTrick?.plays.isEmpty == true)
    }

    @Test func passingHandsDontShowTheNoPassPrompt() async {
        let game = makeGame()
        game.start()
        await game.settle()
        #expect(game.state.passDirection == .left)
        #expect(!game.awaitingHoldStart)
        #expect(game.isPassing)
    }

    // MARK: - Big moments

    /// You hold only penalty cards, so even on the first trick you may play the Q♠ or a heart.
    /// Seat 1 leads the 2♣ and holds the only other heart with every other suit beside it, so no CPU
    /// plays a heart before your next turn (a void CPU would sensibly dump it).
    private func onlyPenaltyCards(rules: RuleSet = .standard) -> GameController {
        let game = makeGame(rules: rules)
        game.setStateForTesting(position(onlyPenaltyHands, rules: rules))
        return game
    }

    private let onlyPenaltyHands: [[Card]] = [
        cards("Qs 2h 3h 4h 5h 6h 7h 8h 9h 10h Jh Qh Kh"),
        cards("2c 3c 4c 5c 2d 3d 4d 5d 2s 3s 4s 5s Ah"),
        cards("6c 7c 8c 9c 10c 6d 7d 8d 9d 6s 7s 8s 9s"),
        cards("Jc Qc Kc Ac 10d Jd Qd Kd Ad 10s Js Ks As"),
    ]

    @Test func queenOfSpadesGetsItsMoment() async {
        let game = onlyPenaltyCards()
        game.start()
        await game.settle()
        let shakes = game.shakes
        game.play(.queenOfSpades)
        await game.settle()
        // Standard rules: the Q♠ also breaks hearts, which the queen's moment mentions.
        #expect(game.lastMoment == .queen(playedBy: 0, breaksHearts: true))
        #expect(game.shakes == shakes + 1)
        #expect(game.moment == nil) // it fades once the hold is over
    }

    @Test func queenThatDoesNotBreakHearts() async {
        var rules = RuleSet.standard
        rules.queenBreaksHearts = false
        let game = onlyPenaltyCards(rules: rules)
        game.start()
        await game.settle()
        game.play(.queenOfSpades)
        await game.settle()
        #expect(game.lastMoment == .queen(playedBy: 0, breaksHearts: false))
    }

    @Test func firstHeartGetsItsMoment() async {
        let game = onlyPenaltyCards()
        game.start()
        await game.settle()
        let shakes = game.shakes
        game.play(Card(.two, .hearts))
        await game.settle()
        #expect(game.lastMoment == .heartsBroken(by: 0))
        #expect(game.shakes == shakes) // only the queen shakes the table
    }

    /// Reported: when the first heart finished the trick, the moment hid the trick and the pickup felt
    /// rushed. Everything waits: the card lands, the moment plays and fades, a calm beat, and only then
    /// the trick's full pause before it's swept away.
    @Test func momentPausesTheGameAndLeavesTheTrickToRead() async {
        let game = onlyPenaltyCards() // seat 1 leads, so your heart is the trick's last card
        game.start()
        await game.settle()
        #expect(game.state.currentTrick?.plays.count == 3)
        let before = game.pauseLog.count
        game.play(Card(.two, .hearts))
        await game.settle()
        #expect(game.lastMoment == .heartsBroken(by: 0))
        let pacing = Array(game.pauseLog.dropFirst(before).prefix(5))
        #expect(pacing == [GameController.momentLead, GameController.momentDuration, GameController.momentFade,
                           GameController.momentSettle, game.trickPause])
        #expect(game.moment == nil)
    }

    /// Reported: a buzz on every card tap was too much. Only the queen, hearts breaking and a moon shot buzz.
    @Test func onlyBigMomentsBuzz() async {
        let ordinary = makeGame()
        ordinary.start()
        await ordinary.settle()
        await ordinary.passThree()
        await ordinary.playOutHand()
        // A whole hand: every buzz is one of the three big moments, and each happens at most once.
        #expect(ordinary.buzzes.allSatisfy { [.queen, .heartsBroken, .moon].contains($0) })
        #expect(ordinary.buzzes.filter { $0 == .queen }.count <= 1)
        // Hearts breaking buzzes once; a Polish moon (25 points) at the end shares that buzz.
        let polish = ordinary.lastMoment == .polishMoon ? 1 : 0
        #expect(ordinary.buzzes.filter { $0 == .heartsBroken }.count <= 1 + polish)

        let queen = onlyPenaltyCards()
        queen.start()
        await queen.settle()
        queen.play(.queenOfSpades)
        await queen.settle()
        #expect(queen.buzzes == [.queen])

        let heart = onlyPenaltyCards()
        heart.start()
        await heart.settle()
        heart.play(Card(.two, .hearts))
        await heart.settle()
        #expect(heart.buzzes == [.heartsBroken])

        // Tapping a card you can't play shows why, but doesn't buzz.
        let illegal = onlyPenaltyCards()
        illegal.start()
        await illegal.settle()
        illegal.play(Card(.ace, .spades))
        await illegal.settle()
        #expect(illegal.buzzes.isEmpty)
    }

    /// Settings "Buzz on every card" (off by default): a light tap when you play or pick a card.
    @Test func buzzOnEveryCardIsOptional() async {
        let defaults = freshDefaults()
        defaults.set(true, forKey: Haptics.everyCardKey)
        let game = makeGame(seed: youHoldTwoOfClubs, defaults: defaults)
        #expect(game.buzzEveryCard)
        game.start()
        await game.settle()
        game.togglePass(game.myHand[1])
        #expect(game.buzzes == [.card], "picking a card to pass taps")
        game.togglePass(game.myHand[1]) // put it back before passing three
        await game.passThree(keeping: .twoOfClubs)
        let before = game.buzzes.count
        game.play(.twoOfClubs)
        await game.settle()
        #expect(game.buzzes.dropFirst(before).first == .card, "playing your card taps")

        let quiet = makeGame(seed: youHoldTwoOfClubs)
        #expect(!quiet.buzzEveryCard, "off by default")
    }

    /// Settings opened at the table apply when they close (rules wait for the next game).
    @Test func settingsChangedMidGameApply() async {
        let defaults = freshDefaults()
        let game = makeGame(defaults: defaults)
        game.start()
        await game.settle()
        defaults.set(false, forKey: "play.greyOut")
        defaults.set(true, forKey: Haptics.everyCardKey)
        defaults.set(true, forKey: "play.autoForced.v2")
        defaults.set(2.0, forKey: "cpu.speed")
        defaults.set(false, forKey: "coach.enabled")
        game.applySettings()
        #expect(!game.greyOutUnplayable && game.buzzEveryCard && game.autoPlayForcedMoves)
        #expect(game.cpuDelay == 0.2 && abs(game.trickPause - 0.55) < 0.0001)
        #expect(!game.coachEnabled && game.hint == nil)
        #expect(game.state.rules == .standard, "rules don't change mid-game")
    }

    /// Reported: the hearts-broken animation stuttered after haptics were turned on mid-game. The
    /// first buzz started the haptic hardware cold; switching haptics on now warms it up right away.
    @Test func turningHapticsOnMidGameWarmsThemUp() async {
        let defaults = freshDefaults()
        let game = makeGame(defaults: defaults)
        game.start()
        await game.settle()
        defaults.set(false, forKey: Haptics.enabledKey)
        game.applySettings()
        #expect(!Haptics.enabled)
        let before = Haptics.preparedCount
        defaults.set(true, forKey: Haptics.enabledKey)
        game.applySettings()
        #expect(Haptics.enabled)
        #expect(Haptics.preparedCount > before, "the generators are ready before the next big moment")
    }

    /// Reported: the scorecard appeared the instant the last card landed. The last trick stays up
    /// longer, and there's a beat after it's swept before the summary.
    @Test func lastTrickLingersBeforeTheScorecard() async {
        let game = makeGame(trickPause: 1.1)
        game.start()
        await game.settle()
        await game.passThree()
        await game.playOutHand()
        let log = game.pauseLog
        let last = log.lastIndex(of: 1.1 + GameController.lastTrickExtra)
        #expect(last != nil, "the last trick holds for longer")
        #expect(log.contains(GameController.beforeSummary))
        // Every other trick keeps the normal pause.
        #expect(log.filter { $0 == 1.1 }.count >= 12)
        #expect(game.showHandSummary)
    }

    /// The same calm beat after a moment mid-trick, before the next player's card.
    @Test func momentMidTrickWaitsBeforeTheNextCard() async {
        let mine = cards("Qs 2h 3h 4h 5h 6h 7h 8h 9h 10h Jh Qh Kh")
        let game = makeGame()
        game.setStateForTesting(position(deal(you: mine, twoOfClubsSeat: 2))) // you play third
        game.start()
        await game.settle()
        #expect(game.state.currentTrick?.plays.count == 2)
        let before = game.pauseLog.count
        game.play(Card(.two, .hearts))
        await game.settle()
        let pacing = Array(game.pauseLog.dropFirst(before).prefix(5))
        #expect(pacing == [GameController.momentLead, GameController.momentDuration, GameController.momentFade,
                           GameController.momentSettle, game.cpuDelay])
    }

    /// Reported: with "Q♠ breaks hearts", the queen often comes first and the first heart got no moment.
    @Test func firstHeartGetsItsMomentEvenAfterTheQueenBrokeHearts() async {
        let game = onlyPenaltyCards()
        game.start()
        await game.settle()
        game.play(.queenOfSpades)
        await game.settle()
        #expect(game.lastMoment == .queen(playedBy: 0, breaksHearts: true))
        #expect(game.state.heartsBroken)
        // Play on until someone plays the first heart (you hold nothing else, so it's soon).
        while game.state.phase == .playing, !game.state.playedCards.contains(where: { $0.suit == .hearts }) {
            guard game.isMyTurn, let card = game.legalCards.min() else { await game.settle(); continue }
            game.play(card)
            await game.settle()
        }
        guard case .heartsBroken = game.lastMoment else {
            Issue.record("expected the first heart's moment, got \(String(describing: game.lastMoment))")
            return
        }
    }

    @Test func onlyTheFirstHeartGetsAMoment() async {
        let game = onlyPenaltyCards()
        game.start()
        await game.settle()
        game.play(Card(.two, .hearts))
        await game.settle()
        #expect(game.lastMoment == .heartsBroken(by: 0))
        // Later hearts: no new moment, so a queen-free run leaves the last moment unchanged.
        var hearts = 1
        while game.state.phase == .playing, hearts < 4 {
            // Avoid the Q♠ unless it's the only legal card (a spade lead), or this would spin forever.
            let legal = game.legalCards
            guard game.isMyTurn, let card = legal.filter({ $0 != .queenOfSpades }).min() ?? legal.first else {
                await game.settle(); continue
            }
            game.play(card)
            await game.settle()
            hearts += 1
        }
        if !game.state.playedCards.contains(.queenOfSpades) {
            #expect(game.lastMoment == .heartsBroken(by: 0))
        }
    }

    @Test func ordinaryCardsHaveNoMoment() async {
        let game = makeGame(seed: youHoldTwoOfClubs)
        game.start()
        await game.settle()
        await game.passThree()
        game.play(.twoOfClubs)
        await game.settle()
        #expect(game.lastMoment == nil)
    }

    @Test func flightOffsetsPointTowardEachSeat() {
        #expect(GameController.flightOffset(toward: 1).width < 0)
        #expect(GameController.flightOffset(toward: 2).height < -400)
        #expect(GameController.flightOffset(toward: 3).width > 0)
        #expect(GameController.flightOffset(toward: 0).height > 0)
    }
}
