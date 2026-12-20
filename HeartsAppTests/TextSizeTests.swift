import Foundation
import Testing
import UIKit
import SwiftUI
@testable import Hearts

@MainActor @Suite struct TextSizeTests {
    private func render(_ view: some View) {
        let renderer = ImageRenderer(content: view.frame(width: 393, height: 852))
        #expect(renderer.uiImage != nil)
    }

    @Test func mediumByDefaultLargeWhenThePhoneUsesBigText() {
        #expect(TextSize.initial(systemCategory: .large) == .medium, "the iPhone's normal text size")
        #expect(TextSize.initial(systemCategory: .small) == .medium)
        #expect(TextSize.initial(systemCategory: .extraLarge) == .large)
        #expect(TextSize.initial(systemCategory: .accessibilityMedium) == .large)
        #expect(TextScale(defaults: freshDefaults(), system: .large).size == .medium)
    }

    @Test func theChoiceIsRemembered() {
        let defaults = freshDefaults()
        let scale = TextScale(defaults: defaults, system: .large)
        scale.size = .large
        #expect(TextScale(defaults: defaults, system: .large).size == .large)
        // A saved choice wins over the phone's setting.
        scale.size = .small
        #expect(TextScale(defaults: defaults, system: .accessibilityLarge).size == .small)
    }

    @Test func smallIsTheOriginalSizeAndTheyGrow() {
        #expect(TextSize.small.factor == 1)
        #expect(TextSize.small.factor < TextSize.medium.factor && TextSize.medium.factor < TextSize.large.factor)
        #expect(TextSize.allCases.map(\.label) == ["Small", "Medium", "Large"])
    }

    @Test func theFourColorDeckIsRememberedAndOnByDefault() {
        let defaults = freshDefaults()
        let style = DeckStyle(defaults: defaults)
        #expect(style.fourColor)
        style.fourColor = false
        #expect(!DeckStyle(defaults: defaults).fourColor)
    }

    @Test func settingsRender() {
        render(SettingsView(inGame: true))
        render(SettingsView())
        render(SwitchRow(title: "Haptics", isOn: .constant(true)))
        render(ChoiceRow(title: "Text size", options: TextSize.allCases.map { ($0, $0.label) }, selection: .constant(.medium)))
    }
}
