import Foundation
import SwiftUI
import Testing
@testable import Hearts
@testable import HeartsEngine

@MainActor
@Suite("Save, resume and progress", .serialized, .timeLimit(.minutes(3)))
struct PersistenceAndProgressTests {

    // MARK: - GameStore

    @Test func storeRoundTripsASavedGame() {
        let store = freshStore()
        let game = makeGame(seed: 42, tiers: [.casual, .solid, .sharp], ranked: true)
        store.save(game.snapshot)
        #expect(store.load() == game.snapshot)
        store.clear()
        #expect(store.load() == nil)
    }

    /// Bronze beginners get sharper each division, and a resumed game keeps the same table.
    @Test func aBronzeTablesMistakeRateIsUsedAndSurvivesResume() throws {
        let store = freshStore()
        let rate = try #require(ProgressionConfig.standard.beginnerMistakeRate(for: LeagueRank(.bronze, 1)))
        let game = GameController(rules: .standard, tiers: [.rookie, .casual, .rookie], ranked: true, seed: 8,
                                  beginnerMistakeRate: rate, cpuDelay: 0, trickPause: 0, store: store,
                                  defaults: freshDefaults(), timeScale: 0)
        #expect((game.bots[1] as? BeginnerBot)?.mistakeRate == rate)
        #expect((game.bots[3] as? BeginnerBot)?.mistakeRate == rate)
        #expect(!(game.bots[2] is BeginnerBot)) // only beginners take the Bronze rate
        store.save(game.snapshot)
        let saved = try #require(store.load())
        #expect(saved.beginnerMistakeRate == rate)
        let resumed = GameController(saved: saved, cpuDelay: 0, trickPause: 0, autoPlayForcedMoves: false,
                                     store: nil, defaults: freshDefaults(), timeScale: 0)
        #expect((resumed.bots[1] as? BeginnerBot)?.mistakeRate == rate)
        // Practice games (no rate) keep the tier's default.
        #expect((makeGame().bots[1] as? BeginnerBot)?.mistakeRate == BotTier.rookie.defaultBlunderRate)
    }

    /// Saves from before Bronze divisions had their own mistake rate still load, with the default.
    @Test func oldSavesWithoutAMistakeRateStillLoad() throws {
        let store = freshStore()
        store.save(makeGame(seed: 4).snapshot)
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: store.url)) as? [String: Any])
        #expect(json["beginnerMistakeRate"] == nil)
        json.removeValue(forKey: "beginnerMistakeRate")
        try JSONSerialization.data(withJSONObject: json).write(to: store.url)
        let saved = try #require(store.load())
        #expect(saved.beginnerMistakeRate == nil)
    }

    @Test func corruptSaveLoadsAsNothing() throws {
        let store = freshStore()
        try FileManager.default.createDirectory(at: store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.url)
        #expect(store.load() == nil)
    }

    @Test func gameIsSavedAsItIsPlayed() async {
        let store = freshStore()
        let game = makeGame(store: store)
        game.start()
        await game.settle()
        #expect(store.load()?.state == game.state)
        await game.passThree()
        #expect(store.load()?.state == game.state)
        #expect(store.load()?.state.phase == .playing)
    }

    @Test func resumedGameMatchesWhereYouLeftOff() async {
        let store = freshStore()
        let game = makeGame(seed: 5, tiers: [.rookie, .casual, .rookie], ranked: true, store: store)
        game.start()
        await game.settle()
        await game.passThree()
        if game.isMyTurn, let card = game.legalCards.min() { game.play(card); await game.settle() }

        let saved = try! #require(store.load())
        let resumed = GameController(saved: saved, cpuDelay: 0, trickPause: 0, autoPlayForcedMoves: false,
                                     store: store, defaults: freshDefaults(), timeScale: 0)
        #expect(resumed.state == game.state)
        #expect(resumed.players.map(\.name) == game.players.map(\.name))
        #expect(resumed.ranked)
        #expect(resumed.snapshot == game.snapshot)
    }

    @Test func resumingAFinishedHandShowsItsSummary() async {
        let store = freshStore()
        let game = makeGame(store: store)
        game.start()
        await game.settle()
        await game.passThree()
        await game.playOutHand()
        let resumed = GameController(saved: store.load()!, cpuDelay: 0, trickPause: 0, autoPlayForcedMoves: false,
                                     store: store, defaults: freshDefaults(), timeScale: 0)
        resumed.start()
        #expect(resumed.showHandSummary)
        #expect(resumed.lastHandResult == game.lastHandResult)
    }

    @Test func oldSavesWithoutRankedFlagResumeAsPractice() {
        var saved = makeGame().snapshot
        saved.ranked = nil
        let resumed = GameController(saved: saved, cpuDelay: 0, trickPause: 0, autoPlayForcedMoves: false,
                                     store: nil, defaults: freshDefaults(), timeScale: 0)
        #expect(!resumed.ranked)
    }

    @Test func finishedGameIsRemovedFromStorage() async {
        let store = freshStore()
        let defaults = freshDefaults()
        defaults.set(false, forKey: "coach.enabled") // skip reviews to keep the test quick
        var rules = RuleSet.standard
        rules.endScore = 50
        let game = makeGame(rules: rules, store: store, defaults: defaults)
        game.start()
        await game.settle()
        await game.playToGameOver()
        #expect(game.state.phase == .gameOver)
        #expect(store.load() == nil)
        #expect(game.statusText == "Game over")
    }

    // MARK: - Progress

    @Test func rankedGameReportsProgressOnce() async {
        let defaults = freshDefaults()
        defaults.set(false, forKey: "coach.enabled")
        var rules = RuleSet.standard
        rules.endScore = 50
        let game = makeGame(ranked: true, rules: rules, defaults: defaults)
        var calls = 0
        var progress = PlayerProgress()
        game.onGameFinished = { state in
            calls += 1
            let before = progress
            let update = progress.record(game: state)
            return FinishedGame(update: update, before: before, after: progress)
        }
        game.start()
        await game.settle()
        await game.playToGameOver()
        #expect(calls == 1)
        #expect(game.progressUpdate != nil)
        #expect(progress.gamesPlayed == 1)
    }

    @Test func practiceGameNeverTouchesProgress() async {
        let defaults = freshDefaults()
        defaults.set(false, forKey: "coach.enabled")
        var rules = RuleSet.standard
        rules.endScore = 50
        let game = makeGame(ranked: false, rules: rules, defaults: defaults)
        var calls = 0
        game.onGameFinished = { _ in calls += 1; return nil }
        game.start()
        await game.settle()
        await game.playToGameOver()
        #expect(calls == 0)
        #expect(game.progressUpdate == nil)
    }

    @Test func progressStoreRoundTrips() {
        let store = ProgressStore(defaults: freshDefaults())
        #expect(store.load() == PlayerProgress())
        var progress = PlayerProgress()
        progress.debugSet(rank: LeagueRank(.gold, 2), lp: 40)
        store.save(progress)
        #expect(store.load() == progress)
    }

    @Test func corruptProgressFallsBackToANewPlayer() {
        let defaults = freshDefaults()
        defaults.set(Data("junk".utf8), forKey: ProgressStore.key)
        #expect(ProgressStore(defaults: defaults).load() == PlayerProgress())
    }

    // MARK: - Coach at the table

    @Test func coachToggleIsRememberedAndClearsTheHint() async {
        let defaults = freshDefaults()
        let game = makeGame(defaults: defaults)
        #expect(game.coachEnabled) // on by default
        game.toggleCoach()
        #expect(!game.coachEnabled)
        #expect(defaults.bool(forKey: "coach.enabled") == false)
        #expect(makeGame(defaults: defaults).coachEnabled == false)
        game.start()
        await game.settle()
        #expect(!game.canAskForHint)
        game.requestHint()
        await game.settle()
        #expect(game.hint == nil)
    }

    @Test func passHintSuggestsThreeOfYourCards() async {
        let game = makeGame()
        game.start()
        await game.settle()
        #expect(game.canAskForHint)
        game.requestHint()
        await game.settle()
        let hint = try! #require(game.hint)
        #expect(hint.cards.count == 3)
        #expect(Set(hint.cards).isSubset(of: Set(game.myHand)))
        #expect(!hint.reason.isEmpty)
        // Asking again hides it.
        game.requestHint()
        #expect(game.hint == nil)
    }

    @Test func playHintSuggestsALegalCardAndClearsAfterPlaying() async {
        let mine = cards("3c 4c 2d 3d 4d 5d 6d 7d 8d 9d 10d Jd Qd")
        let game = makeGame()
        game.setStateForTesting(position(deal(you: mine, twoOfClubsSeat: 1)))
        game.start()
        await game.settle()
        game.requestHint()
        await game.settle()
        let hint = try! #require(game.hint)
        // One card, or a few that play exactly alike (e.g. 3♣ and 4♣).
        #expect(!hint.cards.isEmpty)
        #expect(Set(hint.cards).isSubset(of: game.legalCards))
        game.play(hint.cards[0])
        await game.settle()
        #expect(game.hint == nil)
    }

    @Test func reviewIsWrittenAfterTheHandOnlyWithCoachOn() async {
        let on = makeGame(seed: 11)
        on.start()
        await on.settle()
        await on.passThree()
        await on.playOutHand()
        #expect(on.handReview.insights.count <= 3)

        let defaults = freshDefaults()
        defaults.set(false, forKey: "coach.enabled")
        let off = makeGame(seed: 11, defaults: defaults)
        off.start()
        await off.settle()
        await off.passThree()
        await off.playOutHand()
        #expect(off.handReview.isEmpty)
    }
}

@MainActor
@Suite("App environment and preferences", .serialized)
struct EnvironmentTests {
    @Test func unitTestsRunInTheQuietHost() {
        #expect(AppEnvironment.isUnitTest)
        #expect(!AppEnvironment.isUITest)
        #expect(AppEnvironment.timeScale == 1)
        #expect(AppEnvironment.fixedSeed == nil)
        #expect(AppEnvironment.value(after: "-no-such-flag") == nil)
        AppEnvironment.resetUITestStateIfNeeded() // a no-op outside UI tests
    }

    @Test func preferencesMapToRules() {
        let defaults = AppEnvironment.defaults
        let keys = ["rules.jackOfDiamonds", "rules.endScore", "rules.moonSubtracts", "rules.queenBreaksHearts"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }

        for key in keys { defaults.removeObject(forKey: key) }
        #expect(Preferences().rules == .standard)

        defaults.set(true, forKey: "rules.jackOfDiamonds")
        defaults.set(50, forKey: "rules.endScore")
        defaults.set(true, forKey: "rules.moonSubtracts")
        defaults.set(false, forKey: "rules.queenBreaksHearts")
        let rules = Preferences().rules
        #expect(rules.jackOfDiamonds)
        #expect(rules.endScore == 50)
        #expect(rules.moonStyle == .subtractFromSelf)
        #expect(!rules.queenBreaksHearts)
    }

    @Test func suitColorsFollowTheDeckSetting() {
        let defaults = AppEnvironment.defaults
        let saved = DeckStyle.shared.fourColor
        defer { DeckStyle.shared.fourColor = saved }

        DeckStyle.shared.fourColor = true
        #expect(Theme.suitColor(.clubs) == Theme.clubGreen)
        #expect(Theme.suitColor(.diamonds) == Theme.diamondBlue)
        #expect(Theme.suitColor(.hearts) == Theme.red)
        #expect(Theme.suitColor(.spades) == Theme.ink)
        DeckStyle.shared.fourColor = false
        #expect(Theme.suitColor(.clubs) == Theme.ink)
        #expect(Theme.suitColor(.diamonds) == Theme.red)
    }

    /// Colors of each run of colored text, e.g. ["10♣": clubs color].
    private func coloredRuns(_ text: String) -> [(String, Color)] {
        let attributed = suitColored(text)
        return attributed.runs.compactMap { run in
            run.foregroundColor.map { (String(attributed[run.range].characters), $0) }
        }
    }

    @Test func cardsInCoachTextMatchTheirSuitColors() {
        let defaults = AppEnvironment.defaults
        let saved = DeckStyle.shared.fourColor
        defer { DeckStyle.shared.fourColor = saved }
        DeckStyle.shared.fourColor = true

        let text = "Pass the 10♣, Q♠ and A♥. Short-suits you in ♦."
        let runs = coloredRuns(text)
        #expect(runs.map(\.0) == ["10♣", "Q♠", "A♥", "♦"])
        #expect(runs.map(\.1) == [Theme.clubGreen, Theme.ink, Theme.red, Theme.diamondBlue])
        // The words around them are untouched.
        #expect(String(suitColored(text).characters) == text)

        DeckStyle.shared.fourColor = false
        #expect(coloredRuns("10♣ and 4♦").map(\.1) == [Theme.ink, Theme.red])
    }

    @Test func plainWordsAreNotMistakenForCards() {
        #expect(coloredRuns("A high card, Queen and Jack, 10 points").isEmpty)
        #expect(String(suitColored("").characters).isEmpty)
    }

    @Test func pointLabelsUseSingular() {
        #expect(points(1) == "1 pt")
        #expect(points(0) == "0 pts")
        #expect(points(26) == "26 pts")
    }

    @Test func cardTestIDsAreUnique() {
        #expect(Set(Card.fullDeck.map(\.testID)).count == 52)
        #expect(Card.queenOfSpades.testID == "Q-spades")
    }
}

@MainActor @Suite struct MoonLinkTests {
    @Test func linksTheFirstMoonMentionOnce() {
        let (text, linked) = moonLinked(AttributedString("Your hand is strong enough to shoot the moon. Go for the moon!"))
        #expect(linked)
        #expect(String(text.characters) == "Your hand is strong enough to shoot the moon ⓘ. Go for the moon!")
        let links = text.runs.compactMap(\.link)
        #expect(!links.isEmpty && links.allSatisfy { $0 == moonInfoURL })
        let linkedText = text.runs.filter { $0.link != nil }.map { String(text[$0.range].characters) }.joined()
        #expect(linkedText == "shoot the moon ⓘ")
    }

    @Test func leavesOtherTextAlone() {
        let (text, linked) = moonLinked(AttributedString("Lead the 4♠ to flush out the Q♠."))
        #expect(!linked)
        #expect(text.runs.allSatisfy { $0.link == nil })
    }

    @Test func keepsSuitColorsAroundTheLink() {
        let (text, _) = moonLinked(suitColored("Shooting the moon is off: the Q♠ is in this trick."))
        #expect(String(text.characters).hasPrefix("Shooting the moon ⓘ is off"))
        let queen = text.runs.first { String(text[$0.range].characters) == "Q♠" }
        #expect(queen?.foregroundColor != nil)
    }
}

@MainActor @Suite struct HintReportAppTests {
    @Test func noHintNoReport() {
        let game = makeGame()
        #expect(game.hintReport(note: "x") == nil)
    }

    @Test func aReportCapturesThePositionTheHintAndTheNote() async throws {
        let game = makeGame(seed: youHoldTwoOfClubs)
        game.start()
        await game.settle()
        game.requestHint()
        await game.settle()
        let hint = try #require(game.hint)
        let report = try #require(game.hintReport(note: "  I'm last, it wins for sure \n"))
        #expect(report.note == "I'm last, it wins for sure")
        #expect(report.hint == hint)
        #expect(report.state == game.state)
        #expect(report.seat == GameController.you)
        #expect(report.names == game.players.map(\.name))
        #expect(report.format == HintReport.currentFormat)

    }

    /// The GitHub issue link carries the exact position, and the tests can read it back from the issue.
    @Test func theIssueLinkCarriesThePosition() async throws {
        let game = makeGame(seed: youHoldTwoOfClubs)
        game.start()
        await game.settle()
        game.requestHint()
        await game.settle()
        let report = try #require(game.hintReport(note: ""))
        let link = HintReportLink.link(for: report)
        #expect(link.clipboard == nil, "a passing-time position fits in the link")
        let text = link.url.absoluteString
        #expect(text.hasPrefix("https://github.com/simonpfeif/Hearts/issues/new?title=Hint%20report"))
        #expect(text.count <= HintReportLink.maxLength)
        #expect(!text.contains("+"), "base64 + must be escaped or GitHub reads it as a space")
        // What GitHub puts in the issue body is the decoded body; the report comes back from it exactly.
        let components = try #require(URLComponents(url: link.url, resolvingAgainstBaseURL: false))
        let body = try #require(components.queryItems?.first { $0.name == "body" }?.value)
        #expect(body.hasPrefix("**What seems wrong?**"))
        #expect(body.contains("**The coach said:** \(report.hint!.reason)"))
        #expect(HintReportLink.report(fromIssueBody: body) == report)
    }

    @Test func aPositionTooLongForTheLinkGoesToTheClipboard() async throws {
        let game = makeGame(seed: youHoldTwoOfClubs)
        game.start()
        await game.settle()
        game.requestHint()
        await game.settle()
        var report = try #require(game.hintReport(note: ""))
        report.note = String(repeating: "much too long ", count: 600)
        let link = HintReportLink.link(for: report)
        let position = try #require(link.clipboard)
        #expect(link.url.absoluteString.count <= HintReportLink.maxLength)
        #expect(link.url.absoluteString.contains("paste%20the%20position"))
        #expect(HintReportLink.report(fromIssueBody: "```hint-report\n\(position)\n```") == report)
    }

    /// The flag on the end-of-hand review: the whole hand rides along, so the review can be replayed.
    @Test func aReviewReportCarriesTheWholeHand() async throws {
        let game = makeGame()
        game.start()
        await game.settle()
        #expect(game.reviewReport(note: "") == nil, "no review before a hand finishes")
        await game.passThree()
        await game.playOutHand()
        let report = try #require(game.reviewReport(note: "too harsh"))
        #expect(report.isReview && report.hint == nil)
        #expect(report.tricks?.count == 13)
        #expect(report.review == game.handReview.lines)
        #expect(HintReportLink.title(for: report) == "Review report: hand 1")

        let link = HintReportLink.link(for: report)
        let components = try #require(URLComponents(url: link.url, resolvingAgainstBaseURL: false))
        let body = try #require(components.queryItems?.first { $0.name == "body" }?.value)
        #expect(body.contains("**The coach's review:**"))
        #expect(link.url.absoluteString.count <= HintReportLink.maxLength)
        let carried = link.clipboard.map { "```hint-report\n\($0)\n```" } ?? body
        let back = try #require(HintReportLink.report(fromIssueBody: carried))
        #expect(back == report)
        // Replaying the hand gives the same review.
        let replayed = Coach.reviewHand(handStart: back.state, tricks: back.tricks!, seat: 0, names: back.names)
        #expect(replayed.lines == report.review)
    }

    @Test func reportsShowInDebugBuilds() {
        #expect(AppEnvironment.showsHintReports)
        #expect(AppEnvironment.appVersion.contains("("))
    }
}

@MainActor @Suite struct NewGamePromptTests {
    private func saved(ranked: Bool?, over: Bool = false) -> SavedGame {
        var state = GameState(seed: 3)
        if over {
            // Play until someone reaches the end score.
            var rng = SeededRNG(seed: 3)
            while state.phase != .gameOver {
                if state.phase == .handOver { try? state.startNextHand() }
                if state.phase == .passing {
                    for seat in 0..<4 { _ = try? state.apply(.pass(seat: seat, cards: SolidBot().choosePass(state: state, seat: seat, rng: &rng))) }
                }
                while state.phase == .playing, let seat = state.turn {
                    _ = try? state.apply(.play(seat: seat, card: SolidBot().choosePlay(state: state, seat: seat, rng: &rng)))
                }
            }
        }
        return SavedGame(seed: 3, tiers: [.solid, .solid, .solid], state: state, rng: SeededRNG(seed: 3),
                         ranked: ranked, handStart: nil)
    }

    @Test func nothingInProgressNoPrompt() {
        #expect(NewGamePrompt.before(.ranked, saved: nil) == nil)
        #expect(NewGamePrompt.before(.ranked, saved: saved(ranked: true, over: true)) == nil)
    }

    @Test func aRankedGameInProgressWarnsAboutTheForfeit() throws {
        let prompt = try #require(NewGamePrompt.before(.practice(.casual), saved: saved(ranked: true)))
        #expect(prompt.forfeitsRanked)
        #expect(prompt.mode == .practice(.casual))
        #expect(prompt.message.contains("last-place finish"))
        #expect(NewGamePrompt.title == "Are you sure you want to start a new game?")
    }

    @Test func aPracticeGameInProgressJustWarns() throws {
        let prompt = try #require(NewGamePrompt.before(.practice(.sharp), saved: saved(ranked: false)))
        #expect(!prompt.forfeitsRanked)
        #expect(prompt.message == "Your practice game in progress will be lost. Your ranked game isn't affected.")
        // Saves from before leagues existed (ranked nil) were practice.
        #expect(NewGamePrompt.before(.ranked, saved: saved(ranked: nil))?.forfeitsRanked == false)
        #expect(NewGamePrompt.before(.ranked, saved: saved(ranked: nil))?.message == "Your game in progress will be lost.")
    }

    /// Ranked and practice games are kept in separate files, so neither replaces the other.
    @Test func rankedAndPracticeGamesAreSavedSeparately() {
        let directory = URL.temporaryDirectory.appending(path: "hearts-tests-\(UUID().uuidString)")
        let ranked = GameStore(directory: directory)
        let practice = GameStore(directory: directory, file: "practice-game.json")
        #expect(ranked.url != practice.url)
        ranked.save(saved(ranked: true))
        practice.save(saved(ranked: false))
        practice.clear()
        #expect(ranked.load()?.ranked == true, "clearing practice leaves the ranked game")
        #expect(GameStore.live(ranked: true).url == GameStore.live.url)
        #expect(GameStore.live(ranked: false).url == GameStore.livePractice.url)
    }

    /// Before the split, a practice game sat in the ranked file; it moves over to Practice.
    @Test func anOldPracticeSaveMovesToThePracticeSlot() {
        let directory = URL.temporaryDirectory.appending(path: "hearts-tests-\(UUID().uuidString)")
        let ranked = GameStore(directory: directory)
        let practice = GameStore(directory: directory, file: "practice-game.json")
        ranked.save(saved(ranked: false))
        GameStore.moveOldPracticeGame(from: ranked, to: practice)
        #expect(ranked.load() == nil)
        #expect(practice.load()?.ranked == false)
        // A ranked game stays put.
        ranked.save(saved(ranked: true))
        GameStore.moveOldPracticeGame(from: ranked, to: practice)
        #expect(ranked.load()?.ranked == true)
    }

    @Test func thePickerSummarizesTheUnfinishedPracticeGame() {
        let summary = PracticeInProgress(saved(ranked: false))
        #expect(summary.tier == .solid)
        #expect(summary.hand == 1)
        #expect(summary.summary == "vs Solid · Hand 1 · you have 0 pts")
    }
}

@MainActor @Suite struct FourColorLabelTests {
    /// Reported: with the four-color deck off, the setting's own "♣ green and ♦ blue" turned black and red.
    @Test func theSettingsDescriptionAlwaysShowsFourColors() {
        let text = suitColored("♣ green and ♦ blue", fourColor: true)
        let club = text.runs.first { String(text[$0.range].characters) == "♣" }
        let diamond = text.runs.first { String(text[$0.range].characters) == "♦" }
        #expect(club?.foregroundColor == Theme.clubGreen)
        #expect(diamond?.foregroundColor == Theme.diamondBlue)
        // Off forces the two-color look; nil follows the setting.
        #expect(Theme.suitColor(.clubs, fourColor: false) == Theme.ink)
        #expect(Theme.suitColor(.diamonds, fourColor: false) == Theme.red)
        #expect(Theme.suitColor(.clubs, fourColor: true) == Theme.clubGreen)
    }
}
