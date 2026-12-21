import SwiftUI
import Testing
@testable import Hearts
@testable import HeartsEngine

/// Renders every screen in its main states. Catches crashes in view code (bad indexes, missing state)
/// and keeps the views covered; the journey UI tests check the behavior.
@MainActor
@Suite("View rendering", .serialized, .timeLimit(.minutes(2)))
struct ViewRenderingTests {

    private func render(_ view: some View, size: CGSize = CGSize(width: 393, height: 852)) {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 1
        #expect(renderer.uiImage != nil)
    }

    @Test func homeScreenInEveryLeague() {
        for league in League.allCases {
            var progress = PlayerProgress()
            progress.debugSet(rank: LeagueRank(league, league == .champion ? 1 : 2), lp: 50)
            render(HomeView(progress: progress, canContinue: league == .gold, onPlay: { _ in }, onContinue: {}))
            render(LeagueBadge(rank: progress.rank))
        }
    }

    @Test func leagueCardDuringAPromotionSeries() {
        var progress = PlayerProgress()
        progress.debugSet(rank: LeagueRank(.gold, 1), lp: 150)
        for _ in 0..<3 { _ = progress.record(place: 1, hands: []) }
        render(LeagueCard(progress: progress))
    }

    @Test func settingsScreen() {
        render(SettingsView())
    }

    @Test func cardsInBothDeckStyles() {
        let defaults = AppEnvironment.defaults
        let saved = DeckStyle.shared.fourColor
        defer { DeckStyle.shared.fourColor = saved }
        for fourColor in [true, false] {
            DeckStyle.shared.fourColor = fourColor
            render(HStack {
                ForEach(Card.fullDeck, id: \.self) { CardView(card: $0, width: 40, dimmed: $0.suit == .hearts) }
            }, size: CGSize(width: 2200, height: 80))
        }
        render(CardBackView())
        render(HStack { ForEach(Suit.allCases, id: \.self) { SuitIcon(suit: $0, size: 20) } })
    }

    @Test func tableWhilePassing() async {
        let game = makeGame()
        game.start()
        await game.settle()
        render(TableView(game: game, onExit: {}, onPlayAgain: {}))
        for card in game.myHand.prefix(3) { game.togglePass(card) }
        render(TableView(game: game, onExit: {}, onPlayAgain: {}))
    }

    @Test func tableMidHandWithHintAndToast() async {
        let game = makeGame(seed: youHoldTwoOfClubs)
        game.start()
        await game.settle()
        await game.passThree()
        game.play(game.myHand.first { $0 != .twoOfClubs }!) // illegal: shows a toast
        game.requestHint()
        await game.settle()
        #expect(game.hint != nil)
        render(TableView(game: game, onExit: {}, onPlayAgain: {}))
        game.play(.twoOfClubs)
        await game.settle()
        render(TableView(game: game, onExit: {}, onPlayAgain: {}))
    }

    @Test func handSummaryAndGameOver() async {
        let game = makeGame(ranked: true)
        var progress = PlayerProgress()
        game.onGameFinished = { state in
            let before = progress
            let update = progress.record(game: state)
            return FinishedGame(update: update, before: before, after: progress)
        }
        game.start()
        await game.settle()
        await game.passThree()
        await game.playOutHand()
        let result = try! #require(game.lastHandResult)
        render(TableView(game: game, onExit: {}, onPlayAgain: {}))
        render(HandSummaryView(game: game, result: result))
        render(CoachReview(review: game.handReview, players: game.players))
        render(CoachReview(review: game.handReview, players: game.players, onReport: {}))
        let moon = MoonReview(headline: "Your moon shot fell short", points: [
            "On trick 10, Maya won with the A♥ and also took the J♥. That ended the moon shot.",
            "You kept the Q♠ on trick 2 when you could have dumped it on Kai. When the moon fell through, that cost you 13 points.",
        ])
        render(CoachReview(review: HandReview(insights: game.handReview.insights, moon: moon), players: game.players))
        render(MoonReviewCard(moon: moon))
        let pass = PassReview(headline: "Your pass", points: [
            "You passed the 3♦ and 5♣ but kept the A♠ and K♠. Passing high cards (or emptying a short suit) usually helps you more than passing low ones.",
            "Passing the A♠ and K♠ instead of the 3♦ and 5♣ would likely have kept the Q♠ off you.",
        ])
        render(CoachReview(review: HandReview(insights: [], moon: nil, pass: pass), players: game.players))
        // A row whose better card would have shot the moon shows the moon, not "−4 pts".
        let moonRow = Insight(trickNumber: 3, played: Card(.five, .spades), better: Card(.king, .spades), pointsSaved: 4,
                              reason: "If the others had played the same cards, you'd have shot the moon.",
                              shootsMoon: true)
        render(CoachReview(review: HandReview(insights: [moonRow], moon: nil), players: game.players))

        game.coachEnabled = false
        await game.playToGameOver()
        render(TableView(game: game, onExit: {}, onPlayAgain: {}))
        render(GameResultsView(game: game, onExit: {}, onPlayAgain: {}))
        render(GameResultsView(game: game, onExit: {}, onPlayAgain: {}), size: CGSize(width: 375, height: 667))
    }

    /// The results page after a practice game (no league or XP), and the guide at every kind of rank.
    @Test func resultsAfterPracticeAndTheLeagueGuide() async {
        let game = makeGame(ranked: false)
        game.start()
        await game.settle()
        game.coachEnabled = false
        await game.playToGameOver()
        #expect(game.finishedGame == nil)
        render(GameResultsView(game: game, onExit: {}, onPlayAgain: {}))

        var progress = PlayerProgress()
        for (rank, lp) in [(LeagueRank.start, 40), (LeagueRank(.platinum, 1), 180), (LeagueRank(.champion, 1), 320)] {
            progress.debugSet(rank: rank, lp: lp)
            for topic in [ProgressTopic.league, .xp] {
                render(ProgressGuideView(progress: progress, topic: topic, onClose: {}))
                render(ProgressGuideView(progress: progress, topic: topic, onClose: {}), size: CGSize(width: 375, height: 667))
            }
        }
        render(ResultsPanel(update: progress.record(place: 1, hands: []), onExplain: { _ in }))
    }

    @Test func onlySelectedCardsRiseAndHintsNeverMoveCards() {
        let five = Card(.five, .clubs), ten = Card(.ten, .clubs), king = Card(.king, .spades)
        let selected: Set<Card> = [five, ten]
        // Only selection lifts a card, so what's raised always matches the "Pass n/3" count.
        #expect(HandView.lift(five, selected: selected) == -26)
        #expect(HandView.lift(ten, selected: selected) == -26)
        #expect(HandView.lift(king, selected: selected) == 0)
        // A hinted card is only outlined: it stays in place in the fan, so no other card is covered.
        #expect(HandView.lift(king, selected: []) == 0)
    }

    @Test func bigMoments() async {
        let game = makeGame()
        let kinds: [GameController.Moment.Kind] = [
            .queen(playedBy: 2, breaksHearts: true), .queen(playedBy: 0, breaksHearts: false), .heartsBroken(by: 3),
        ]
        for kind in kinds {
            render(MomentView(moment: .init(kind: kind), players: game.players))
        }
        render(Text("table").modifier(TableShake(trigger: 1)))
    }

    /// Hand points: under 4 green, 4–8 grey, over 8 red.
    @Test func handPointColors() {
        for delta in [-10, 0, 1, 3] { #expect(HandSummaryView.deltaColor(delta) == .green) }
        for delta in [4, 6, 8] { #expect(HandSummaryView.deltaColor(delta) == Theme.ink.opacity(0.45)) }
        for delta in [9, 13, 26] { #expect(HandSummaryView.deltaColor(delta) == Theme.red) }
    }

    @Test func scoreboardBeforeAndDuringAGame() async {
        let game = makeGame()
        // Before any hand is done: totals only, and a note where the history will be.
        render(ScoreboardView(players: game.players, state: game.state) {})
        game.start()
        await game.settle()
        await game.passThree()
        await game.playOutHand()
        #expect(game.state.handHistory.count == 1)
        render(ScoreboardView(players: game.players, state: game.state) {})
        // A long game on a small phone (the history scrolls).
        game.coachEnabled = false
        await game.playToGameOver()
        #expect(game.state.handHistory.count > 1)
        render(ScoreboardView(players: game.players, state: game.state) {}, size: CGSize(width: 375, height: 667))
        for seat in 0..<4 {
            render(ScoreRow(player: game.players[seat], delta: game.lastHandResult?.scoreDeltas[seat], total: game.state.scores[seat]))
            render(ScoreRow(player: game.players[seat], total: game.state.scores[seat]))
        }
    }

    @Test func scoreDeltasRead() {
        #expect(ScoreRow.deltaText(0) == "—")
        #expect(ScoreRow.deltaText(5) == "+5")
        #expect(ScoreRow.deltaText(-10) == "-10")
    }

    /// The top bar's sides are the same width, so the status between them is centered on the screen.
    @Test func topBarSidesMatch() {
        #expect(TableView.sideWidth == 2 * TopBarIcon.size + TableView.barSpacing)
        render(TopBarIcon(systemName: "list.number"))
        #expect(TableView.handInfoLabel(handNumber: 0, direction: .left) == "Hand 1, pass left")
        #expect(TableView.handInfoLabel(handNumber: 2, direction: .across) == "Hand 3, pass across")
        #expect(TableView.handInfoLabel(handNumber: 3, direction: .hold) == "Hand 4, no passing")
    }

    /// The trick area holds a card toward each seat (it may give up some height on a small phone, but
    /// only down to 60%, while the trick is empty during the pass).
    @Test func trickAreaHoldsFourCards() {
        for width in [375.0, 402, 440] {
            let card = TrickView.cardWidth(forTable: width)
            let area = TrickView.areaSize(forTable: width)
            #expect(area.width >= card * 2.5 && area.height >= card * 1.42 + 2 * card * 0.76)
            #expect(TrickView.areaHeight(forTable: width) == area.height)
        }
    }

    @Test func dialogsRender() {
        render(NewGameDialog(prompt: NewGamePrompt(mode: .ranked, forfeitsRanked: true), onConfirm: {}, onKeepPlaying: {}, onCancel: {}))
        render(NewGameDialog(prompt: NewGamePrompt(mode: .practice(.casual), forfeitsRanked: false), onConfirm: {}, onKeepPlaying: {}, onCancel: {}))
        render(PracticePicker(onPick: { _ in }, onCancel: {}))
        let unfinished = SavedGame(seed: 1, tiers: [.expert, .expert, .expert], state: GameState(seed: 1), rng: SeededRNG(seed: 1), ranked: false)
        render(PracticePicker(inProgress: PracticeInProgress(unfinished), onPick: { _ in }, onCancel: {}))
        #expect(BotTier.allCases.allSatisfy { !$0.practiceBlurb.isEmpty })
    }

    @Test func hintBubbleWithBullets() {
        render(HintBubble(hint: Hint(cards: [.queenOfSpades], reason: "Pass the Q♠.",
                                     details: ["Q♠: with only 1 low spade to protect it, you could be forced to take it."]),
                          rules: .standard) {})
        render(HintBubble(hint: Hint(cards: [], reason: "Your hand is strong enough to shoot the moon.",
                                     details: ["If anyone else takes a point card, the moon is off."]),
                          rules: .standard) {})
        render(HintBubble(hint: Hint(cards: [.queenOfSpades], reason: "Pass the Q♠."), rules: .standard,
                          onReport: {}) {})
        render(MoonInfo(rules: .standard))
        render(MoonInfo(rules: RuleSet(moonStyle: .subtractFromSelf)))
    }

    @Test func resultsPanelForEveryKindOfUpdate() {
        var progress = PlayerProgress()
        for place in 1...4 {
            render(ResultsPanel(update: progress.record(place: place, hands: [])))
        }
        // Climb far enough to see promotions and series events.
        for _ in 0..<12 {
            render(ResultsPanel(update: progress.record(place: 1, hands: [])))
        }
        progress.debugSet(rank: LeagueRank(.platinum, 3), lp: 0)
        for _ in 0..<3 {
            render(ResultsPanel(update: progress.record(place: 4, hands: [])))
        }
    }
}
