import Foundation

/// Preferences are independent of paths when an app supplies a bundle ID.
/// An explicit choice to stay on the grid differs from having no preference.
struct OrganizationMemory: Codable, Equatable {
    private enum Placement: Codable, Equatable {
        case grid
        case folder(UUID)
    }

    private static let key = "organizationMemory.v1"
    private static let categories = [
        "AI", "Developer", "Creative", "Social", "Productivity", "Media", "Browsers",
        "Games", "Utilities", "Finance", "Learning", "Lifestyle"
    ]
    private static let names: [String: String] = {
        var result = [String: String]()
        for category in categories {
            for language in LaunchLanguage.allCases { result[language.text(category)] = category }
        }
        return result
    }()

    private var placements: [String: Placement] = [:]
    private var categoryByFolder: [UUID: String] = [:]
    private var customNames: Set<UUID> = []

    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return saved
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    private static func identity(_ app: AppInfo) -> String {
        if let bundle = app.bundleID, !bundle.isEmpty { return "bundle:" + bundle.lowercased() }
        return "path:" + app.id
    }

    /// Record only transitions between containers, never ordering within them.
    mutating func recordManual(from before: [LayoutEntry], to after: [LayoutEntry], apps: [String: AppInfo]) {
        register(before)
        var previous: [String: Placement] = [:]
        var names: [UUID: String] = [:]
        for entry in before {
            switch entry {
            case .app(let path): previous[path] = .grid
            case .folder(let folder):
                names[folder.id] = folder.name
                for path in folder.apps { previous[path] = .folder(folder.id) }
            }
        }
        func record(_ path: String, _ new: Placement) {
            guard let old = previous[path], old != new, let app = apps[path] else { return }
            placements[Self.identity(app)] = new
        }
        for entry in after {
            switch entry {
            case .app(let path): record(path, .grid)
            case .folder(let folder):
                if let old = names[folder.id], old != folder.name { customNames.insert(folder.id) }
                for path in folder.apps { record(path, .folder(folder.id)) }
            }
        }
        register(after)
    }

    /// Older layouts only stored the visible name. Adopt exact built-in names
    /// once, then track category identity separately from the editable title.
    mutating func register(_ entries: [LayoutEntry]) {
        let folders = entries.compactMap(\.folder)
        let ids = Set(folders.map(\.id))
        customNames.formIntersection(ids)
        categoryByFolder = categoryByFolder.filter { ids.contains($0.key) }
        for folder in folders where !customNames.contains(folder.id) {
            if let category = categoryByFolder[folder.id] {
                if Self.names[folder.name] != category { customNames.insert(folder.id) }
            } else if let category = Self.names[folder.name] {
                categoryByFolder[folder.id] = category
            } else {
                customNames.insert(folder.id)
            }
        }
    }

    mutating func localized(_ entries: [LayoutEntry], language: LaunchLanguage) -> [LayoutEntry] {
        register(entries)
        return entries.map { entry in
            guard case .folder(var folder) = entry, !customNames.contains(folder.id),
                  let category = categoryByFolder[folder.id] else { return entry }
            folder.name = language.text(category)
            return .folder(folder)
        }
    }

    /// Preview just the additions, keeping the original ID for an existing destination.
    func plan(_ entries: [LayoutEntry], apps: [String: AppInfo], language: LaunchLanguage) -> [Folder] {
        var counts: [UUID: Int] = [:]
        for folder in entries.compactMap(\.folder) { counts[folder.id] = folder.apps.count }
        let arranged = organize(entries, apps: apps, language: language)
        return arranged.compactMap { entry -> Folder? in
            guard var folder = entry.folder else { return nil }
            let count = counts[folder.id] ?? 0
            guard folder.apps.count > count else { return nil }
            folder.apps.removeFirst(count)
            return folder
        }
    }

    /// The caller supplies only newly discovered paths on refresh. One-click
    /// organization passes nil to consider all loose apps in their grid order.
    func organize(_ entries: [LayoutEntry], apps: [String: AppInfo], language: LaunchLanguage,
                  only paths: Set<String>? = nil) -> [LayoutEntry] {
        guard paths?.isEmpty != true else { return entries }
        var destinations: [String: UUID] = [:]
        var folders: [UUID: Folder] = [:]
        for folder in entries.compactMap(\.folder) {
            folders[folder.id] = folder
            let inferred = customNames.contains(folder.id) ? nil : Self.names[folder.name]
            if let key = categoryByFolder[folder.id] ?? inferred, destinations[key] == nil {
                destinations[key] = folder.id
            }
        }
        var grouped: [String: [String]] = [:]
        var moved = Set<String>()
        for entry in entries {
            guard !Task.isCancelled else { return entries }
            guard case .app(let path) = entry, paths?.contains(path) != false, let app = apps[path] else { continue }
            let target: UUID
            switch placements[Self.identity(app)] {
            case .grid: continue
            case .folder(let id): target = id
            case nil:
                let category = Organizer.folderName(for: app)
                guard category != Organizer.other else { continue }
                guard let id = destinations[category] else {
                    grouped[category, default: []].append(path)
                    continue
                }
                target = id
            }
            guard folders[target] != nil else { continue }
            folders[target]?.apps.append(path)
            moved.insert(path)
        }
        var insertions: [String: Folder] = [:]
        for (category, members) in grouped where members.count >= 2 {
            insertions[members[0]] = Folder(id: UUID(), name: language.text(category), apps: members)
            moved.formUnion(members)
        }
        guard !moved.isEmpty else { return entries }
        return entries.compactMap { entry in
            switch entry {
            case .folder(let folder): return .folder(folders[folder.id] ?? folder)
            case .app(let path):
                if let folder = insertions[path] { return .folder(folder) }
                return moved.contains(path) ? nil : entry
            }
        }
    }
}
