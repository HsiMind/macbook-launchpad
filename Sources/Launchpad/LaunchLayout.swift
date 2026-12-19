import Foundation

enum LaunchLayout {
    static func visibleApps(_ candidates: [AppInfo], hidden: Set<String>) -> [AppInfo] {
        let me = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        let excluded = ["com.hsimind.launch", "com.shivvyas.launchpad"]
        var paths = Set<String>()
        var bundles = Set<String>()
        return candidates.filter { app in
            guard app.id != me, !hidden.contains(app.id), paths.insert(app.id).inserted else { return false }
            guard let bundle = app.bundleID?.lowercased(), !bundle.isEmpty else { return true }
            return !excluded.contains(bundle) && bundles.insert(bundle).inserted
        }
    }

    static func reconcile(_ entries: [LayoutEntry], with scanned: [AppInfo]) -> [LayoutEntry] {
        var remaining = Set(scanned.map(\.id))
        var result: [LayoutEntry] = []
        for entry in entries {
            switch entry {
            case .app(let path):
                if remaining.remove(path) != nil { result.append(entry) }
            case .folder(var folder):
                folder.apps = folder.apps.filter { remaining.remove($0) != nil }
                if !folder.apps.isEmpty { result.append(.folder(folder)) }
            }
        }
        let newApps = scanned.filter { remaining.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return result + newApps.map { .app($0.id) }
    }

    /// Read the original only. Publish the new layout atomically after a successful backup.
    static func importLayout(from source: URL, to destination: URL, current: [LayoutEntry],
                             apps: [AppInfo]) throws -> [LayoutEntry] {
        let saved = try JSONDecoder().decode([LayoutEntry].self, from: Data(contentsOf: source))
        let ids = saved.compactMap(\.folder).map(\.id)
        guard Set(ids).count == ids.count else { throw CocoaError(.fileReadCorruptFile) }
        let result = reconcile(saved, with: apps)
        let backup = destination.deletingLastPathComponent().appendingPathComponent("layout-before-import.json")
        try JSONEncoder().encode(current).write(to: backup, options: .atomic)
        try JSONEncoder().encode(result).write(to: destination, options: .atomic)
        return result
    }
}
