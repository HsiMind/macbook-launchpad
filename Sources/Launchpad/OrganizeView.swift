import SwiftUI

struct OrganizeControls: View {
    let store: LaunchpadStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var nothingToOrganize = false

    var body: some View {
        HStack(spacing: 0) {
            Button {
                nothingToOrganize = false
                Task { @MainActor in
                    let changed = await store.smartOrganize()
                    nothingToOrganize = !changed
                }
            } label: {
                ZStack {
                    if store.isOrganizing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "wand.and.sparkles")
                            .font(.system(size: 16, weight: .medium))
                    }
                }
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
            }
            .help(L("Smart Organize"))
            .accessibilityLabel(L("Smart Organize"))
            Divider().frame(height: 16)
            Button {
                nothingToOrganize = false
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    store.showingOrganizer = true
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 28, height: 40)
                    .contentShape(Rectangle())
            }
            .help(L("Preview and Customize…"))
            .accessibilityLabel(L("Preview and Customize…"))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.9))
        .launchpadGlass(.regular.interactive(), in: .capsule)
        .disabled(store.isOrganizing || store.drag != nil)
        .overlay(alignment: .top) {
            if nothingToOrganize {
                Text(L("No apps to organize"))
                    .font(.callout)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .launchpadGlass(.regular, in: .capsule)
                    .environment(\.colorScheme, .dark)
                    .offset(y: 46)
                    .allowsHitTesting(false)
                    .task {
                        try? await Task.sleep(for: .seconds(2))
                        guard !Task.isCancelled else { return }
                        nothingToOrganize = false
                    }
            }
        }
    }
}

/// Only the preview changes until the user confirms.
struct OrganizeOverlay: View {
    let store: LaunchpadStore
    @State private var keepExisting = true
    @State private var plan: [Folder] = []
    @State private var selected: Set<String> = []
    @State private var loadedScope: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var chosen: [Folder] {
        plan.compactMap { proposal in
            var folder = proposal
            folder.apps.removeAll { !selected.contains($0) }
            folder.name = folder.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return folder.apps.isEmpty ? nil : folder
        }
    }

    var body: some View {
        let ready = loadedScope == keepExisting
        let folders = chosen
        let invalid = folders.contains { folder in
            if folder.name.isEmpty { return true }
            if folder.apps.count >= 2 { return false }
            return !keepExisting || !store.entries.contains {
                $0.folder?.name.localizedCaseInsensitiveCompare(folder.name) == .orderedSame
            }
        }
        let allSelected = selected.count == plan.reduce(0) { $0 + $1.apps.count }
        ZStack {
            Color.black.opacity(0.2)
                .contentShape(Rectangle())
                .onTapGesture { close() }

            VStack(alignment: .leading, spacing: 14) {
                Text(L("Organize Apps"))
                    .font(.title.bold())
                HStack {
                    Toggle(L("Keep my existing folders"), isOn: $keepExisting)
                        .toggleStyle(.switch)
                    Spacer()
                    if ready && !plan.isEmpty {
                        Button(L(allSelected ? "Deselect All" : "Select All")) {
                            selected = allSelected ? [] : Set(plan.flatMap(\.apps))
                        }
                        .buttonStyle(.link)
                    }
                }
                if !keepExisting {
                    Label(L("Organizing will replace existing folders. Unselected apps will stay on the grid."), systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !ready {
                    ProgressView(L("Grouping apps…"))
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else if plan.isEmpty {
                    Text(L("No apps to organize"))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach($plan, id: \.id) { $folder in
                                PlanRow(store: store, folder: $folder, selected: $selected)
                            }
                        }
                    }
                    .frame(maxHeight: 420)
                }

                HStack {
                    if ready && !folders.isEmpty {
                        Text(invalid ? L("Name each folder. New folders need at least two apps.") :
                            LF("%@ apps selected · Undo available", String(selected.count)))
                            .foregroundStyle(invalid ? Color.orange : Color.secondary)
                            .font(.callout)
                    }
                    Spacer()
                    Button(L("Cancel")) { close() }
                        .keyboardShortcut(.cancelAction)
                    Button(L("Organize")) {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.35)) {
                            store.query = ""
                            store.applyOrganization(folders, keepExistingFolders: keepExisting)
                            store.showingOrganizer = false
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
                    .disabled(!ready || folders.isEmpty || invalid)
                }
            }
            .padding(24)
            .frame(maxWidth: 600)
            .launchpadGlass(.regular, in: .rect(cornerRadius: 32))
            .padding(24)
            .environment(\.colorScheme, .dark)
        }
        .task(id: keepExisting) { await rebuild(keeping: keepExisting) }
    }

    private func rebuild(keeping: Bool) async {
        let proposals = await store.organizationPlan(keeping: keeping)
        guard !Task.isCancelled, keeping == keepExisting else { return }
        plan = proposals
        selected = Set(plan.flatMap(\.apps))
        loadedScope = keeping
    }

    private func close() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.3)) { store.showingOrganizer = false }
    }
}

private struct PlanRow: View {
    let store: LaunchpadStore
    @Binding var folder: Folder
    @Binding var selected: Set<String>
    @State private var expanded = false

    var body: some View {
        let count = folder.apps.filter { selected.contains($0) }.count
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Toggle(folder.name, isOn: Binding(
                    get: { count > 0 },
                    set: { if $0 { selected.formUnion(folder.apps) } else { selected.subtract(folder.apps) } }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
                TextField(L("Folder name"), text: $folder.name)
                    .textFieldStyle(.plain)
                    .font(.headline)
                    .frame(minWidth: 100, maxWidth: 150)
                Button { expanded.toggle() } label: {
                    HStack {
                        HStack(spacing: -5) {
                            ForEach(folder.apps.prefix(6), id: \.self) { path in
                                Image(nsImage: IconCache.shared.icon(for: path))
                                    .resizable()
                                    .frame(width: 26, height: 26)
                                    .opacity(selected.contains(path) ? 1 : 0.35)
                                    .help(store.apps[path]?.name ?? "")
                            }
                        }
                        Spacer(minLength: 0)
                        Text("\(count)/\(folder.apps.count)").monospacedDigit()
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    }
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(LF(expanded ? "Collapse %@" : "Show apps in %@", folder.name))
            }
            if expanded {
                Divider()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), alignment: .leading)], spacing: 10) {
                    ForEach(folder.apps, id: \.self) { path in
                        let name = store.apps[path]?.name ?? URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
                        Toggle(isOn: Binding(
                            get: { selected.contains(path) },
                            set: { if $0 { selected.insert(path) } else { selected.remove(path) } }
                        )) {
                            Text(name).lineLimit(1).truncationMode(.middle)
                        }
                        .toggleStyle(.checkbox)
                        .help(name)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.white.opacity(count > 0 ? 0.08 : 0.03), in: .rect(cornerRadius: 12))
    }
}

/// Lets you pick apps to put into a folder.
struct AddAppsPicker: View {
    let store: LaunchpadStore
    let folderID: UUID
    let done: () -> Void
    @State private var filter = ""

    var body: some View {
        let inFolder = Set(store.openFolder?.apps ?? [])
        let candidates = store.apps.values
            .filter { !inFolder.contains($0.id) }
            .filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        VStack(spacing: 12) {
            HStack {
                TextField(L("Filter apps"), text: $filter)
                    .textFieldStyle(.roundedBorder)
                Button(L("Done"), action: done)
                    .buttonStyle(.glassProminent)
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 4), count: 6), spacing: 4) {
                    ForEach(candidates) { app in
                        Button {
                            withAnimation(.spring(duration: 0.3)) { store.addToFolder(folderID, app: app.id) }
                        } label: {
                            VStack(spacing: 4) {
                                Image(nsImage: IconCache.shared.icon(for: app.id))
                                    .resizable()
                                    .frame(width: 44, height: 44)
                                Text(app.name)
                                    .font(.system(size: 11))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .frame(width: 84, height: 74)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(LF("Add %@", app.name))
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(height: 240)
        }
    }
}

/// Shown briefly after organizing, with an Undo button.
struct UndoToast: View {
    let store: LaunchpadStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            Text(L("Apps organized into folders"))
            Button(L("Undo")) {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { store.undoOrganization() }
            }
            .buttonStyle(.glass)
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .launchpadGlass(.regular, in: .capsule)
        .environment(\.colorScheme, .dark)
        .task {
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            withAnimation { store.clearUndo() }
        }
    }
}
