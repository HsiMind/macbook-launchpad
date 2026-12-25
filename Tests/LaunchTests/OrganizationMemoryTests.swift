import Foundation
import Testing
@testable import Launchpad

private func fixture(_ name: String, bundle: String? = nil) -> AppInfo {
    AppInfo(id: name, name: name, url: URL(fileURLWithPath: "/Fixtures/\(name).app"), bundleID: bundle)
}

@Test func manualPlacementSurvivesRelaunchAndPathChange() {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var memory = OrganizationMemory()
    let work = Folder(id: UUID(), name: "Projects", apps: ["Xcode"])
    let ai = Folder(id: UUID(), name: "AI", apps: ["Gemini", "Claude"])
    let apps = ["Claude": fixture("Claude"), "Slack": fixture("Slack", bundle: "com.example.slack")]
    memory.recordManual(from: [.folder(work), .folder(ai), .app("Slack")],
                          to: [.folder(Folder(id: work.id, name: "Projects", apps: ["Xcode", "Slack"])),
                               .folder(Folder(id: ai.id, name: "AI", apps: ["Gemini"])), .app("Claude")], apps: apps)
    let loaded: OrganizationMemory
    memory.save(to: defaults)
    loaded = .load(from: defaults)
    #expect(loaded == memory)
    let installed = ["Claude": fixture("Claude"), "Chat": fixture("Chat", bundle: "com.example.slack")]
    let current: [LayoutEntry] = [.folder(work), .folder(Folder(id: ai.id, name: "AI", apps: ["Gemini"])),
                                  .app("Claude"), .app("Chat")]
    let result = loaded.organize(current, apps: installed, language: .english)
    #expect(result.first?.folder?.apps == ["Xcode", "Chat"])
    #expect(result.last == .app("Claude"))
    #expect(loaded.plan(current, apps: installed, language: .english) ==
            [Folder(id: work.id, name: "Projects", apps: ["Chat"])])
}

@Test func languageSwitchRespectsManualFolderRename() {
    var memory = OrganizationMemory()
    let folder = Folder(id: UUID(), name: "Social", apps: ["Slack"])
    let chinese = memory.localized([.folder(folder)], language: .chinese)
    #expect(chinese.first?.folder?.name == "社交")
    var changed = folder
    changed.name = "Work chat"
    memory.recordManual(from: chinese, to: [.folder(changed)], apps: [:])
    let localized = memory.localized([.folder(changed)], language: .english)
    #expect(localized == [.folder(changed)])
    let result = memory.organize(localized + [.app("微信")], apps: ["微信": fixture("微信")], language: .english)
    #expect(result.first?.folder?.apps == ["Slack", "微信"])
}

@Test func newInstallsOnlyAndIdempotentOrganize() {
    let memory = OrganizationMemory()
    let apps = Dictionary(uniqueKeysWithValues: ["微信", "Slack", "Xcode", "Terminal", "Safari"].map { ($0, fixture($0)) })
    let entries: [LayoutEntry] = [.app("微信"), .app("Xcode"), .app("Safari"), .app("Slack"), .app("Terminal")]
    let updated = memory.organize(entries, apps: apps, language: .chinese, only: ["Xcode", "Terminal"])
    #expect(updated[1].folder?.name == "开发")
    #expect(updated.count == 4)
    #expect(updated[0] == .app("微信"))
    let done = memory.organize(updated, apps: apps, language: .chinese)
    #expect(done.first?.folder?.name == "社交")
    #expect(done.last == .app("Safari"))
    #expect(memory.organize(done, apps: apps, language: .chinese) == done)
}
