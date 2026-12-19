import Foundation
import Testing
@testable import Launchpad

private func app(_ path: String, _ bundle: String? = nil) -> AppInfo {
    AppInfo(id: path, name: path, url: URL(fileURLWithPath: path), bundleID: bundle)
}

@Test func excludesLaunchersAndDuplicates() {
    let apps = [app("self", "com.hsimind.Launch"), app("old", "com.shivvyas.Launchpad"),
                app("hidden", "dev.example"), app("A", "dev.example"), app("B", "DEV.EXAMPLE"),
                app("C"), app("C"), app("D")]
    #expect(LaunchLayout.visibleApps(apps, hidden: ["hidden"]).map(\.id) == ["A", "C", "D"])
}

@Test func preservesOrderAndFolders() {
    var folder = Folder(id: UUID(), name: "Work", apps: ["B", "missing", "A", "B"])
    let layout: [LayoutEntry] = [.folder(folder), .app("B"), .app("missing")]
    folder.apps = ["B", "A"]
    let result = LaunchLayout.reconcile(layout, with: ["A", "B", "D", "C"].map { app($0) })
    #expect(result == [.folder(folder), .app("C"), .app("D")])
}

@Test func importBacksUpAndNeverWritesOriginal() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let source = dir.appendingPathComponent("old.json")
    let destination = dir.appendingPathComponent("layout.json")
    let backup = dir.appendingPathComponent("layout-before-import.json")
    let prior: [LayoutEntry] = [.app("A"), .app("B")]
    let imported = Array(prior.reversed())
    let data = try JSONEncoder().encode(imported)
    try data.write(to: source)
    func run() throws -> [LayoutEntry] {
        try LaunchLayout.importLayout(from: source, to: destination, current: prior, apps: [app("A"), app("B")])
    }
    let result = try run()
    #expect(result == imported)
    #expect(try Data(contentsOf: source) == data)
    #expect(try JSONDecoder().decode([LayoutEntry].self, from: Data(contentsOf: backup)) == prior)
    try Data("invalid".utf8).write(to: source)
    #expect(throws: DecodingError.self) { try run() }
    #expect(try JSONDecoder().decode([LayoutEntry].self, from: Data(contentsOf: destination)) == imported)
}
