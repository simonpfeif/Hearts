import SwiftUI
import HeartsEngine

/// Settings in the game's own style: the green table, white rounded cards, the rounded font,
/// chips for choices and pill switches (not the standard iOS settings list).
struct SettingsView: View {
    @AppStorage("rules.jackOfDiamonds") private var jackOfDiamonds = false
    @AppStorage("rules.endScore") private var endScore = 100
    @AppStorage("rules.moonSubtracts") private var moonSubtracts = false
    @AppStorage("rules.queenBreaksHearts") private var queenBreaksHearts = true
    @AppStorage("cpu.speed") private var cpuSpeed = 1.0
    @AppStorage("play.autoForced.v2") private var autoPlayForced = false
    @AppStorage("haptics") private var haptics = true
    @AppStorage("coach.enabled") private var coach = true
    @AppStorage("play.greyOut") private var greyOut = true
    @Environment(\.dismiss) private var dismiss
    private let textScale = TextScale.shared
    private let deckStyle = DeckStyle.shared
    /// Opened from the table: rule changes wait for the next game, so say so.
    private let ads = Ads.shared
    var inGame = false
    /// Your level, which decides the looks you can pick.
    var level: Int = ProgressStore.live.load().level
    @AppStorage(Haptics.everyCardKey) private var buzzEveryCard = false

    var body: some View {
        ZStack {
            Theme.tableBackground
            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(spacing: 16) {
                        SettingsCard("Display") {
                            ChoiceRow(title: "Text size", options: TextSize.allCases.map { ($0, $0.label) },
                                      selection: Binding(get: { textScale.size }, set: { textScale.size = $0 }))
                                .accessibilityIdentifier("settings.textSize")
                            // The description always shows green ♣ and blue ♦: it says what turning it on does.
                            SwitchRow(title: "Four-color deck", subtitle: "♣ green and ♦ blue, so suits are easy to tell apart",
                                      subtitleAlwaysFourColor: true,
                                      isOn: Binding(get: { deckStyle.fourColor }, set: { deckStyle.fourColor = $0 }))
                        }
                        SettingsCard("Look", footer: "Level up to unlock more. Every ranked game earns XP.") {
                            LookPicker(kind: .cardBack, level: level)
                            LookPicker(kind: .table, level: level)
                            LookPicker(kind: .avatar, level: level)
                        }
                        SettingsCard("Gameplay") {
                            ChoiceRow(title: "CPU speed", options: [(0.7, "Relaxed"), (1.0, "Normal"), (1.8, "Fast")],
                                      selection: $cpuSpeed)
                            SwitchRow(title: "Grey out unplayable cards", isOn: $greyOut)
                                .accessibilityIdentifier("settings.greyOut")
                            SwitchRow(title: "Auto-play forced moves", subtitle: "Plays your only legal card for you",
                                      isOn: $autoPlayForced)
                            SwitchRow(title: "Haptics", subtitle: "A buzz for the Q♠, broken hearts and the moon",
                                      isOn: $haptics)
                            SwitchRow(title: "Buzz on every card", subtitle: "Also a light tap each time you play or pick a card",
                                      isOn: $buzzEveryCard)
                                .disabled(!haptics)
                                .opacity(haptics ? 1 : 0.45)
                                .accessibilityIdentifier("settings.buzzEveryCard")
                        }
                        SettingsCard("Coach", footer: "Hints during play and a short review after each hand. You can also switch it with the cap at the table.") {
                            SwitchRow(title: "Coach", isOn: $coach)
                                .accessibilityIdentifier("settings.coach")
                        }
                        SettingsCard("Practice rules", footer: (inGame ? "Rule changes apply from your next game. " : "")
                                     + "Ranked games always use standard rules: game to 100, no J♦, Q♠ breaks hearts, moon gives +26 to others.") {
                            ChoiceRow(title: "Game ends at", options: [(50, "50"), (100, "100")], selection: $endScore)
                            SwitchRow(title: "Jack of Diamonds −10", isOn: $jackOfDiamonds)
                            SwitchRow(title: "Q♠ breaks hearts", isOn: $queenBreaksHearts)
                            ChoiceRow(title: "Shooting the moon", options: [(false, "+26 to others"), (true, "−26 to you")],
                                      selection: $moonSubtracts)
                        }
                        // Required where ad consent is (EU/UK): a way to change it later.
                        if ads.needsPrivacyOptions {
                            SettingsCard("Ads") {
                                Button { ads.presentPrivacyOptions() } label: {
                                    HStack {
                                        Text("Ad privacy choices")
                                            .font(.rounded(16, .semibold))
                                            .foregroundStyle(Theme.ink)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(Theme.ink.opacity(0.35))
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("settings.adPrivacy")
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 32)
                }
                .scrollBounceBehavior(.basedOnSize)
                // Menu screens only: no banner when Settings is opened from the table.
                if !inGame { AdBanner(ads: ads) }
            }
        }
    }

    private var header: some View {
        HStack {
            Text("Settings")
                .font(.rounded(30, .heavy))
                .foregroundStyle(.white)
            Spacer()
            Button("Done") { dismiss() }
                .font(.rounded(16, .bold))
                .foregroundStyle(Theme.red)
                .padding(.horizontal, 18).padding(.vertical, 9)
                .background(.white, in: Capsule())
                .accessibilityIdentifier("settings.done")
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 12)
    }
}

/// A row of looks of one kind: tap an unlocked one to use it; locked ones show the level that unlocks them.
struct LookPicker: View {
    let kind: RewardKind
    let level: Int
    private let appearance = Appearance.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kind.displayName)
                .font(.rounded(16, .semibold))
                .foregroundStyle(Theme.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Rewards.of(kind)) { reward in
                        swatch(reward)
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
            }
        }
    }

    private func swatch(_ reward: Reward) -> some View {
        let unlocked = reward.isUnlocked(atLevel: level)
        let chosen = appearance.isSelected(reward)
        return Button { withAnimation(Theme.snappy) { appearance.select(reward, level: level) } } label: {
            VStack(spacing: 4) {
                RewardPreview(reward: reward, size: 52, plain: !unlocked)
                    .saturation(unlocked ? 1 : 0.1)
                    .opacity(unlocked ? 1 : 0.5)
                    .overlay {
                        if !unlocked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .shadow(radius: 2)
                        }
                    }
                    .padding(4)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(chosen ? Theme.red : .clear, lineWidth: 3)
                    }
                Text(unlocked ? reward.name : "Lv \(reward.level)")
                    .font(.rounded(11, .bold))
                    .foregroundStyle(chosen ? Theme.red : Theme.ink.opacity(unlocked ? 0.7 : 0.45))
                    .lineLimit(1)
            }
            .frame(width: 66)
        }
        .buttonStyle(.plain)
        .disabled(!unlocked)
        .accessibilityLabel("\(reward.name) \(kind.displayName.lowercased())")
        .accessibilityValue(!unlocked ? "Locked, level \(reward.level)" : chosen ? "In use" : "Unlocked")
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("look.\(reward.id)")
    }
}

/// A white rounded card holding a group of settings, with a small title above and an optional note below.
struct SettingsCard<Content: View>: View {
    let title: String
    var footer: String?
    @ViewBuilder var content: Content

    init(_ title: String, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.rounded(12, .heavy))
                .tracking(0.8)
                .foregroundStyle(.white.opacity(0.75))
                .padding(.leading, 6)
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            if let footer {
                Text(suitColored(footer))
                    .font(.rounded(12, .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A title with a pill switch in the game's red.
struct SwitchRow: View {
    let title: String
    var subtitle: String?
    /// Draw suit symbols in the subtitle in four colors whatever the deck setting.
    var subtitleAlwaysFourColor = false
    @Binding var isOn: Bool

    var body: some View {
        Button { withAnimation(Theme.snappy) { isOn.toggle() } } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(suitColored(title))
                        .font(.rounded(16, .semibold))
                        .foregroundStyle(Theme.ink)
                    if let subtitle {
                        Text(suitColored(subtitle, fourColor: subtitleAlwaysFourColor ? true : nil))
                            .font(.rounded(12, .medium))
                            .foregroundStyle(Theme.ink.opacity(0.55))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                PillSwitch(isOn: isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

struct PillSwitch: View {
    let isOn: Bool

    var body: some View {
        Capsule()
            .fill(isOn ? Theme.red : Theme.ink.opacity(0.15))
            .frame(width: 52, height: 32)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                    .padding(3)
            }
    }
}

/// A title with a row of chips; the chosen one is filled.
struct ChoiceRow<Value: Hashable>: View {
    let title: String
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.rounded(16, .semibold))
                .foregroundStyle(Theme.ink)
            HStack(spacing: 8) {
                ForEach(options, id: \.0) { value, label in
                    let chosen = value == selection
                    Button { withAnimation(Theme.snappy) { selection = value } } label: {
                        Text(label)
                            .font(.rounded(14, .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(chosen ? .white : Theme.ink.opacity(0.75))
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity)
                            .background(chosen ? Theme.red : Theme.ink.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? [.isSelected] : [])
                    .accessibilityIdentifier("\(title).\(label)")
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}
