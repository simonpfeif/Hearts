import Testing
@testable import HeartsEngine

/// The coach and shooting the moon: live hints (yours and stopping others'), and the post-hand review.
@Suite("Moon coaching")
struct MoonCoachTests {
    private let names = ["You", "Maya", "Leo", "Kai"]
    /// Fixed sample count and no time limit, so results don't depend on machine speed.
    private let search = SearchBot(minSamples: 80, maxSamples: 80, timeBudget: nil)

    /// Plays like a player going for the moon until it's over, then normally.
    struct MoonGoer: Bot {
        func choosePass(state: GameState, seat: Int, rng: inout SeededRNG) -> [Card] {
            SolidBot().choosePass(state: state, seat: seat, rng: &rng)
        }
        func choosePlay(state: GameState, seat: Int, rng: inout SeededRNG) -> Card {
            Moon.isAlive(for: seat, tricks: state.completedTricks)
                ? MoonPolicy.shoot(state, seat: seat) : Rollout.choose(state, seat: seat)
        }
    }

    private func c(_ text: String) -> [Card] {
        text.split(separator: " ").map { token in
            let suit: Suit = switch token.last! {
            case "c": .clubs
            case "d": .diamonds
            case "s": .spades
            default: .hearts
            }
            return Card(Rank.allCases.first { $0.label == String(token.dropLast()) }!, suit)
        }
    }

    private func trick(_ leader: Int, _ cards: String) -> Trick {
        var t = Trick(leader: leader)
        for (i, card) in c(cards).enumerated() { t.add(Play(seat: (leader + i) % 4, card: card)) }
        return t
    }

    private func deal(_ hands: [String], rules: RuleSet = .standard) -> GameState {
        var state = GameState(rules: rules, seed: 1)
        state.debugSetHands(hands.map(c))
        return state
    }

    /// Plays the hand out; `onDecision` sees every state where seat 0 has a real choice.
    @discardableResult
    private func playOut(_ state: inout GameState, bots: [any Bot], seed: UInt64 = 1,
                         onDecision: (GameState) -> Void = { _ in }) -> HandResult {
        var rng = SeededRNG(seed: seed)
        while state.phase == .playing, let seat = state.turn {
            if seat == 0, state.legalPlays(for: 0).count > 1 { onDecision(state) }
            try! state.apply(.play(seat: seat, card: bots[seat].choosePlay(state: state, seat: seat, rng: &rng)))
        }
        return state.handHistory.last!
    }

    private func hint(_ state: GameState, seed: UInt64 = 3, quick: Bool = false) -> Hint {
        var rng = SeededRNG(seed: seed)
        return Coach.playHint(state: state, seat: 0, names: names, rng: &rng, search: quick ? quickSearch : search)!
    }
    /// For the many-hands property checks.
    private let quickSearch = SearchBot(minSamples: 30, maxSamples: 30, timeBudget: nil)

    // MARK: - The reported hand

    /// You hold the Q♠ with no diamonds, six high hearts but not the A♥. You keep the queen on
    /// tricks 2–4 to go for the moon; Maya's A♥ ends it on trick 10 and you finish with 21 points.
    private let reportedDeal = [
        "2c Ac Kc Qc Jc Qs 3s Kh Qh Jh 10h 9h 8h",
        "3c 4c 5c Ad Kd Qd 2d 3d 2s 4s Ah 2h 3h",
        "6c 7c 8c 9c 4d 5d 6d 7d 5s 6s 7s 4h 5h",
        "10c 8d 9d 10d Jd 8s 9s 10s Js Ks As 6h 7h",
    ]

    @Test func reportedHandReviewExplainsTheFailedMoon() {
        var state = deal(reportedDeal)
        let start = state
        let result = playOut(&state, bots: [MoonGoer(), SolidBot(), SolidBot(), SolidBot()])
        #expect(result.scoreDeltas[0] == 21)
        #expect(result.moonShooter == nil)

        let review = Coach.reviewHand(handStart: start, tricks: state.completedTricks, seat: 0, names: names)
        let moon = try! #require(review.moon)
        #expect(moon.headline == "Your moon shot fell short")
        #expect(moon.points == [
            "On trick 10, Maya won with the A♥ and also took the J♥. That ended the moon shot.",
            "You kept the Q♠ on trick 2 when you could have dumped it on Kai. When the moon fell through, that cost you 13 points.",
            "Moon shots usually need the top hearts, and you didn't have the A♥.",
            "You ended up with 21 points.",
        ])
        // Keeping the queen on tricks 2, 3 and 4 is one lesson, not three. It's pinned to trick 3: on trick 2,
        // still going for the moon, the live coach rated keeping her fine; by trick 3 it didn't.
        #expect(review.insights.count == 1)
        let insight = try! #require(review.insights.first)
        #expect(insight.trickNumber == 3, "\(review.insights)")
        #expect(insight.better == .queenOfSpades)
        #expect(insight.pointsSaved == 13)
        #expect(insight.reason == "You have no diamonds, so dump the Q♠ on Kai! You'd probably have avoided taking the Q♠ (trick 5).")
    }

    @Test func reportedHandHintsWarnAboutTheMoonThenSayItsOver() {
        var state = deal(reportedDeal)
        var hints: [Int: Hint] = [:]
        playOut(&state, bots: [MoonGoer(), SolidBot(), SolidBot(), SolidBot()]) { s in
            hints[s.completedTricks.count + 1] = hint(s)
        }
        // Trick 2: dump the queen; the moon is a long shot without the A♥.
        let early = try! #require(hints[2])
        #expect(early.cards == [.queenOfSpades])
        #expect(early.details.first == "Shooting the moon is very unlikely from here. The A♥ is still out.")
        // Trick 11, right after Maya's A♥: the moon shot is over.
        let after = try! #require(hints[11])
        #expect(after.details.first == "You can't shoot the moon anymore: Maya took the A♥ and J♥ on trick 10. Now keep your points down.")
        // Never "go for the moon" in this hand.
        let toldToShoot = hints.values.contains { $0.reason.contains("go for the moon") || $0.reason.contains("strong enough to shoot") }
        #expect(!toldToShoot)
    }

    // MARK: - Going for the moon

    /// Every top card: the coach should say go for it.
    private let monster = [
        "2c Ac Kc Ad As Ks Qs Ah Kh Qh Jh 10h 9h",
        "3c 4c 5c 6c 2d 3d 4d 5d 2s 3s 2h 3h 4h",
        "7c 8c 9c 10c 6d 7d 8d 9d 4s 5s 6s 5h 6h",
        "Jc Qc 10d Jd Qd Kd 7s 8s 9s 10s Js 7h 8h",
    ]

    @Test(arguments: [RuleSet.MoonStyle.addToOthers, .subtractFromSelf])
    func strongHandIsToldToGoForTheMoon(style: RuleSet.MoonStyle) {
        var state = deal(monster, rules: RuleSet(moonStyle: style))
        var first: (GameState, Hint)?
        playOut(&state, bots: [MoonGoer(), SolidBot(), SolidBot(), SolidBot()]) { s in
            if first == nil { first = (s, hint(s)) }
        }
        let (at, h) = try! #require(first)
        #expect(at.legalPlays(for: 0).contains(h.cards[0]))
        #expect(h.reason.contains("moon"), "\(h.reason)")
        // Reported: "It's very likely to work" and the 26-point explanation added nothing (the app
        // explains the moon on tap), and they buried the useful bullet.
        #expect(!h.details.contains { $0.contains("likely") || $0.contains("26") || $0.contains("chance") }, "\(h.details)")
        #expect(state.handHistory.last!.moonShooter == 0)
    }

    /// Whatever the hand, a "go for the moon" hint must make sense: a legal card; never a point card
    /// thrown away while you have another card; and a reason that matches what the card does.
    @Test func moonHintsAreConsistent() {
        var moonHints = 0
        for seed in UInt64(0)..<24 {
            var state = GameState(seed: seed)
            state.debugSetHands(state.hands)
            playOut(&state, bots: [MoonGoer(), SolidBot(), SolidBot(), SolidBot()], seed: seed) { s in
                let h = hint(s, seed: seed, quick: true)
                guard h.reason.contains("go for the moon") || h.reason.contains("strong enough to shoot") else { return }
                moonHints += 1
                let options = s.legalPlays(for: 0)
                let card = h.cards[0]
                #expect(options.contains(card))
                #expect(Moon.isAlive(for: 0, tricks: s.completedTricks), "moon hint after the moon was over")
                let trick = s.currentTrick!
                if let lead = trick.leadSuit, card.suit != lead, options.contains(where: { !$0.isPenalty }) {
                    #expect(!card.isPenalty, "threw away \(card) while going for the moon")
                    #expect(h.reason.contains("not a point card"))
                }
                if h.reason.contains("Win this trick") {
                    #expect(card.rank > TrickMath.winningCard(trick)!.rank && card.suit == trick.leadSuit)
                }
                if h.reason.contains("Nobody can beat it") { #expect(MoonPolicy.isBoss(card, state: s, seat: 0)) }
            }
        }
        #expect(moonHints >= 3, "expected some moon hints in hands where you go for it")
    }

    /// Playing normally, the coach almost never brings up your own moon.
    @Test func ordinaryHandsRarelyMentionYourMoon() {
        var decisions = 0, mentions = 0
        for seed in UInt64(0)..<16 {
            var state = GameState(seed: seed)
            state.debugSetHands(state.hands)
            playOut(&state, bots: [SolidBot(), SolidBot(), SolidBot(), SolidBot()], seed: seed) { s in
                decisions += 1
                let h = hint(s, seed: seed, quick: true)
                if h.reason.contains("go for the moon") || h.reason.contains("strong enough to shoot") { mentions += 1 }
            }
        }
        #expect(mentions * 20 <= decisions, "\(mentions) moon hints in \(decisions) ordinary decisions")
    }

    /// Reported (screenshot): the Q♠ was already in the trick and you had no spades, so the moon was
    /// over, but the hint said "very unlikely". It should say it's off, and why.
    @Test func moonEndedByTheTrickInPlayIsCalledOff() throws {
        var state = deal([
            "2c 3c 5d Jd Kd Ad 6h 7h 8h 9h Jh Kh Ah",
            "4c 5c 6c Ac 2s 3s 4s 5s 6s 7s 8s 2d 3d",
            "8c 9c 10c Jc 9s 10s Ks 4d 6d 7d 2h 3h 4h",
            "Qc Kc 7c Js Qs As 8d 9d 10d Qd 5h 10h Qh",
        ])
        for (seat, card) in [(0, "2c"), (1, "Ac"), (2, "8c"), (3, "7c"), (1, "5s"), (2, "10s"), (3, "Qs")] {
            try state.apply(.play(seat: seat, card: c(card)[0]))
        }
        #expect(state.turn == 0)
        #expect(Moon.endsThisTrick(state: state, seat: 0) == "you can't win this trick, and the Q♠ is in it")
        #expect(!Moon.isWorthConsidering(state: state, seat: 0))
        let h = hint(state)
        #expect(h.details.first == "You can't shoot the moon anymore: you can't win this trick, and the Q♠ is in it.", "\(h.details)")
        #expect(!h.details.contains { $0.contains("unlikely") || $0.contains("long shot") })
    }

    @Test func aTrickYouCanStillWinDoesNotEndTheMoon() throws {
        var state = deal(monster)
        try state.apply(.play(seat: 0, card: .twoOfClubs))
        // You lead the 2♣; the trick is someone else's turn, so nothing to say for you.
        #expect(Moon.endsThisTrick(state: state, seat: 0) == nil)
    }

    // MARK: - Stopping someone else's moon

    /// Maya goes for the moon (with your reported hand, missing the A♥, which you hold).
    /// Every defensive hint must be true to its words.
    @Test(arguments: [RuleSet.MoonStyle.addToOthers, .subtractFromSelf])
    func defensiveHintsDoWhatTheySay(style: RuleSet.MoonStyle) {
        var defensive = 0
        for seed in UInt64(0)..<6 {
            var state = deal([reportedDeal[1], reportedDeal[0], reportedDeal[2], reportedDeal[3]],
                             rules: RuleSet(moonStyle: style))
            playOut(&state, bots: [SolidBot(), MoonGoer(), SolidBot(), SolidBot()], seed: seed) { s in
                let h = hint(s, seed: seed)
                guard h.reason.contains("may be going for the moon") else { return }
                defensive += 1
                #expect(Moon.threat(state: s, against: 0) == 1)
                let card = h.cards[0]
                let trick = s.currentTrick!
                if h.reason.contains("Take this trick") {
                    let winner = TrickMath.winningCard(trick)!
                    #expect(trick.winner == 1 && card.suit == winner.suit && card.rank > winner.rank)
                    let hasPoints = trick.cards.contains(where: \.isPenalty)
                    #expect(hasPoints)
                    #expect(h.reason.hasSuffix(style == .addToOthers
                        ? "It costs you a few points but saves you 26."
                        : "It costs you a few points, but a moon shot would take 26 off their score."))
                } else if h.reason.contains("Don't throw them a point card") {
                    #expect(!card.isPenalty)
                } else if h.reason.contains("Throw the") {
                    let shooterPlayed = trick.plays.contains { $0.seat == 1 }
                    #expect(card.isPenalty && shooterPlayed && trick.winner != 1)
                } else if h.reason.contains("Lead the") {
                    #expect(card.suit == .hearts && MoonPolicy.isBoss(card, state: s, seat: 0))
                }
            }
        }
        #expect(defensive >= 1, "expected at least one defensive hint")
    }

    // MARK: - Review

    /// Kai throws away the A♥ on your trick and you make it: no moon section (the summary already
    /// celebrates) and no "better" cards, even with the J♦ rule tempting a different card.
    @Test(arguments: [false, true])
    func successfulMoonHasNoNotes(jack: Bool) {
        let hands = [
            "2c Ac Kc Qc Jc Qs 3s Kh Qh Jh 10h 9h 8h",
            "3c 6c 9c 3d 6d 9d Qd 2s 6s 9s Ks 3h 6h",
            "4c 7c 10c 4d 7d 10d Kd 4s 7s 10s As 4h 7h",
            "5c 8c 2d 5d 8d Jd Ad 5s 8s Js 2h 5h Ah",
        ]
        var state = deal(hands, rules: RuleSet(jackOfDiamonds: jack))
        let start = state
        let result = playOut(&state, bots: [MoonGoer(), SolidBot(), SolidBot(), SolidBot()])
        #expect(result.moonShooter == 0)
        let review = Coach.reviewHand(handStart: start, tricks: state.completedTricks, seat: 0, names: names)
        #expect(review.moon == nil)
        #expect(review.insights.isEmpty, "\(review.insights)")
    }

    /// Someone else shot the moon: the review says whether you could have stopped it, and it's right.
    @Test func opponentMoonReviewIsTruthful() {
        var checked = 0
        for seed in UInt64(0)..<8 {
            var state = deal([monster[1], monster[0], monster[2], monster[3]])
            let start = state
            let bots: [any Bot] = [RookieBot(), MoonGoer(), SolidBot(), SolidBot()]
            let result = playOut(&state, bots: bots, seed: seed)
            guard result.moonShooter == 1 else { continue }
            checked += 1
            let review = Coach.reviewHand(handStart: start, tricks: state.completedTricks, seat: 0, names: names)
            let moon = try! #require(review.moon)
            #expect(moon.headline == "Stopping Maya's moon")
            let stoppable = alternative(start: start, tricks: state.completedTricks) { $0.moonShooter == nil }
            if stoppable {
                #expect(moon.points[0].hasPrefix("Playing the "))
                #expect(moon.points[0].contains("could have stopped it. If the others had played the same cards, Maya wouldn't have taken every point."))
            } else {
                #expect(moon.points[0] == "Given how the others played, no single different card of yours would have stopped it.")
            }
        }
        #expect(checked >= 1)
    }

    /// Brute force: does any single different card of yours, with the rest replayed, lead to `outcome`?
    private func alternative(start: GameState, tricks: [Trick], outcome: (HandResult) -> Bool) -> Bool {
        let plans = (0..<4).map { s in tricks.flatMap(\.plays).filter { $0.seat == s }.map(\.card) }
        var used = [0, 0, 0, 0]
        var state = start
        for play in tricks.flatMap(\.plays) {
            if play.seat == 0 {
                for option in state.legalPlays(for: 0) where option != play.card {
                    var sim = state
                    try! sim.apply(.play(seat: 0, card: option))
                    Coach.replay(&sim, plans: (0..<4).map { Array(plans[$0][used[$0]...]) }, discards: Coach.discards(in: tricks))
                    if outcome(sim.handHistory.last!) { return true }
                }
            }
            try! state.apply(.play(seat: play.seat, card: play.card))
            used[play.seat] += 1
        }
        return false
    }

    /// Reported: "a moon shot was within reach… would have let you take every point" spoke in absolutes,
    /// and the row showed "−4 pts" when the real gain is 26 to everyone else. Moon claims are conditional,
    /// a moon play is one lesson said once, and "best way out" never means the moon itself.
    @Test func missedMoonClaimsAreHedgedAndSaidOnce() {
        var seen = 0
        for seed in UInt64(160)..<220 {
            var state = GameState(seed: seed)
            state.debugSetHands(state.hands)
            let start = state
            playOut(&state, bots: [SolidBot(), SolidBot(), SolidBot(), SolidBot()], seed: seed)
            let review = Coach.reviewHand(handStart: start, tricks: state.completedTricks, seat: 0, names: names)
            let lines = review.moon?.points ?? []
            for line in lines + review.insights.map(\.reason) {
                #expect(!line.contains("would have let you"), "\(line)")
                #expect(!line.contains("gotten you there"), "\(line)")
                if line.contains("let you shoot the moon") || line.contains("kept it alive") || line.contains("shot the moon.") {
                    #expect(line.lowercased().contains("if the others had played the same cards"), "\(line)")
                    #expect(!line.contains(":"), "reads as sentences, not a colon tacked on: \(line)")
                    seen += 1
                }
            }
            for insight in review.insights where insight.shootsMoon {
                #expect(insight.reason.hasSuffix("If the others had played the same cards, you'd have shot the moon."))
                #expect(!insight.reason.contains("26"), "no payoff explanation")
                // Said once: the moon section doesn't also name this play.
                #expect(!lines.contains { $0.contains("\(insight.better) on trick \(insight.trickNumber) ") })
            }
            #expect(review.insights.filter(\.shootsMoon).count <= 1, "moon plays are one lesson")
            if let wayOut = lines.first(where: { $0.hasPrefix("Your best way out") }) {
                let moonPlays = review.insights.filter(\.shootsMoon)
                #expect(!moonPlays.contains { wayOut.contains("\($0.better) on trick \($0.trickNumber) ") })
            }
        }
        // Seeds 165 and 168 were lucky replays for hands with no moon in them; only 211 (a real attempt) remains.
        #expect(seen >= 1, "expected a missed-moon note in these deals (seed 211)")
    }

    /// Reported: "playing the 2♠ on trick 2 could have let you shoot the moon" for a hand with no moon
    /// in it. A missed-moon note needs a hand that could shoot (or a real attempt).
    @Test func missedMoonNotesNeedAMoonCapableHand() {
        var notes = 0
        for seed in UInt64(0)..<400 {
            var state = GameState(seed: seed)
            state.debugSetHands(state.hands)
            let start = state
            playOut(&state, bots: [SolidBot(), SolidBot(), SolidBot(), SolidBot()], seed: seed)
            let review = Coach.reviewHand(handStart: start, tricks: state.completedTricks, seat: 0, names: names)
            let mentionsYourMoon = review.moon?.headline == "A moon shot was within reach"
                || review.insights.contains(where: \.shootsMoon)
            if mentionsYourMoon {
                notes += 1
                #expect(Moon.couldShoot(start.hands[0]), "seed \(seed): moon note for \(start.hands[0])")
            }
        }
        _ = notes // every note checked above; aMoonCapableHandStillHearsAboutAMissedMoon covers notes that remain
    }

    /// A hand that can shoot still gets told when the moon was there (found by scanning deals).
    @Test(arguments: [UInt64(1016), 1732])
    func aMoonCapableHandStillHearsAboutAMissedMoon(seed: UInt64) {
        var state = GameState(seed: seed)
        state.debugSetHands(state.hands)
        let start = state
        #expect(Moon.couldShoot(start.hands[0]))
        playOut(&state, bots: [SolidBot(), SolidBot(), SolidBot(), SolidBot()], seed: seed)
        let review = Coach.reviewHand(handStart: start, tricks: state.completedTricks, seat: 0, names: names)
        #expect(review.moon?.headline == "A moon shot was within reach")
        #expect(review.moon?.points.first?.hasSuffix("could have let you shoot the moon, if the others had played the same cards.") == true)
    }

    @Test func moonCapableHands() {
        #expect(Moon.couldShoot(c("Ah Kh Qh 9h 8h 2c 3c 4c 5c 6c 7c 8c 9c")), "A♥ with high hearts and five of them")
        #expect(Moon.couldShoot(c("Kh Qh 9h 8h 7h 6h 2c 3c 4c 5c 6c 7c 8c")), "six hearts, two high")
        #expect(!Moon.couldShoot(c("Ah 9h 8h 2c 3c 4c 5c 6c 7c 8c 9c 2s 3s")), "too few hearts")
        #expect(!Moon.couldShoot(c("2s As Ks 2d 3d 4d 5d 2h 3h 4h 2c 3c 4c")), "low hearts")
    }

    /// Taking 13 of the 14 point cards gets "So close".
    @Test func nearMissIsCalledSoClose() {
        var found = 0
        for seed in UInt64(0)..<40 {
            var state = GameState(seed: seed)
            state.debugSetHands(state.hands)
            let start = state
            let result = playOut(&state, bots: [MoonGoer(), SolidBot(), SolidBot(), SolidBot()], seed: seed)
            guard result.moonShooter == nil, Moon.penaltyTaken(state.completedTricks)[0] == 13 else { continue }
            found += 1
            let review = Coach.reviewHand(handStart: start, tricks: state.completedTricks, seat: 0, names: names)
            #expect(review.moon?.headline == "So close to the moon!")
        }
        #expect(found >= 1, "no near miss in these deals; widen the search")
    }

    /// Each insight's saving is real: replaying the better card gives exactly that many fewer points,
    /// and it's also better against the table.
    @Test(arguments: 0..<UInt64(16))
    func insightsAreVerifiable(seed: UInt64) {
        var state = GameState(seed: seed)
        state.debugSetHands(state.hands)
        let start = state
        let bot: any Bot = seed.isMultiple(of: 2) ? RookieBot() : MoonGoer()
        let actual = playOut(&state, bots: [bot, SolidBot(), SolidBot(), SolidBot()], seed: seed)
        let tricks = state.completedTricks
        let review = Coach.reviewHand(handStart: start, tricks: tricks, seat: 0, names: names)
        let plans = (0..<4).map { s in tricks.flatMap(\.plays).filter { $0.seat == s }.map(\.card) }
        for insight in review.insights {
            // The review keeps the less flattering of its two replay styles; both must beat what happened.
            let results = ReplayStyle.allCases.map { style -> HandResult in
                var sim = start
                var used = [0, 0, 0, 0]
                var done = false
                for (index, t) in tricks.enumerated() where !done {
                    for play in t.plays where !done {
                        if play.seat == 0, index + 1 == insight.trickNumber {
                            #expect(play.card == insight.played)
                            #expect(sim.legalPlays(for: 0).contains(insight.better))
                            try! sim.apply(.play(seat: 0, card: insight.better))
                            Coach.replay(&sim, plans: (0..<4).map { Array(plans[$0][used[$0]...]) },
                                         discards: Coach.discards(in: tricks), style: style)
                            done = true
                        } else {
                            try! sim.apply(.play(seat: play.seat, card: play.card))
                            used[play.seat] += 1
                        }
                    }
                }
                return sim.handHistory.last!
            }
            let better = results.max { Coach.relative($0, 0) < Coach.relative($1, 0) }!
            #expect(actual.scoreDeltas[0] - better.scoreDeltas[0] == insight.pointsSaved)
            #expect(results.allSatisfy { Coach.relative($0, 0) < Coach.relative(actual, 0) })
        }
        // One note per lesson.
        #expect(Set(review.insights.map(\.better)).count == review.insights.count)
    }

    /// A player who never goes for the moon doesn't get told they did.
    @Test func noMoonNotesForOrdinaryPlay() {
        for seed in UInt64(0)..<40 {
            var state = GameState(seed: seed)
            state.debugSetHands(state.hands)
            let start = state
            let result = playOut(&state, bots: [SolidBot(), SolidBot(), SolidBot(), SolidBot()], seed: seed)
            let review = Coach.reviewHand(handStart: start, tricks: state.completedTricks, seat: 0, names: names)
            if let moon = review.moon {
                // Only allowed: someone else shot it, or a real chance you missed.
                let shooter = result.moonShooter
                #expect((shooter != nil && shooter != 0) || moon.headline == "A moon shot was within reach",
                        "seed \(seed): \(moon)")
                if moon.headline == "A moon shot was within reach" {
                    let real = alternative(start: start, tricks: state.completedTricks) { $0.moonShooter == 0 }
                    #expect(real)
                }
            }
        }
    }

    /// Replaying everyone's real cards reproduces the real hand exactly.
    @Test func replayOfTheRealCardsIsTheRealHand() {
        for seed in UInt64(0)..<30 {
            var state = GameState(seed: seed)
            state.debugSetHands(state.hands)
            let start = state
            playOut(&state, bots: [RookieBot(), SolidBot(), CasualBot(), MoonGoer()], seed: seed)
            var sim = start
            let plans = (0..<4).map { s in state.completedTricks.flatMap(\.plays).filter { $0.seat == s }.map(\.card) }
            Coach.replay(&sim, plans: plans, discards: Coach.discards(in: state.completedTricks))
            #expect(sim.completedTricks == state.completedTricks)
            #expect(sim.handHistory.last == state.handHistory.last)
        }
    }

    // MARK: - Moon basics

    @Test func aliveAndStop() {
        let tricks = [
            trick(0, "2c 3c 4c 5c"),        // Kai wins, no points
            trick(3, "6d Ah 7d 8d"),        // You throw the A♥ on Leo's 8♦: Leo takes a point
        ]
        #expect(Moon.penaltyTaken(tricks) == [0, 0, 1, 0])
        #expect(Moon.isAlive(for: 0, tricks: [tricks[0]]))
        #expect(!Moon.isAlive(for: 0, tricks: tricks))
        #expect(Moon.isAlive(for: 2, tricks: tricks))
        let stop = try! #require(Moon.stop(for: 0, tricks: tricks))
        #expect(stop.trickIndex == 1 && stop.winner == 2 && stop.winningCard == Card(.eight, .diamonds))
        #expect(stop.discarders == [0])
        #expect(Coach.describe(stop, tricks: tricks, names: names)
            == "On trick 2, You had no diamonds and threw the A♥ on Leo's trick. That ended the moon shot.")
    }

    @Test func stopListsTheQueenFirstAndNamesTheWinningCard() {
        let tricks = [trick(1, "Ks 3h As Qs")]  // Kai wins with the A♠, taking your Q♠ and Leo's 3♥
        let stop = try! #require(Moon.stop(for: 0, tricks: tricks))
        #expect(stop.penaltyCards == [.queenOfSpades, Card(.three, .hearts)])
        #expect(Coach.describe(stop, tricks: tricks, names: names)
            == "On trick 1, Leo had no spades and threw the 3♥ on Kai's trick. That ended the moon shot.")
        let won = [trick(0, "Kh Ah 2h 3h")]
        #expect(Coach.describe(Moon.stop(for: 0, tricks: won)!, tricks: won, names: names)
            == "On trick 1, Maya won with the A♥ and also took the K♥, 3♥ and 2♥. That ended the moon shot.")
        let single = [trick(0, "2d Ad 3d Qs")]
        #expect(Coach.describe(Moon.stop(for: 0, tricks: single)!, tricks: single, names: names)
            == "On trick 1, Kai had no diamonds and threw the Q♠ on Maya's trick. That ended the moon shot.")
        let one = [trick(0, "2h 3h Ah 4d")]
        #expect(Coach.describe(Moon.stop(for: 0, tricks: one)!, tricks: one, names: names)
            == "On trick 1, Leo won with the A♥ and also took the 3♥ and 2♥. That ended the moon shot.")
    }

    @Test func threatNeedsOneTakerWithEnoughPoints() {
        func state(after tricks: [Trick]) -> GameState {
            // Hands don't matter for the threat; only the finished tricks do.
            var s = GameState(seed: 1)
            s.debugSetHands(s.hands)
            return s.withCompletedTricks(tricks)
        }
        let four = [trick(1, "5h 2h 3h 4h")]                     // Maya takes 4 hearts
        #expect(Moon.threat(state: state(after: four), against: 0) == nil)
        let five = four + [trick(1, "6h 2c 3c 4c")]              // Maya: 5 point cards
        #expect(Moon.threat(state: state(after: five), against: 0) == 1)
        #expect(Moon.threat(state: state(after: five), against: 1) == nil, "you're not a threat to yourself")
        let queenAndThree = [trick(1, "Qs 2h 3h 4h")]            // Q♠ + 3 hearts = 4 cards
        #expect(Moon.threat(state: state(after: queenAndThree), against: 0) == 1)
        let split = five + [trick(2, "7h 5c 6c 7c")]             // Leo takes one: no threat
        #expect(Moon.threat(state: state(after: split), against: 0) == nil)
    }

    @Test func moonishHandsAndMissingHearts() {
        #expect(Moon.looksMoonish(c("Ah Kh 9h 8h 7h 6h 2c 3c 4c 5c 6c 7c 8c")))
        #expect(!Moon.looksMoonish(c("Jh 10h 9h 8h 7h 6h 2c 3c 4c 5c 6c 7c 8c")), "no high hearts")
        #expect(!Moon.looksMoonish(c("Ah Kh Qh 8h 7h 2c 3c 4c 5c 6c 7c 8c 9c")), "only five hearts")
        let state = deal(reportedDeal)
        #expect(Moon.missingTopHearts(state: state, seat: 0) == [Card(.ace, .hearts)])
        #expect(Moon.isWorthConsidering(state: state, seat: 0))
        #expect(!Moon.isWorthConsidering(state: state, seat: 1))
    }

    // MARK: - Playout policies

    @Test func shooterNeverThrowsAwayPointsWhileItHasOtherCards() {
        for seed in UInt64(0)..<20 {
            var state = GameState(seed: seed)
            state.debugSetHands(state.hands)
            var rng = SeededRNG(seed: seed)
            while state.phase == .playing, let seat = state.turn {
                if seat == 0, let lead = state.currentTrick?.leadSuit {
                    let options = state.legalPlays(for: 0)
                    let card = MoonPolicy.shoot(state, seat: 0)
                    if card.suit != lead, options.contains(where: { !$0.isPenalty }) { #expect(!card.isPenalty) }
                }
                try! state.apply(.play(seat: seat, card: SolidBot().choosePlay(state: state, seat: seat, rng: &rng)))
            }
        }
    }

    @Test func defendersNeverFeedTheShooter() {
        for seed in UInt64(0)..<20 {
            var state = GameState(seed: seed)
            state.debugSetHands(state.hands)
            var rng = SeededRNG(seed: seed)
            while state.phase == .playing, let seat = state.turn {
                if seat != 1, let trick = state.currentTrick, let lead = trick.leadSuit, trick.winner == 1 {
                    let options = state.legalPlays(for: seat)
                    let card = MoonPolicy.defend(state, seat: seat, shooter: 1)
                    if card.suit != lead, options.contains(where: { !$0.isPenalty }) { #expect(!card.isPenalty) }
                    if card.suit == lead, trick.cards.contains(where: \.isPenalty),
                       options.contains(where: { $0.rank > TrickMath.winningCard(trick)!.rank }) {
                        #expect(card.rank > TrickMath.winningCard(trick)!.rank, "should take the points from the shooter")
                    }
                }
                try! state.apply(.play(seat: seat, card: SolidBot().choosePlay(state: state, seat: seat, rng: &rng)))
            }
        }
    }

    /// A defender who can't stop this trick keeps the cards that can stop a later one: the lowest card
    /// under the shooter's winner, and the lowest safe card when discarding.
    @Test func defendersKeepTheirStoppers() throws {
        var state = deal([
            "Ah Qh 2h 3c 7c 4d 5d 6d 7d 8d 9d 10d Jd",
            "Kh 7h Jc Qc Kc 2s 3s 4s 5s 6s 7s 8s 9s",
            "Jh 3h Ac 10s Js Qs Ks As 2d 3d Qd Kd Ad",
            "2c 4c 5c 6c 8c 9c 10c 4h 5h 6h 8h 9h 10h",
        ])
        try state.apply(.play(seat: 3, card: c("2c")[0]))
        try state.apply(.play(seat: 0, card: c("3c")[0]))
        try state.apply(.play(seat: 1, card: c("Jc")[0]))
        try state.apply(.play(seat: 2, card: c("Ac")[0]))
        // Leo (2) leads a diamond, Kai throws a heart, and you win it with the J♦ (shooting: one point, all yours).
        try state.apply(.play(seat: 2, card: c("2d")[0]))
        try state.apply(.play(seat: 3, card: c("4h")[0]))
        try state.apply(.play(seat: 0, card: c("Jd")[0]))
        // Maya (1) has no diamonds: on your trick she throws a low spade, not a high club.
        #expect(MoonPolicy.defend(state, seat: 1, shooter: 0) == c("2s")[0])
        try state.apply(.play(seat: 1, card: c("2s")[0]))
        // You lead the A♥: Maya follows with the 7♥ and keeps the K♥, which beats your Q♥ later.
        try state.apply(.play(seat: 0, card: c("Ah")[0]))
        #expect(MoonPolicy.defend(state, seat: 1, shooter: 0) == c("7h")[0])
    }

    @Test func aMonsterHandShootsInPlayouts() {
        let state = deal(monster)
        var shots = 0
        for _ in 0..<20 {
            var sim = state
            Rollout.finishHand(&sim, shooter: 0)
            if sim.handHistory.last!.moonShooter == 0 { shots += 1 }
        }
        #expect(shots >= 18)
    }

    // MARK: - Wording

    /// Every moon text in many hands reads as plain sentences and never mentions how the coach works.
    @Test func moonTextsArePlain() {
        var texts: [String] = []
        for seed in UInt64(0)..<10 {
            for layout in [[0, 1, 2, 3], [1, 0, 2, 3]] {
                var state = deal(layout.map { monster[$0] })
                if seed > 1 { state = GameState(seed: seed); state.debugSetHands(state.hands) }
                let start = state
                let bots: [any Bot] = layout[0] == 0 ? [MoonGoer(), SolidBot(), SolidBot(), SolidBot()]
                                                     : [SolidBot(), MoonGoer(), SolidBot(), SolidBot()]
                playOut(&state, bots: bots, seed: seed) { s in
                    let h = hint(s, seed: seed, quick: true)
                    texts += [h.reason] + h.details
                }
                let review = Coach.reviewHand(handStart: start, tricks: state.completedTricks, seat: 0, names: names)
                texts += review.insights.map(\.reason) + (review.moon.map { [$0.headline] + $0.points } ?? [])
            }
        }
        for text in texts {
            #expect(!text.contains(";"), "\(text)")
            #expect(!text.contains("  "), "\(text)")
            for jargon in ["sample", "playout", "simulat", "rollout", "came out", "played this hand out", " in 10"] {
                #expect(!text.contains(jargon), "\(text)")
            }
        }
        let headlines = ["Stopping ", "A moon shot", "Your moon", "So close"]
        for text in texts where !headlines.contains(where: { text.hasPrefix($0) }) {
            #expect(text.last.map { ".!)".contains($0) } ?? false, "\(text)")
        }
    }
}

extension GameState {
    /// Test hook: pretend these tricks have been played (for checks that read only the history).
    func withCompletedTricks(_ tricks: [Trick]) -> GameState {
        var copy = self
        copy.debugSetCompletedTricks(tricks)
        return copy
    }
}
