import AppKit
import SwiftUI
import Observation

/// All launcher state: installed apps, the user's arrangement, and transient UI state.
@MainActor @Observable
final class LaunchpadStore {
    private(set) var apps: [String: AppInfo] = [:]
    private(set) var entries: [LayoutEntry] = []

    // Transient UI state
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            selection = 0
            searchResults = searchIndex.results(query)
        }
    }
    var selection = 0
    var currentPage = 0
    var swipeOffset: CGFloat = 0
    var openFolderID: UUID? {
        didSet {
            guard oldValue != openFolderID else { return }
            pendingFolderReveal = nil
            folderPager.cancelMotion()
            folderPanelFrame = .zero
            folderGeometry = FolderDragGeometry()
            if let id = openFolderID {
                folderPager = FolderPager()
                cancelPaging?()
                folderSourceFrame = cellFrame("folder:" + id.uuidString, inFolder: false)
            }
        }
    }
    @ObservationIgnored var folderSourceFrame: CGRect?
    var folderTargetID: String?
    @ObservationIgnored var pendingFolderReveal: UUID?
    @ObservationIgnored var folderEntryPoint: CGPoint?
    @ObservationIgnored var dragStartFolder: UUID?
    /// The icon being dragged, if any (see Arranging.swift).
    var drag: DragState?
    @ObservationIgnored var dragOrigin: (entries: [LayoutEntry], page: Int)?
    @ObservationIgnored var suppressDragUntilMouseDown = false
    @ObservationIgnored var dragFolderPage: Int?
    @ObservationIgnored var crossedPage = false
    @ObservationIgnored var settleToken = 0

    func restoreDragOrigin() {
        guard let origin = dragOrigin else { return }
        entries = origin.entries
        goToPage(origin.page)
        dragOrigin = nil
    }
    /// Jiggle mode: icons wiggle and clicks don't launch, like the original Launchpad.
    var isEditing = false

    // Geometry the drag engine hit-tests against. Not observed: views never read these.
    @ObservationIgnored let pointer = DragPointer()
    /// Each page's icon grid (columns x rows of slots), for snapping drags to slots.
    @ObservationIgnored var pageGridFrames: [Int: CGRect] = [:]
    @ObservationIgnored var folderGeometry = FolderDragGeometry()
    private(set) var folderPager = FolderPager()
    @ObservationIgnored var folderPanelFrame: CGRect = .zero
    @ObservationIgnored var viewportWidth: CGFloat = 1440
    @ObservationIgnored var pendingWork: DispatchWorkItem?
    @ObservationIgnored var pendingKey: String?
    /// Drives a drag after its gesture's view is gone (an app pulled out of a folder; see Arranging.swift).
    @ObservationIgnored var mouseFollower: Any?
    var screenInsets = EdgeInsets()

    /// Apps the user chose to hide from the grid and search.
    private(set) var hiddenApps: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "hiddenApps") ?? []) {
        didSet { UserDefaults.standard.set(Array(hiddenApps), forKey: "hiddenApps") }
    }
    /// Apps outside the scanned folders that the user added from Finder (see `addApps`).
    private(set) var addedApps: [String] = UserDefaults.standard.stringArray(forKey: "addedApps") ?? [] {
        didSet { UserDefaults.standard.set(addedApps, forKey: "addedApps") }
    }
    var editingFolderName = false
    var showingOrganizer = false

    var cancelPaging: (() -> Void)?
    var dismiss: (() -> Void)?
    var openSettings: (() -> Void)?
    var chooseApps: (() -> Void)?

    private let layoutURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Launch", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("layout.json")
    }()

    /// Grid size for the current screen (see `GridLayout.fittingGrid`).
    private(set) var gridColumns = 7
    private(set) var gridRows = 5
    var perPage: Int { max(1, gridColumns * gridRows) }

    func setGrid(columns: Int, rows: Int) {
        guard columns != gridColumns || rows != gridRows else { return }
        // Keep the first app of the current page on screen.
        let firstVisible = currentPage * perPage
        gridColumns = columns
        gridRows = rows
        currentPage = min(firstVisible / perPage, pageCount - 1)
    }
    var pageCount: Int { max(1, Int(ceil(Double(entries.count) / Double(perPage)))) }

    func page(_ index: Int) -> ArraySlice<LayoutEntry> {
        let start = index * perPage
        guard start < entries.count else { return [] }
        return entries[start..<min(entries.count, start + perPage)]
    }

    var openFolder: Folder? {
        guard let id = openFolderID else { return nil }
        return entries.lazy.compactMap(\.folder).first { $0.id == id }
    }

    // MARK: Loading

    /// False for throwaway stores (screenshots) that must never overwrite the user's layout.
    let persistsLayout: Bool

    init(persistsLayout: Bool = true) {
        self.persistsLayout = persistsLayout
        if persistsLayout {
            memory = OrganizationMemory.load()
            autoCategorize = UserDefaults.standard.object(forKey: "autoCategorize") as? Bool ?? true
        }
        if let data = try? Data(contentsOf: layoutURL),
           let saved = try? JSONDecoder().decode([LayoutEntry].self, from: data) {
            entries = saved
        }
        reload()
    }

    /// Rescans the disk and reconciles the saved layout: drops uninstalled apps, appends new ones.
    func reload() {
        apply(Self.installedApps(added: addedApps, hidden: hiddenApps))
    }

    @ObservationIgnored private var refreshGeneration = 0
    @ObservationIgnored private var pendingScan: Task<Void, Never>?

    /// Rescans off the main thread so opening the launcher never waits on the disk; the saved layout shows
    /// immediately and any newly installed or removed apps appear a moment later.
    func refreshInBackground() {
        // A burst of toggles shares one scan. Let the opening animation finish first.
        guard pendingScan == nil else { return }
        let generation = refreshGeneration
        let added = addedApps, hidden = hiddenApps, known = apps
        pendingScan = Task { [weak self] in
            defer { self?.pendingScan = nil }
            try? await Task.sleep(for: .milliseconds(300))
            guard self?.refreshGeneration == generation else { return }
            let changes = await Task.detached(priority: .utility) { () -> [AppInfo]? in
                let scanned = Self.installedApps(added: added, hidden: hidden)
                guard scanned.count != known.count || scanned.contains(where: { known[$0.id] != $0 }) else { return nil }
                return scanned
            }.value
            guard let self, let changes, generation == self.refreshGeneration, self.drag == nil else { return }
            self.apply(changes)
        }
    }

    nonisolated private static func installedApps(added: [String], hidden: Set<String>) -> [AppInfo] {
        let extra = added.compactMap { AppScanner.app(at: URL(fileURLWithPath: $0)) }
        return LaunchLayout.visibleApps(AppScanner.scan() + extra, hidden: hidden)
    }

    private(set) var didImportLegacyLayout = UserDefaults.standard.bool(forKey: "didImportLegacyLayout")

    func importLegacyLayout() throws {
        guard persistsLayout, !didImportLegacyLayout else { return }
        let source = layoutURL.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Launchpad/layout.json")
        entries = try LaunchLayout.importLayout(from: source, to: layoutURL, current: entries, apps: Array(apps.values))
        refreshGeneration += 1
        openFolderID = nil
        currentPage = 0
        undoEntries = nil
        localizeCategories()
        didImportLegacyLayout = true
        UserDefaults.standard.set(true, forKey: "didImportLegacyLayout")
    }

    private func apply(_ scanned: [AppInfo]) {
        refreshGeneration += 1 // results of any in-flight background scan are now stale
        let updated = Dictionary(scanned.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if updated != apps {
            apps = updated
            if persistsLayout { IconCache.shared.retainInstalled(Set(updated.keys)) }
            prepareSearchIndex(updated)
        }

        let previous = Set(entries.flatMap { $0.folder?.apps ?? [$0.id] })
        var reconciled = LaunchLayout.reconcile(entries, with: scanned)
        if persistsLayout {
            let language = Preferences.shared.language
            reconciled = memory.localized(reconciled, language: language)
            if autoCategorize && !previous.isEmpty {
                let added = Set(updated.keys).subtracting(previous)
                if !added.isEmpty {
                    reconciled = memory.organize(reconciled, apps: updated, language: language, only: added)
                    memory.register(reconciled)
                }
            }
        }
        if reconciled != entries {
            entries = reconciled
            save()
        }
        currentPage = min(currentPage, pageCount - 1)
    }

    /// Replaces the arrangement in memory (screenshots use this with a non-persisting store).
    func showLayout(_ layout: [LayoutEntry]) {
        entries = layout
        currentPage = 0
        save()
    }

    func save() {
        guard dragOrigin == nil, persistsLayout, let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: layoutURL, options: .atomic)
        memory.save()
    }

    /// Puts apps from anywhere on disk (dropped from Finder, opened with Launchpad, or picked in a panel) on the
    /// grid, and turns to the page of the last one. Returns the paths that were added or were already there.
    @discardableResult
    func addApps(_ urls: [URL]) -> [String] {
        let candidates = urls.compactMap { AppScanner.app(at: $0) }
        let ids = LaunchLayout.visibleApps(candidates, hidden: []).map(\.id)
        guard !ids.isEmpty else { return [] }
        hiddenApps.subtract(ids)
        let scanned = Set(AppScanner.scan().map(\.id))
        for id in ids where !scanned.contains(id) && !addedApps.contains(id) { addedApps.append(id) }
        reload()
        if let last = ids.last,
           let index = entries.firstIndex(where: { $0.id == last || $0.folder?.apps.contains(last) == true }) {
            currentPage = index / perPage
        }
        return ids
    }

    func hide(_ app: AppInfo) {
        hiddenApps.insert(app.id)
        reload()
    }

    func unhideAll() {
        hiddenApps = []
        reload()
    }

    func resetLayout() {
        entries = []
        openFolderID = nil
        currentPage = 0
        reload()
        save()
    }

    // MARK: Search

    @ObservationIgnored private var searchIndex = AppSearchIndex()
    private var indexing: Task<Void, Never>?

    private func prepareSearchIndex(_ updated: [String: AppInfo]) {
        indexing?.cancel()
        // Do not offer a removed application while rebuilding the index.
        searchIndex.retainInstalled(updated)
        searchResults = searchIndex.results(query)
        selection = 0
        let previous = searchIndex
        indexing = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                var index = previous
                index.update(updated)
                return index
            }
            let ready = await withTaskCancellationHandler {
                await worker.value
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled, let self else { return }
            self.searchIndex = ready
            self.searchResults = ready.results(self.query)
            self.selection = 0
            self.indexing = nil
        }
    }

    var preparingSearch: Bool { indexing != nil }
    private(set) var searchResults: [AppInfo] = []

    var didLaunch: ((AppInfo) -> Void)?

    // MARK: Actions

    func launch(_ app: AppInfo) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: app.url, configuration: config) { _, error in
            if let error { NSLog("Launch failed: \(error.localizedDescription)") }
        }
        if let didLaunch { didLaunch(app) } else { dismiss?() }
    }

    func launchSelection() {
        let results = searchResults
        guard results.indices.contains(selection) else { return }
        launch(results[selection])
    }

    func showInFinder(_ app: AppInfo) {
        NSWorkspace.shared.activateFileViewerSelecting([app.url])
        dismiss?()
    }

    func goToPage(_ page: Int) {
        currentPage = max(0, min(pageCount - 1, page))
    }

    // MARK: Arranging

    func index(of id: String) -> Int? { entries.firstIndex { $0.id == id } }

    /// Moves the dragged top-level entry to the slot currently held by `targetID`.
    /// Moves a top-level entry to a slot index (clamped to the end of the list).
    func moveEntry(_ id: String, toIndex target: Int) {
        guard let from = index(of: id) else { return }
        let to = max(0, min(target, entries.count - 1))
        guard from != to else { return }
        let entry = entries.remove(at: from)
        entries.insert(entry, at: to)
    }

    func move(_ id: String, to targetID: String) {
        guard id != targetID, let from = index(of: id), let to = index(of: targetID) else { return }
        let entry = entries.remove(at: from)
        entries.insert(entry, at: to)
    }

    /// Drops the dragged app onto another app (creating a folder) or onto a folder (adding to it).
    func merge(_ id: String, into targetID: String) {
        guard id != targetID, let fromIndex = index(of: id), case .app(let path) = entries[fromIndex],
              let targetIndex = index(of: targetID) else { return }
        let before = entries
        switch entries[targetIndex] {
        case .app(let targetPath):
            let name = suggestedFolderName(for: [targetPath, path])
            entries[targetIndex] = .folder(Folder(id: UUID(), name: name, apps: [targetPath, path]))
        case .folder(var folder):
            folder.apps.append(path)
            entries[targetIndex] = .folder(folder)
        }
        entries.remove(at: fromIndex)
        if dragOrigin == nil { rememberManual(before) }
        save()
    }

    func updateFolder(_ id: UUID, _ change: (inout Folder) -> Void) {
        guard let i = entries.firstIndex(where: { $0.folder?.id == id }), var folder = entries[i].folder else { return }
        let before = entries
        change(&folder)
        if folder.apps.isEmpty && openFolderID != id {
            entries.remove(at: i) // an empty folder disappears once it's closed
        } else {
            guard entries[i].folder != folder else { return }
            entries[i] = .folder(folder)
        }
        if dragOrigin == nil { rememberManual(before) }
        save()
    }

    func moveInFolder(_ folderID: UUID, app: String, to index: Int) {
        updateFolder(folderID) { folder in
            guard let from = folder.apps.firstIndex(of: app), folder.apps.indices.contains(index), from != index else { return }
            folder.apps.insert(folder.apps.remove(at: from), at: index)
        }
    }

    /// Pulls an app out of a folder and places it right after the folder.
    func removeFromFolder(_ folderID: UUID, app: String) {
        guard let i = entries.firstIndex(where: { $0.folder?.id == folderID }) else { return }
        guard var folder = entries[i].folder, folder.apps.contains(app) else { return }
        let original = entries
        folder.apps.removeAll { $0 == app }
        entries[i] = .folder(folder)
        entries.insert(.app(app), at: i + 1)
        if folder.apps.isEmpty && openFolderID != folderID { entries.remove(at: i) }
        if dragOrigin == nil { rememberManual(original) }
        save()
    }

    func closeFolder() {
        guard let id = openFolderID else { return }
        openFolderID = nil
        editingFolderName = false
        updateFolder(id) { _ in }
    }

    /// Creates a folder (optionally around an app, taking its slot) and opens it for naming.
    func createFolder(with app: String? = nil) {
        let before = entries
        let folder = Folder(id: UUID(), name: L("New Folder"), apps: app.map { [$0] } ?? [])
        if let app, let i = index(of: app) {
            entries[i] = .folder(folder)
        } else {
            let end = min(entries.count, (currentPage + 1) * perPage)
            entries.insert(.folder(folder), at: end)
            if end >= (currentPage + 1) * perPage { goToPage(currentPage + 1) }
        }
        openFolderID = folder.id
        rememberManual(before)
        save()
    }

    /// Moves an app into a folder, from the grid or from another folder.
    func addToFolder(_ folderID: UUID, app: String) {
        guard let i = entries.firstIndex(where: { $0.folder?.id == folderID }),
              var destination = entries[i].folder, !destination.apps.contains(app) else { return }
        let before = entries
        destination.apps.append(app)
        entries[i] = .folder(destination)
        if let source = index(of: app) {
            entries.remove(at: source)
        } else if let source = entries.firstIndex(where: { $0.folder?.id != folderID && $0.folder?.apps.contains(app) == true }),
                  var folder = entries[source].folder {
            folder.apps.removeAll { $0 == app }
            if folder.apps.isEmpty { entries.remove(at: source) }
            else { entries[source] = .folder(folder) }
        }
        rememberManual(before)
        save()
    }

    /// Apps sitting directly on the grid, i.e. not inside any folder.
    var looseApps: [AppInfo] {
        entries.compactMap { entry in
            if case .app(let path) = entry { return apps[path] }
            return nil
        }
    }

    // MARK: Organize assistant

    @ObservationIgnored private var memory = OrganizationMemory()
    @ObservationIgnored private var undoMemory: OrganizationMemory?
    private(set) var isOrganizing = false
    var autoCategorize = true {
        didSet { if persistsLayout { UserDefaults.standard.set(autoCategorize, forKey: "autoCategorize") } }
    }

    func rememberManual(_ before: [LayoutEntry]) {
        if before != entries { clearUndo() }
        memory.recordManual(from: before, to: entries, apps: apps)
    }

    func localizeCategories() {
        let translated = memory.localized(entries, language: Preferences.shared.language)
        if translated != entries {
            entries = translated
            save()
        }
    }

    func organizationPlan(keeping: Bool) async -> [Folder] {
        let language = Preferences.shared.language
        let worker = Task.detached(priority: .userInitiated) { [memory, entries, apps] in
            if keeping { return memory.plan(entries, apps: apps, language: language) }
            return Organizer.plan(for: Array(apps.values)).map {
                Folder(id: $0.id, name: language.text($0.name), apps: $0.apps)
            }
        }
        return await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }

    func smartOrganize() async -> Bool {
        guard !isOrganizing, drag == nil else { return false }
        isOrganizing = true
        defer { isOrganizing = false }
        let original = entries
        let language = Preferences.shared.language
        let updated = await Task.detached(priority: .userInitiated) { [memory, apps] in
            memory.organize(original, apps: apps, language: language)
        }.value
        guard !Task.isCancelled, original == entries, drag == nil, openFolderID == nil,
              language == Preferences.shared.language, updated != original else { return false }
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.22)) {
            query = ""
            commitOrganization(updated)
        }
        return true
    }

    private(set) var undoEntries: [LayoutEntry]?

    func applyOrganization(_ plan: [Folder], keepExistingFolders: Bool) {
        let updated = Organizer.arranged(entries, plan: plan, keepExisting: keepExistingFolders)
        guard updated != entries else { return }
        commitOrganization(updated)
    }

    private func commitOrganization(_ updated: [LayoutEntry]) {
        undoEntries = entries
        undoMemory = memory
        memory.register(updated)
        entries = updated
        currentPage = min(currentPage, pageCount - 1)
        save()
    }

    func undoOrganization() {
        guard let previous = undoEntries else { return }
        entries = previous
        if let undoMemory { memory = undoMemory }
        clearUndo()
        reload()
        save()
    }

    func clearUndo() { undoEntries = nil; undoMemory = nil }

    func ungroup(_ folderID: UUID) {
        guard let i = entries.firstIndex(where: { $0.folder?.id == folderID }), let folder = entries[i].folder else { return }
        let before = entries
        entries.replaceSubrange(i...i, with: folder.apps.map { .app($0) })
        if openFolderID == folderID { openFolderID = nil }
        rememberManual(before)
        save()
    }

    func folderContaining(_ app: String) -> Folder? {
        entries.lazy.compactMap(\.folder).first { $0.apps.contains(app) }
    }

    private func suggestedFolderName(for paths: [String]) -> String {
        let names = Set(paths.compactMap { apps[$0] }.map(Organizer.folderName(for:)))
        if names.count == 1, let name = names.first, name != Organizer.other { return L(name) }
        return L("New Folder")
    }

}
