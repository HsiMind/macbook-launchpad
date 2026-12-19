import Foundation
import Testing
@testable import Launchpad

@Test func languageSelectionSurvivesReload() {
    let suite = "Launch.LanguageTests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(LaunchLanguage.load(from: defaults, preferredLanguage: "zh-Hans") == .chinese)
    for language in LaunchLanguage.allCases {
        language.save(to: defaults)
        let reopened = UserDefaults(suiteName: suite)!
        #expect(LaunchLanguage.load(from: reopened) == language)
        #expect(language.text("Layout") == (language == .chinese ? "布局" : "Layout"))
        #expect(language.text("Resolve Four-Finger Pinch Conflict") == (language == .chinese ? "解决四指捏合冲突" : "Resolve Four-Finger Pinch Conflict"))
    }
}
