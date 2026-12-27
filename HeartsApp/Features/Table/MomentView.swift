import SwiftUI
import HeartsEngine

/// Full-screen celebrations for the big moments: the Q♠, hearts breaking, a moon shot, and the game ending.
/// Purely visual: taps pass through.
struct MomentView: View {
    let moment: GameController.Moment
    let players: [PlayerInfo]
    var rules: RuleSet = .standard

    var body: some View {
        Group {
            switch moment.kind {
            case let .queen(seat, breaksHearts):
                QueenMoment(subtitle: subtitle(for: seat, verb: "played her")
                            + (breaksHearts ? " · hearts can be led now" : ""))
            case let .heartsBroken(seat):
                HeartsBrokenMoment(subtitle: subtitle(for: seat, verb: "played the first heart"))
            case let .moon(shooter):
                MoonMoment(title: Self.moonTitle(shooter, players: players),
                           subtitle: Self.moonSubtitle(shooter, players: players, rules: rules))
            case .polishMoon:
                PolishMoonMoment()
            case let .gameOver(winners):
                GameOverMoment(youWon: winners.contains(GameController.you),
                               subtitle: Self.winnerText(winners, players: players))
            }
        }
        .id(moment.id) // a new moment restarts its animation
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("table.moment")
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func subtitle(for seat: Int, verb: String) -> String {
        "\(players[seat].name) \(verb)"
    }

    /// "You shot the moon!" / "Leo shot the moon!"
    static func moonTitle(_ shooter: Int, players: [PlayerInfo]) -> String {
        shooter == GameController.you ? "You shot the moon!" : "\(players[shooter].name) shot the moon!"
    }

    /// What the moon does to the scores, under the table's rule.
    static func moonSubtitle(_ shooter: Int, players: [PlayerInfo], rules: RuleSet) -> String {
        let you = shooter == GameController.you
        switch rules.moonStyle {
        case .addToOthers: return you ? "+26 points to everyone else" : "+26 points to everyone else, you included"
        case .subtractFromSelf: return you ? "26 points off your score" : "26 points off \(players[shooter].name)'s score"
        }
    }

    /// "You win!", "Leo wins", "You and Leo share the win", "Leo and Kai share the win".
    static func winnerText(_ winners: [Int], players: [PlayerInfo]) -> String {
        let ordered = winners.sorted()
        if ordered == [GameController.you] { return "You win!" }
        let names = ordered.map { players[$0].name }
        if names.count == 1 { return "\(names[0]) wins" }
        let list = names.dropLast().joined(separator: ", ") + " and " + names.last!
        return "\(list) share the win"
    }
}

// MARK: - Game over

/// The end of the game: a trophy (or a fanned hand of cards, when someone else won) lands in a
/// burst of stars and confetti hearts.
private struct GameOverMoment: View {
    let youWon: Bool
    let subtitle: String
    @State private var popped = false
    @State private var burst = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            RadialGradient(colors: [Theme.ink.opacity(0.75), .black.opacity(0.25)],
                           center: .center, startRadius: 40, endRadius: 460)
                .ignoresSafeArea()

            if !reduceMotion {
                Circle()
                    .stroke(Theme.gold, lineWidth: 8)
                    .frame(width: 160, height: 160)
                    .scaleEffect(burst ? 3.4 : 0.5)
                    .opacity(burst ? 0 : 0.9)
                Shards(symbol: "star.fill", color: Theme.gold, count: 16, distance: 210, burst: burst)
                Shards(symbol: "heart.fill", color: Theme.red, count: 10, distance: 150, burst: burst)
            }

            VStack(spacing: 18) {
                Group {
                    if youWon {
                        Text("🏆").font(.system(size: 110))
                    } else {
                        HStack(spacing: -26) {
                            CardView(card: Card(.ace, .hearts), width: 74).rotationEffect(.degrees(-14))
                            CardView(card: .queenOfSpades, width: 74).offset(y: -10)
                            CardView(card: Card(.king, .hearts), width: 74).rotationEffect(.degrees(14))
                        }
                    }
                }
                .shadow(color: Theme.gold.opacity(popped ? 0.8 : 0), radius: 24)
                .keyframeAnimator(initialValue: Pose(), trigger: popped) { view, pose in
                    view
                        .scaleEffect(pose.scale)
                        .rotationEffect(.degrees(pose.angle * 0.5))
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        CubicKeyframe(0.2, duration: 0.01)
                        SpringKeyframe(1.2, duration: 0.3, spring: .snappy)
                        SpringKeyframe(1.0, duration: 0.4, spring: .bouncy)
                    }
                    KeyframeTrack(\.angle) {
                        CubicKeyframe(-24, duration: 0.01)
                        CubicKeyframe(9, duration: 0.25)
                        CubicKeyframe(-4, duration: 0.18)
                        CubicKeyframe(0, duration: 0.2)
                    }
                }
                MomentTitle(title: "Game over!", subtitle: subtitle, shown: popped)
            }
        }
        .onAppear {
            popped = true
            withAnimation(.easeOut(duration: 1.1)) { burst = true }
        }
    }
}

// MARK: - Queen of Spades

private struct QueenMoment: View {
    let subtitle: String
    @State private var burst = false
    @State private var popped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            RadialGradient(colors: [.black.opacity(0.6), .black.opacity(0.15)],
                           center: .center, startRadius: 40, endRadius: 420)
                .ignoresSafeArea()

            if !reduceMotion {
                Circle()
                    .stroke(Theme.red, lineWidth: 8)
                    .frame(width: 150, height: 150)
                    .scaleEffect(burst ? 3.2 : 0.5)
                    .opacity(burst ? 0 : 0.9)
                Shards(symbol: "suit.spade.fill", color: .white, count: 14, distance: 190, burst: burst)
            }

            VStack(spacing: 18) {
                CardView(card: .queenOfSpades, width: 124)
                    .shadow(color: Theme.red.opacity(0.9), radius: popped ? 26 : 0)
                    .keyframeAnimator(initialValue: Pose(), trigger: popped) { view, pose in
                        view
                            .scaleEffect(pose.scale)
                            .rotationEffect(.degrees(pose.angle))
                    } keyframes: { _ in
                        KeyframeTrack(\.scale) {
                            CubicKeyframe(0.2, duration: 0.01)
                            SpringKeyframe(1.25, duration: 0.25, spring: .snappy)
                            SpringKeyframe(1.0, duration: 0.35, spring: .bouncy)
                        }
                        KeyframeTrack(\.angle) {
                            CubicKeyframe(-24, duration: 0.01)
                            CubicKeyframe(9, duration: 0.22)
                            CubicKeyframe(-5, duration: 0.16)
                            CubicKeyframe(0, duration: 0.2)
                        }
                    }
                MomentTitle(title: "Queen of Spades!", subtitle: subtitle, shown: popped)
            }
        }
        .onAppear {
            popped = true
            withAnimation(.easeOut(duration: 0.9)) { burst = true }
        }
    }
}

// MARK: - Shooting the moon

/// The grandest moment: night falls over the table, stars come out, and the moon rises in a glow,
/// with bursts of stars and hearts. Longer than the others (`GameController.moonDuration`).
private struct MoonMoment: View {
    let title: String
    let subtitle: String
    @State private var night = false
    @State private var risen = false
    /// The bursts appear only when they go off (not waiting, still, in the middle as the moon rises).
    @State private var armed = false
    @State private var burst = false
    @State private var secondBurst = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Fixed sky positions (fractions of the screen), so the stars don't jump between redraws.
    private static let stars: [(x: Double, y: Double, size: Double)] = (0..<26).map { i in
        let a = Double((i * 7919) % 1000) / 1000, b = Double((i * 104_729) % 1000) / 1000
        return (a, b * 0.9, i.isMultiple(of: 4) ? 14 : 8)
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.04, blue: 0.2), Color(red: 0.13, green: 0.1, blue: 0.36),
                                    .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .opacity(night ? 0.92 : 0)

            GeometryReader { geo in
                ForEach(Self.stars.indices, id: \.self) { i in
                    let star = Self.stars[i]
                    Image(systemName: "sparkle")
                        .font(.system(size: star.size))
                        .foregroundStyle(.white)
                        .position(x: star.x * geo.size.width, y: star.y * geo.size.height)
                        .opacity(night ? 1 : 0)
                        .phaseAnimator([0.35, 1.0]) { view, glow in
                            view.opacity(reduceMotion ? 0.8 : glow)
                        } animation: { _ in .easeInOut(duration: 0.4 + Double(i % 5) * 0.15) }
                        .animation(.easeIn(duration: 0.5).delay(Double(i % 6) * 0.06), value: night)
                }
            }
            .ignoresSafeArea()

            if armed {
                ring(burst, size: 190)
                ring(secondBurst, size: 150)
                Shards(symbol: "star.fill", color: Theme.gold, count: 18, distance: 230, burst: burst)
                Shards(symbol: "heart.fill", color: Theme.red, count: 12, distance: 170, burst: secondBurst)
            }

            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [Theme.gold.opacity(0.55), .clear], center: .center,
                                             startRadius: 30, endRadius: 140))
                        .frame(width: 280, height: 280)
                        .scaleEffect(risen ? 1 : 0.4)
                    Image(systemName: "moon.stars.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 150, height: 150)
                        .foregroundStyle(LinearGradient(colors: [.white, Theme.gold], startPoint: .topLeading,
                                                        endPoint: .bottomTrailing))
                        .shadow(color: Theme.gold.opacity(0.9), radius: risen ? 30 : 0)
                        .rotationEffect(.degrees(risen ? 0 : -30))
                }
                .offset(y: risen || reduceMotion ? 0 : 420)
                MomentTitle(title: title, subtitle: subtitle, shown: risen)
            }
        }
        .task {
            withAnimation(.easeOut(duration: 0.45)) { night = true }
            try? await Task.sleep(for: .seconds(0.25))
            withAnimation(.spring(response: 0.75, dampingFraction: 0.72)) { risen = true }
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(0.55))
            armed = true
            try? await Task.sleep(for: .seconds(0.02))
            withAnimation(.easeOut(duration: 1.2)) { burst = true }
            try? await Task.sleep(for: .seconds(0.5))
            withAnimation(.easeOut(duration: 1.1)) { secondBurst = true }
        }
    }

    private func ring(_ on: Bool, size: CGFloat) -> some View {
        Circle()
            .stroke(Theme.gold, lineWidth: 7)
            .frame(width: size, height: size)
            .scaleEffect(on ? 3.6 : 0.5)
            .opacity(on ? 0 : 0.9)
    }
}

/// You took 25 of the 26 points: the moon pops up, wobbles, and the one heart it needed falls away.
/// The size of the hearts-broken moment, not the moon's grand one.
private struct PolishMoonMoment: View {
    @State private var popped = false
    @State private var wobble = false
    @State private var dropped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.12, green: 0.08, blue: 0.3).opacity(0.75), .black.opacity(0.15)],
                           center: .center, startRadius: 40, endRadius: 420)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                ZStack {
                    Image(systemName: "moon.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 112, height: 112)
                        .foregroundStyle(LinearGradient(colors: [.white, Theme.gold], startPoint: .topLeading,
                                                        endPoint: .bottomTrailing))
                        .shadow(color: Theme.gold.opacity(0.6), radius: 18)
                        .rotationEffect(.degrees(wobble ? 10 : -10))
                    Image(systemName: "heart.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Theme.red)
                        .offset(x: 52, y: dropped ? 150 : -30)
                        .rotationEffect(.degrees(dropped ? 40 : 0))
                        .opacity(dropped ? 0 : 1)
                }
                .frame(width: 150, height: 140)
                .scaleEffect(popped ? 1 : 0.2)
                MomentTitle(title: "Polish Moon!", subtitle: "You took 25 of the 26 points, one heart short", shown: popped)
            }
        }
        .task {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { popped = true }
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(0.3))
            withAnimation(.easeInOut(duration: 0.12).repeatCount(4, autoreverses: true)) { wobble = true }
            try? await Task.sleep(for: .seconds(0.35))
            withAnimation(.easeIn(duration: 0.6)) { dropped = true }
        }
    }
}

// MARK: - Hearts broken

private struct HeartsBrokenMoment: View {
    let subtitle: String
    @State private var popped = false
    @State private var cracked = false
    @State private var split = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.25, green: 0, blue: 0.05).opacity(0.7), .black.opacity(0.15)],
                           center: .center, startRadius: 40, endRadius: 420)
                .ignoresSafeArea()

            if !reduceMotion {
                Shards(symbol: "heart.fill", color: Theme.red, count: 12, distance: 170, burst: split)
            }

            VStack(spacing: 18) {
                ZStack {
                    half(left: true)
                    half(left: false)
                    CrackLine()
                        .trim(from: 0, to: cracked ? 1 : 0)
                        .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        .opacity(split ? 0 : 1)
                }
                .frame(width: 130, height: 120)
                .scaleEffect(popped ? 1 : 0.2)
                MomentTitle(title: "Hearts are broken!", subtitle: subtitle, shown: popped)
            }
        }
        .task {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { popped = true }
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(0.35))
            withAnimation(.easeIn(duration: 0.18)) { cracked = true }
            try? await Task.sleep(for: .seconds(0.2))
            withAnimation(.spring(response: 0.5, dampingFraction: 0.65)) { split = true }
        }
    }

    private func half(left: Bool) -> some View {
        Image(systemName: "heart.fill")
            .resizable()
            .scaledToFit()
            .foregroundStyle(Theme.red.gradient)
            .mask(CrackHalf(left: left))
            .offset(x: split ? (left ? -28 : 28) : 0, y: split ? 18 : 0)
            .rotationEffect(.degrees(split ? (left ? -16 : 16) : 0))
            .shadow(color: Theme.red.opacity(0.7), radius: 18)
    }
}

/// The jagged crack down a heart, as fractions of its frame.
private let crackPoints: [CGPoint] = [
    CGPoint(x: 0.52, y: 0.0), CGPoint(x: 0.42, y: 0.24), CGPoint(x: 0.58, y: 0.44),
    CGPoint(x: 0.44, y: 0.64), CGPoint(x: 0.56, y: 0.82), CGPoint(x: 0.5, y: 1.0),
]

private struct CrackLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines(crackPoints.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) })
        }
    }
}

/// One side of the crack.
private struct CrackHalf: Shape {
    let left: Bool

    func path(in rect: CGRect) -> Path {
        let crack = crackPoints.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }
        let edge = left ? rect.minX : rect.maxX
        return Path { path in
            path.move(to: CGPoint(x: edge, y: rect.minY))
            path.addLines([CGPoint(x: edge, y: rect.minY)] + crack + [CGPoint(x: edge, y: rect.maxY)])
            path.closeSubpath()
        }
    }
}

// MARK: - Shared pieces

private struct Pose {
    var scale = 0.2
    var angle = -24.0
}

/// Little symbols flying outward from the center.
private struct Shards: View {
    let symbol: String
    let color: Color
    let count: Int
    let distance: CGFloat
    let burst: Bool

    var body: some View {
        ForEach(0..<count, id: \.self) { i in
            let angle = Double(i) / Double(count) * 2 * .pi + 0.3
            let reach = distance * (i.isMultiple(of: 2) ? 1 : 0.7)
            Image(systemName: symbol)
                .font(.system(size: i.isMultiple(of: 3) ? 24 : 16, weight: .bold))
                .foregroundStyle(color)
                .rotationEffect(.degrees(burst ? Double(i) * 40 : 0))
                .offset(x: burst ? cos(angle) * reach : 0, y: burst ? sin(angle) * reach : 0)
                .scaleEffect(burst ? 0.5 : 1.1)
                .opacity(burst ? 0 : 1)
        }
    }
}

private struct MomentTitle: View {
    let title: String
    let subtitle: String
    let shown: Bool

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.rounded(34, .heavy))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
            Text(subtitle)
                .font(.rounded(16, .semibold))
                .foregroundStyle(.white.opacity(0.85))
        }
        .multilineTextAlignment(.center)
        .scaleEffect(shown ? 1 : 0.7)
        .opacity(shown ? 1 : 0)
        .animation(.spring(response: 0.4, dampingFraction: 0.7).delay(0.15), value: shown)
    }
}

/// Shakes its content when `trigger` changes (the Q♠ landing).
struct TableShake: ViewModifier {
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, x in
                view.offset(x: x)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(14, duration: 0.06)
                    CubicKeyframe(-12, duration: 0.07)
                    CubicKeyframe(9, duration: 0.07)
                    CubicKeyframe(-5, duration: 0.07)
                    CubicKeyframe(2, duration: 0.06)
                    CubicKeyframe(0, duration: 0.06)
                }
            }
        }
    }
}
