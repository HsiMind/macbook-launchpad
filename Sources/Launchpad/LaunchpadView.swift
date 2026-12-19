import SwiftUI

struct LaunchpadView: View {
    @Bindable var store: LaunchpadStore
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dropTargeted = false
    private var prefs: Preferences { .shared }

    /// Move the glass, heading and all rows as one surface. No per-icon
    /// matching across the scroll clip, which could hide icons mid-flight.
    private func folderTransition(_ folder: Folder, layout: GridLayout, viewport: CGSize) -> AnyTransition {
        let key = LaunchpadStore.frameKey(LayoutEntry.folder(folder).id, inFolder: false)
        guard !reduceMotion, let frame = store.cellFrames[key],
              frame.intersects(CGRect(origin: .zero, size: viewport)) else { return .opacity }
        let center = LaunchpadStore.iconCenter(in: frame, iconSize: layout.iconSize)
        let scale = min(0.26, max(0.09, layout.iconSize * 0.86 / FolderOverlay.width(for: folder, layout: layout)))
        return .scale(scale: scale)
            .combined(with: .offset(x: center.x - viewport.width / 2, y: center.y - viewport.height / 2))
            .combined(with: .opacity)
    }

    var body: some View {
        GeometryReader { geo in
            let layout = GridLayout(size: geo.size, insets: store.screenInsets, columns: store.gridColumns,
                                    rows: store.gridRows, preferredIcon: CGFloat(prefs.iconSize),
                                    horizontalSpacing: CGFloat(prefs.horizontalSpacing),
                                    verticalSpacing: CGFloat(prefs.verticalSpacing), labelSize: CGFloat(prefs.labelSize))
            ZStack {
                // Tapping empty space closes the launcher.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // Like the original: a click on empty space first ends jiggle mode, then closes.
                        if store.isEditing { withAnimation(.spring(duration: 0.3)) { store.isEditing = false } }
                        else { store.dismiss?() }
                    }
                    .contextMenu {
                        Button(L("New Folder")) { withAnimation(.spring(duration: 0.35)) { store.createFolder() } }
                        Button(L("Add Application…")) { store.chooseApps?() }
                        Button(L("Organize Apps…")) { withAnimation(.spring(duration: 0.35)) { store.showingOrganizer = true } }
                        Divider()
                        Button(L("Settings…")) { store.openSettings?() }
                    }

                VStack(spacing: 0) {
                    SearchField(text: $store.query, focused: $searchFocused, focusRequest: store.searchFocusRequest)
                        .padding(.top, layout.topInset)
                        .frame(height: layout.topInset + 44, alignment: .bottom)

                    Group {
                        if store.query.isEmpty {
                            PagedGrid(store: store, layout: layout, width: geo.size.width)
                        } else {
                            SearchResults(store: store, layout: layout)
                        }
                    }
                    .frame(maxHeight: .infinity)

                    PageDots(store: store)
                        .opacity(store.query.isEmpty && store.pageCount > 1 ? 1 : 0)
                        .frame(height: 48)
                        .padding(.bottom, store.screenInsets.bottom)
                }
                .scaleEffect(reduceMotion ? 1 : (store.isShown ? (store.openFolderID != nil ? 0.96 : 1) : 1.06))
                .opacity(store.isShown ? 1 : 0)
                // Blur can't be captured offscreen, so screenshots fade the grid behind overlays instead.
                .opacity(Screenshots.isRendering && (store.openFolderID != nil || store.showingOrganizer) ? 0.03 : 1)

                // Behind folders and the organizer: a material layer that the window server blurs. Fading its
                // opacity is far cheaper than animating a SwiftUI blur over the whole grid.
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
                    .opacity(!Screenshots.isRendering && (store.openFolderID != nil || store.showingOrganizer) ? 1 : 0)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()

                if let folder = store.openFolder {
                    Color.black.opacity(0.20)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.easeOut(duration: 0.22)) { store.closeFolder() } }
                        .transition(.opacity)
                        .zIndex(1)
                    FolderOverlay(store: store, folder: folder, layout: layout)
                        .id(folder.id)
                        .transition(folderTransition(folder, layout: layout, viewport: geo.size))
                        .zIndex(2)
                }

                if store.showingOrganizer {
                    OrganizeOverlay(store: store)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                        .zIndex(3)
                }

                if store.undoEntries != nil && !store.showingOrganizer {
                    UndoToast(store: store)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, layout.bottomInset + 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(4)
                }

                HStack(spacing: 12) {
                    CircleButton(symbol: "folder.badge.plus", help: L("New Folder")) {
                        withAnimation(.spring(duration: 0.35)) { store.createFolder() }
                    }
                    CircleButton(symbol: "wand.and.sparkles", help: L("Organize Apps")) {
                        withAnimation(.spring(duration: 0.35)) { store.showingOrganizer = true }
                    }
                    CircleButton(symbol: "gearshape.fill", help: L("Settings")) { store.openSettings?() }
                }
                // Top-right, centered on the search bar's row (field is 34pt tall at the bottom of a 44pt band).
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.trailing, 28 + store.screenInsets.trailing)
                .padding(.top, layout.topInset + 44 - 14 - 20)
                .opacity(store.isShown && store.openFolderID == nil && !store.showingOrganizer ? 1 : 0)

                if let drag = store.drag {
                    DragGhost(store: store, drag: drag)
                        .zIndex(10)
                }

                if dropTargeted {
                    DropHint()
                        .padding(.top, layout.topInset + 60)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .allowsHitTesting(false)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(11)
                }
            }
            .coordinateSpace(.named(launchpadSpace))
            // Apps dragged in from Finder join the grid, wherever they live on disk.
            .dropDestination(for: URL.self) { urls, _ in
                let apps = urls.filter { $0.pathExtension == "app" }
                guard !apps.isEmpty, store.openFolderID == nil, !store.showingOrganizer else { return false }
                store.query = ""
                withAnimation(.spring(duration: 0.35)) { _ = store.addApps(apps) }
                return true
            } isTargeted: { targeted in
                withAnimation(.snappy(duration: 0.2)) { dropTargeted = targeted }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.14) :
                        .spring(duration: store.openFolderID == nil ? 0.29 : 0.37, bounce: 0.045),
                       value: store.openFolderID)
            .onAppear { store.viewportWidth = geo.size.width }
            .onChange(of: geo.size.width) { _, width in store.viewportWidth = width }
        }
        .ignoresSafeArea()
        // The field isn't focused up front, so no caret blinks in the empty bar; typing focuses it
        // (see LauncherController.typeIntoSearch) and clearing the search lets go again.
        .onChange(of: store.query) { _, query in if query.isEmpty { searchFocused = false } }
    }
}


/// Shown while something is dragged in from Finder.
private struct DropHint: View {
    var body: some View {
        Label(L("Drop apps to add them to Launch"), systemImage: "plus.app")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .launchpadGlass(.regular.tint(.white.opacity(0.14)), in: .capsule)
            .environment(\.colorScheme, .dark)
    }
}

// MARK: - Search

struct SearchField: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    /// Changes when typing starts elsewhere; the field then takes focus with the caret after the typed text.
    var focusRequest: Int
    @State private var selection: TextSelection?
    @State private var hovering = false
    @Namespace private var glyph

    private var active: Bool { focused.wrappedValue || !text.isEmpty }

    var body: some View {
        // Launchpad's search: a compact rounded rectangle whose L("Search") prompt sits centered while idle,
        // then slides to the leading edge once you click or type.
        ZStack {
            if !active {
                HStack(spacing: 5) {
                    magnifier
                    Text(L("Search"))
                        .font(.system(size: 13, weight: .regular))
                }
                .foregroundStyle(.white.opacity(hovering ? 0.75 : 0.6))
                .allowsHitTesting(false)
            }
            HStack(spacing: 6) {
                if active {
                    magnifier.foregroundStyle(.white.opacity(0.8))
                }
                ZStack(alignment: .leading) {
                    if focused.wrappedValue && text.isEmpty {
                        Text(L("Search"))
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(.white.opacity(0.45))
                            .allowsHitTesting(false)
                    }
                    TextField("", text: $text, selection: $selection)
                        .textFieldStyle(.plain)
                        .focused(focused)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(.white)
                }
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.6))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(L("Clear Search"))
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
        }
        .padding(.horizontal, 9)
        .frame(width: 260, height: 30)
        .contentShape(.rect(cornerRadius: 9, style: .continuous))
        .launchpadGlass(.regular.tint(.white.opacity(active ? 0.16 : hovering ? 0.12 : 0.08)),
                        in: .rect(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(.white.opacity(active ? 0.28 : 0), lineWidth: 1)
        )
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.22), value: active)
        .animation(.snappy(duration: 0.18), value: text.isEmpty)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onChange(of: focusRequest) { focusAtEnd() }
        // Focusing a text field selects its contents; put the caret after them so the next key appends.
        .onChange(of: focused.wrappedValue) { _, isFocused in if isFocused { selection = TextSelection(insertionPoint: text.endIndex) } }
        .environment(\.colorScheme, .dark)
    }

    private var magnifier: some View {
        Image(systemName: "magnifyingglass")
            .font(.system(size: 12, weight: .medium))
            .matchedGeometryEffect(id: "magnifier", in: glyph)
    }

    private func focusAtEnd() {
        selection = TextSelection(insertionPoint: text.endIndex)
        focused.wrappedValue = true
    }
}

struct SearchResults: View {
    let store: LaunchpadStore
    let layout: GridLayout

    var body: some View {
        let results = store.searchResults
        if results.isEmpty {
            VStack(spacing: 6) {
                Text(L("No Results"))
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                Text(LF("No apps match “%@”", store.query.trimmingCharacters(in: .whitespaces)))
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }
            .frame(maxWidth: 400)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(layout.cell.width), spacing: 0), count: layout.columns), spacing: 0) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, app in
                        AppCell(app: app, iconSize: layout.iconSize, highlighted: index == store.selection)
                            .frame(width: layout.cell.width, height: layout.cell.height)
                            .contentShape(Rectangle())
                            .onTapGesture { store.launch(app) }
                            .onHover { if $0 { store.selection = index } }
                            .contextMenu { AppMenu(store: store, app: app, folderID: nil) }
                    }
                }
                .frame(width: layout.gridSize.width)
                .padding(.top, 30)
            }
            .scrollIndicators(.never)
        }
    }
}

// MARK: - Paged grid

struct PagedGrid: View {
    let store: LaunchpadStore
    let layout: GridLayout
    let width: CGFloat

    var body: some View {
        PageStrip(store: store, layout: layout, width: width)
            .offset(x: -CGFloat(store.currentPage) * width + store.swipeOffset)
            .frame(width: width, alignment: .leading)
            .padding(.top, 30)
    }
}

/// All pages side by side. Split out from PagedGrid so swipe offsets don't re-render the icons.
private struct PageStrip: View {
    let store: LaunchpadStore
    let layout: GridLayout
    let width: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<store.pageCount, id: \.self) { page in
                PageView(store: store, page: page, entries: Array(store.page(page)), layout: layout)
                    .frame(width: width)
            }
        }
    }
}

struct PageView: View {
    let store: LaunchpadStore
    let page: Int
    let entries: [LayoutEntry]
    let layout: GridLayout

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<layout.rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<layout.columns, id: \.self) { col in
                        let i = row * layout.columns + col
                        if i < entries.count {
                            EntryCell(store: store, entry: entries[i], layout: layout)
                        } else {
                            Color.clear.frame(width: layout.cell.width, height: layout.cell.height)
                        }
                    }
                }
            }
        }
        // The exact slot grid, so drags can snap to slots (including empty ones).
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(launchpadSpace)) } action: { store.pageGridFrames[page] = $0 }
        .frame(maxHeight: .infinity, alignment: .center)
    }
}

struct EntryCell: View {
    let store: LaunchpadStore
    let entry: LayoutEntry
    let layout: GridLayout

    var body: some View {
        let isTarget = store.folderTargetID == entry.id
        let isDragged = store.drag?.id == entry.id
        content(isTarget: isTarget)
            .wiggle(store.isEditing && !isDragged, seed: entry.id)
            .opacity(isDragged ? 0 : 1) // the floating copy stands in while dragging
            .frame(width: layout.cell.width, height: layout.cell.height)
            // Where the dragged icon will land when released.
            .overlay { if isDragged && store.folderTargetID == nil { LandingSlot(iconSize: layout.iconSize) } }
            .contentShape(Rectangle())
            .onTapGesture { if !store.isEditing { open() } }
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                withAnimation(.spring(duration: 0.3)) { store.isEditing = true }
            })
            .arrangeGesture(store, id: entry.id, source: .grid, iconSize: layout.iconSize)
            .reportsFrame(LaunchpadStore.frameKey(entry.id, inFolder: false), to: store)
            .contextMenu { menu }
    }

    @ViewBuilder
    private func content(isTarget: Bool) -> some View {
        switch entry {
        case .app(let path):
            if let app = store.apps[path] {
                AppCell(app: app, iconSize: layout.iconSize, highlighted: false, mergeTarget: isTarget)
            }
        case .folder(let folder):
            FolderCell(store: store, folder: folder, iconSize: layout.iconSize, highlighted: isTarget,
                       isOpen: store.openFolderID == folder.id)
        }
    }

    private func open() {
        switch entry {
        case .app(let path):
            if let app = store.apps[path] { store.launch(app) }
        case .folder(let folder):
            withAnimation(.spring(duration: 0.4, bounce: 0.12)) { store.openFolderID = folder.id }
        }
    }

    @ViewBuilder
    private var menu: some View {
        switch entry {
        case .app(let path):
            if let app = store.apps[path] { AppMenu(store: store, app: app, folderID: nil) }
        case .folder(let folder):
            Button(L("Open")) { open() }
            Button(L("Ungroup")) { withAnimation(.spring(duration: 0.3)) { store.ungroup(folder.id) } }
        }
    }
}

struct AppMenu: View {
    let store: LaunchpadStore
    let app: AppInfo
    let folderID: UUID?

    var body: some View {
        Button(L("Open")) { store.launch(app) }
        Button(L("Show in Finder")) { store.showInFinder(app) }
        Button(L("Hide from Launch")) { withAnimation(.spring(duration: 0.3)) { store.hide(app) } }
        if folderID == nil && store.index(of: app.id) != nil {
            Button(LF("New Folder with “%@”", app.name)) {
                withAnimation(.spring(duration: 0.35)) { store.createFolder(with: app.id) }
            }
        }
        if let folderID {
            Divider()
            Button(L("Remove from Folder")) {
                withAnimation(.spring(duration: 0.3)) { store.removeFromFolder(folderID, app: app.id) }
            }
        }
    }
}

// MARK: - Cells

struct AppCell: View {
    let app: AppInfo
    let iconSize: CGFloat
    var highlighted = false
    var mergeTarget = false
    @State private var hovering = false

    var body: some View {
        VStack(spacing: GridLayout.titleGap) {
            ZStack {
                if mergeTarget {
                    // Same shape the new folder will have, so the icon sits concentrically inside it.
                    Color.clear
                        .frame(width: iconSize, height: iconSize)
                        .launchpadGlass(.regular, in: .rect(cornerRadius: iconSize * 0.24, style: .continuous))
                }
                Image(nsImage: IconCache.shared.icon(for: app.id))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: iconSize, height: iconSize)
                    .scaleEffect(mergeTarget ? 0.7 : (hovering ? 1.05 : 1))
            }
            .frame(width: iconSize, height: iconSize)
            Text(app.name)
                .font(.system(size: GridLayout.fontSize, weight: .regular))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 1.5, y: 1)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity)
                .frame(height: GridLayout.titleHeight(GridLayout.fontSize))
        }
        .padding(2)
        .background {
            if highlighted {
                RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.18))
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .animation(.spring(duration: 0.25), value: mergeTarget)
    }
}

struct FolderIcon: View {
    let store: LaunchpadStore
    let folder: Folder
    let size: CGFloat

    var body: some View {
        // Concentric geometry: each tile's corner radius is the folder's radius minus the padding,
        // so the inner corners run parallel to the outer ones.
        // Solve for the padding p that makes both hold:
        //   tileRadius = outerRadius - p          (concentric corners)
        //   tileRadius = k * tile                 (tiles keep an app-icon squircle shape)
        //   tile = (side - 2p - 2 * gap) / 3
        let side = size * 0.86
        let outerRadius = side * 0.24
        let gap = side * 0.045
        let k: CGFloat = 0.33
        let padding = (outerRadius - k * (side - 2 * gap) / 3) / (1 - 2 * k / 3)
        let tile = (side - padding * 2 - gap * 2) / 3
        let tileRadius = outerRadius - padding
        let apps = Array(folder.apps.prefix(9))

        VStack(spacing: gap) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(0..<3, id: \.self) { col in
                        let i = row * 3 + col
                        if i < apps.count {
                            MiniIcon(path: apps[i], size: tile, radius: tileRadius)
                        } else {
                            Color.clear.frame(width: tile, height: tile)
                        }
                    }
                }
            }
        }
        .frame(width: side, height: side) // grid fills from the top-left, like the original
        .background {
            Color.clear
                .launchpadGlass(.regular, in: .rect(cornerRadius: outerRadius, style: .continuous))
        }
        .frame(width: size, height: size)
    }
}

/// An app icon with its built-in transparent margin trimmed, clipped to a given corner radius.
struct MiniIcon: View {
    let path: String
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Image(nsImage: IconCache.shared.icon(for: path))
            .resizable()
            .interpolation(.high)
            // macOS icons draw their body in 824 of 1024 points; scale that body to fill the tile.
            .frame(width: size * 1024 / 824, height: size * 1024 / 824)
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
    }
}

struct FolderCell: View {
    let store: LaunchpadStore
    let folder: Folder
    let iconSize: CGFloat
    var highlighted = false
    var isOpen = false
    @State private var hovering = false

    var body: some View {
        VStack(spacing: GridLayout.titleGap) {
            Group {
                // While open, the icon lives on as the panel; leave its slot empty.
                if isOpen {
                    Color.clear.frame(width: iconSize, height: iconSize)
                } else {
                    FolderIcon(store: store, folder: folder, size: iconSize)
                }
            }
            .scaleEffect(highlighted ? 1.15 : (hovering ? 1.05 : 1))
            .frame(width: iconSize, height: iconSize)
            Text(folder.name)
                .font(.system(size: GridLayout.fontSize, weight: .regular))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 1.5, y: 1)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity)
                .frame(height: GridLayout.titleHeight(GridLayout.fontSize))
        }
        .padding(2)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .animation(.spring(duration: 0.25), value: highlighted)
    }
}

// MARK: - Folder overlay

struct FolderOverlay: View {
    let store: LaunchpadStore
    let folder: Folder
    let layout: GridLayout
    @FocusState private var nameFocused: Bool
    @State private var addingApps = false

    private static func columnCount(_ folder: Folder, layout: GridLayout) -> Int {
        let count = max(folder.apps.count, 1)
        let maximum = max(3, min(6, layout.columns - 1))
        return min(count, min(maximum, max(3, Int(Double(count).squareRoot().rounded(.up)))))
    }

    static func width(for folder: Folder, layout: GridLayout, addingApps: Bool = false) -> CGFloat {
        let grid = CGFloat(columnCount(folder, layout: layout)) * min(layout.cell.width, 150)
        return min(max(grid + 60, addingApps ? 600 : 420), layout.gridSize.width + 160)
    }

    var body: some View {
        let columns = Self.columnCount(folder, layout: layout)
        let cell = CGSize(width: min(layout.cell.width, 150), height: min(layout.cell.height, 150))
        let totalRows = (folder.apps.count + columns - 1) / columns
        let visibleRows = max(1, min(totalRows, Int(layout.gridSize.height * 0.7 / cell.height)))
        VStack(spacing: 18) {
            TextField(L("Folder Name"), text: Binding(
                get: { folder.name },
                set: { name in store.updateFolder(folder.id) { $0.name = name } }
            ))
            .textFieldStyle(.plain)
            .multilineTextAlignment(.center)
            .font(.system(size: 24, weight: .regular))
            .foregroundStyle(.white)
            .focused($nameFocused)
            .frame(maxWidth: 360)
            .overlay(alignment: .trailing) {
                Button { withAnimation(.spring(duration: 0.3)) { addingApps.toggle() } } label: {
                    Image(systemName: addingApps ? "checkmark" : "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .launchpadGlass(.regular.interactive(), in: .circle)
                .help(addingApps ? L("Done Adding") : L("Add Apps"))
                .offset(x: 44)
            }

            if addingApps {
                AddAppsPicker(store: store, folderID: folder.id) {
                    withAnimation(.spring(duration: 0.3)) { addingApps = false }
                }
                .transition(.opacity)
            } else if folder.apps.isEmpty {
                Text(L("Drag apps here, or click + to add some."))
                    .foregroundStyle(.secondary)
                    .frame(height: 80)
            }

            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell.width), spacing: 0), count: columns), spacing: 0) {
                    ForEach(folder.apps, id: \.self) { path in
                        if let app = store.apps[path] {
                            let size = min(layout.iconSize, cell.width * 0.7)
                            AppCell(app: app, iconSize: size)
                                .wiggle(store.isEditing && store.drag?.id != path, seed: path)
                                .opacity(store.drag?.id == path ? 0 : 1)
                                .frame(width: cell.width, height: cell.height)
                                .overlay { if store.drag?.id == path { LandingSlot(iconSize: size) } }
                                .contentShape(Rectangle())
                                .onTapGesture { if !store.isEditing { store.launch(app) } }
                                .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                                    withAnimation(.spring(duration: 0.3)) { store.isEditing = true }
                                })
                                .arrangeGesture(store, id: path, source: .folder(folder.id), iconSize: size)
                                .reportsFrame(LaunchpadStore.frameKey(path, inFolder: true), to: store)
                                .contextMenu { AppMenu(store: store, app: app, folderID: folder.id) }
                        }
                    }
                }
                .folderDragGrid(store: store, columns: columns, cell: cell)
            }
            .scrollIndicators(.never)
            .frame(height: CGFloat(visibleRows) * cell.height)
            .folderDragViewport(store: store)
        }
        .padding(30)
        .frame(width: Self.width(for: folder, layout: layout, addingApps: addingApps))
        .background {
            Color.clear
                .launchpadGlass(.regular, in: .rect(cornerRadius: 40, style: .continuous))
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(launchpadSpace)) } action: { store.folderPanelFrame = $0 }
        .onDisappear { if store.openFolderID == nil { store.folderPanelFrame = .zero } }
        .environment(\.colorScheme, .dark)
        .onChange(of: nameFocused) { _, focused in store.editingFolderName = focused }
        .onAppear {
            // A brand-new folder starts with its name selected and the app picker open.
            if folder.name == L("New Folder") && folder.apps.count <= 1 {
                nameFocused = true
                addingApps = folder.apps.isEmpty
            }
        }
    }
}

// MARK: - Chrome

struct PageDots: View {
    let store: LaunchpadStore

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<store.pageCount, id: \.self) { page in
                Circle()
                    .fill(.white.opacity(page == store.currentPage ? 0.95 : 0.4))
                    .frame(width: 7, height: 7)
                    .contentShape(Rectangle().inset(by: -6))
                    .onTapGesture {
                        withAnimation(.snappy(duration: 0.32)) { store.goToPage(page) }
                    }
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 2)
    }
}

struct CircleButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .launchpadGlass(.regular.interactive(), in: .circle)
        .help(help)
    }
}

/// A soft outline marking the slot a dragged icon will snap into.
struct LandingSlot: View {
    let iconSize: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: iconSize * 0.225, style: .continuous)
        shape
            .fill(.white.opacity(0.1))
            .overlay(shape.strokeBorder(.white.opacity(0.35), lineWidth: 1.5))
            .frame(width: iconSize * 0.84, height: iconSize * 0.84)
            // Same spot as the icon in a cell (the label sits below it).
            .offset(y: -GridLayout.iconOffset)
            .transition(.opacity)
            .allowsHitTesting(false)
    }
}
