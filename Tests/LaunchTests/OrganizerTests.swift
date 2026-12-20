import Foundation
import Testing
@testable import Launchpad

@Test func organizeKeepsOrderAndMergesExisting() {
    let original = Folder(id: UUID(), name: "Work", apps: ["A"])
    let layout: [LayoutEntry] = [.app("B"), .app("C"), .app("D"), .folder(original), .app("E"), .app("F")]
    let proposal = Folder(id: UUID(), name: "Tools", apps: ["D", "F"])
    let merge = Folder(id: UUID(), name: " work ", apps: ["C", "C", "missing", "A"])
    let updated = Organizer.arranged(layout, plan: [proposal, merge], keepExisting: true)
    let work = Folder(id: original.id, name: original.name, apps: ["A", "C"])
    #expect(updated == [.app("B"), .folder(proposal), .folder(work), .app("E")])
}

@Test func regroupKeepsExcludedAppsAndIgnoresEmptyPlan() {
    let old = Folder(id: UUID(), name: "Original", apps: ["A", "B"])
    let layout: [LayoutEntry] = [.folder(old), .app("C")]
    let new = Folder(id: UUID(), name: "New", apps: ["A", "C"])
    #expect(Organizer.arranged(layout, plan: [], keepExisting: false) == layout)
    #expect(Organizer.arranged(layout, plan: [new], keepExisting: false) == [.folder(new), .app("B")])
}

@Test func bilingualCategorySuggestions() {
    func app(_ name: String, _ bundle: String? = nil) -> AppInfo {
        AppInfo(id: name, name: name, url: URL(fileURLWithPath: "/fixtures/\(name).app"), bundleID: bundle)
    }
    let apps = [app("微信"), app("Slack"), app("豆包"), app("ChatGPT"), app("预览"),
                app("Sample", "com.google.Chrome.app.abc"), app("Safari")]
    let groups = Organizer.plan(for: apps)
    #expect(groups.map(\.name) == ["AI", "Social"])
    #expect(Set(groups.flatMap(\.apps)) == ["微信", "Slack", "豆包", "ChatGPT"])
}
