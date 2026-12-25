import SwiftUI

struct LaunchpadView: View {
    @Bindable var store: LaunchpadStore
    @State private var searchFocused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dropTargeted = false
    private var prefs: Preferences { .shared }

    // Capture the original cell before the background grid recedes.
    private func folderTransition(_ folder: Folder, layout: GridLayout, viewport: CGSize) -> AnyTransition {
        guard !reduceMotion, let frame = store.folderSourceFrame,
              frame.intersects(CGRect(origin: .zero, size: viewport)) else { return .opacity }
        let center = LaunchpadStore.iconCenter(in: frame, iconSize: layout.iconSize)
        let offset = CGSize(width: center.x - viewport.width / 2, height: center.y - viewport.height / 2)
        let width = FolderLayout(count: folder.apps.count, layout: layout).width
        let scale = min(0.28, max(0.06, layout.iconSize * 0.86 / width))
        return .modifier(active: FolderReveal(origin: offset, initialScale: scale, progress: 0),
                         identity: FolderReveal(origin: offset, initialScale: scale, progress: 1))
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
                        Button(L("Preview and Customize…")) {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { store.showingOrganizer = true }
                        }
                        .disabled(store.isOrganizing)
                        Divider()
                        Button(L("Settings…")) { store.openSettings?() }
                    }

                VStack(spacing: 0) {
                    SearchField(text: $store.query, focused: $searchFocused)
                        .padding(.top, layout.topInset)
                        .frame(height: layout.topInset + 44, alignment: .bottom)

                    ZStack {
                        if store.query.isEmpty {
                            PagedGrid(store: store, layout: layout, width: geo.size.width)
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.018)))
                        } else {
                            SearchResults(store: store, layout: layout)
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.982, anchor: .top)))
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .animation(.easeOut(duration: reduceMotion ? 0.1 : 0.17), value: store.query.isEmpty)

                    PageDots(store: store)
                        .opacity(store.query.isEmpty && store.pageCount > 1 ? 1 : 0)
                        .animation(.easeOut(duration: 0.12), value: store.query.isEmpty)
                        .frame(height: 48)
                        .padding(.bottom, store.screenInsets.bottom)
                }
                .scaleEffect(!reduceMotion && store.openFolderID != nil ? 0.96 : 1)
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
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.975).combined(with: .opacity))
                        .zIndex(3)
                }

                if store.undoEntries != nil && !store.showingOrganizer && store.openFolderID == nil {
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
                    OrganizeControls(store: store)
                    CircleButton(symbol: "gearshape.fill", help: L("Settings")) { store.openSettings?() }
                }
                // Top-right, centered on the search bar's row (field is 34pt tall at the bottom of a 44pt band).
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.trailing, 28 + store.screenInsets.trailing)
                .padding(.top, layout.topInset + 44 - 14 - 20)
                .opacity(store.openFolderID == nil && !store.showingOrganizer ? 1 : 0)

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
                        .spring(duration: store.openFolderID == nil ? 0.21 : 0.255, bounce: 0.025),
                       value: store.openFolderID)
            .onAppear { store.viewportWidth = geo.size.width }
            .onChange(of: geo.size.width) { _, width in store.viewportWidth = width }
        }
        .ignoresSafeArea()
        // The field isn't focused up front, so no caret blinks in the empty bar; typing focuses it
        // (see LauncherController.typeIntoSearch) and clearing the search lets go again.
        .onChange(of: store.openFolderID) { _, id in
            if id != nil { searchFocused = false }
        }
        .onChange(of: store.showingOrganizer) { _, visible in
            if visible { searchFocused = false }
        }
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
    @Binding var focused: Bool
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var active: Bool { focused || !text.isEmpty }

    var body: some View {
        ZStack(alignment: active ? .leading : .center) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                if !active { Text(L("Search")).font(.system(size: 14)) }
            }
            .foregroundStyle(.white.opacity(active || hovering ? 0.95 : 0.82))
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            HStack(spacing: 5) {
                SearchEditor(text: $text, focused: $focused)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, active ? 22 : 0)
                if !text.isEmpty {
                    Button { text = ""; focused = false } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.8))
                            .frame(width: 22, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Clear Search"))
                    .help(L("Clear Search"))
                    .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(width: active && !reduceMotion ? 296 : 260, height: 34)
        .background {
            if reduceTransparency {
                Capsule().fill(Color(white: 0.19))
            } else {
                Color.black.opacity(active ? 0.18 : 0.12)
                    .clipShape(Capsule())
                    .launchpadGlass(.regular, in: .capsule)
            }
        }
        .overlay(Capsule().strokeBorder(.white.opacity(active ? 0.38 : hovering ? 0.26 : 0.14), lineWidth: 1))
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: active)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .environment(\.colorScheme, .dark)
    }
}

struct SearchResults: View {
    let store: LaunchpadStore
    let layout: GridLayout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let results = store.searchResults
        if results.isEmpty && store.preparingSearch {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if results.isEmpty {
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
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(layout.cell.width), spacing: 0), count: layout.columns), spacing: 0) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { index, app in
                            AppCell(app: app, iconSize: layout.iconSize, highlighted: index == store.selection)
                                .frame(width: layout.cell.width, height: layout.cell.height)
                                .contentShape(Rectangle())
                                .onTapGesture { store.launch(app) }
                                .transition(.opacity)
                                .contextMenu { AppMenu(store: store, app: app, folderID: nil) }
                        }
                    }
                    .frame(width: layout.gridSize.width)
                    .padding(.top, 30)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: results.map(\.id))
                }
                .scrollIndicators(.never)
                .onChange(of: store.query) { _, _ in
                    if let first = results.first { proxy.scrollTo(first.id, anchor: .top) }
                }
                .onChange(of: store.selection) { _, index in
                    guard results.indices.contains(index) else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
                        proxy.scrollTo(results[index].id)
                    }
                }
            }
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
            .modifier(SwipeTranslation(store: store))
            .frame(width: width, alignment: .leading)
            .padding(.top, 30)
    }
}

/// Keep high-frequency trackpad updates local to the transform.
private struct SwipeTranslation: ViewModifier {
    let store: LaunchpadStore

    func body(content: Content) -> some View {
        content.offset(x: store.swipeOffset)
    }
}

/// Keep one neighbor on each side ready for a swipe. Only the wrapper tracks the pointer.
private struct PageStrip: View {
    let store: LaunchpadStore
    let layout: GridLayout
    let width: CGFloat

    var body: some View {
        let current = min(store.currentPage, store.pageCount - 1)
        ZStack {
            ForEach(max(0, current - 1)...min(store.pageCount - 1, current + 1), id: \.self) { page in
                PageView(store: store, page: page, entries: Array(store.page(page)), layout: layout)
                    .frame(width: width)
                    .allowsHitTesting(page == current)
                    .accessibilityHidden(page != current)
                    .offset(x: CGFloat(page - current) * width)
                    .transition(.identity)
            }
        }
    }
}

struct PageView: View {
    let store: LaunchpadStore
    let page: Int
    let entries: [LayoutEntry]
    let layout: GridLayout

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A page-wide glass container can sample the foreground miniatures.
        // Keep each glass surface in FolderGlass, behind its own icons.
        cells
            .frame(width: layout.gridSize.width, height: layout.gridSize.height)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(launchpadSpace)) } action: { store.pageGridFrames[page] = $0 }
            .frame(maxHeight: .infinity, alignment: .center)
    }

    private var cells: some View {
        // Identity follows each app across rows. Empty slots still occupy the full grid
        // in the drag engine, but don't require any views or hit-test regions.
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                EntryCell(store: store, entry: entry, layout: layout, page: page)
                    .offset(x: CGFloat(index % layout.columns) * layout.cell.width,
                            y: CGFloat(index / layout.columns) * layout.cell.height)
                    .animation(reduceMotion ? nil : .spring(duration: 0.245, bounce: 0.025), value: index)
                    .transition(.opacity)
            }
        }
    }
}

struct EntryCell: View {
    let store: LaunchpadStore
    let entry: LayoutEntry
    let layout: GridLayout
    let page: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isTarget = store.folderTargetID == entry.id
        let isDragged = store.drag?.id == entry.id
        content(isTarget: isTarget)
            .wiggle(!reduceMotion && store.isEditing && page == store.currentPage &&
                    store.openFolderID == nil && !isDragged && !isTarget, seed: entry.id)
            .opacity(isDragged ? 0 : 1) // the floating copy stands in while dragging
            .frame(width: layout.cell.width, height: layout.cell.height)
            // Where the dragged icon will land when released.
            .overlay { if isDragged && store.folderTargetID == nil { LandingSlot(iconSize: layout.iconSize) } }
            .contentShape(Rectangle())
            .onTapGesture { if !store.isEditing { open() } }
            .modifier(IconHold(store: store))
            .arrangeGesture(store, id: entry.id, source: .grid, iconSize: layout.iconSize)
            .contextMenu { menu }
    }

    @ViewBuilder
    private func content(isTarget: Bool) -> some View {
        switch entry {
        case .app(let path):
            if let app = store.apps[path] {
                AppCell(app: app, iconSize: layout.iconSize, highlighted: false, mergeTarget: isTarget,
                        feedbackEnabled: !store.isEditing && store.drag == nil)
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
            store.openFolderID = folder.id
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

extension EnvironmentValues {
    @Entry var launchingAppID: String? = nil
    @Entry var iconPressed = false
}

/// The cell owns both click and hold. A second recognizer on the image can
/// swallow clicks before they reach the containing cell on macOS.
struct IconHold: ViewModifier {
    let store: LaunchpadStore
    @GestureState private var pressing = false

    func body(content: Content) -> some View {
        content
            .environment(\.iconPressed, pressing)
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5, maximumDistance: 4)
                .updating($pressing) { down, state, _ in state = down }
                .onEnded { _ in
                    withAnimation(.spring(duration: 0.3)) { store.isEditing = true }
                })
    }
}

/// Only transform the artwork. Label layout, drop geometry and hit regions stay fixed.
private struct IconFeedback: ViewModifier {
    let enabled: Bool
    var appID: String?
    @Environment(\.launchingAppID) private var launchingAppID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @Environment(\.iconPressed) private var pressing

    private enum Phase {
        case idle, hover, press, launch

        var scale: CGFloat {
            switch self {
            case .idle: 1
            case .hover: 1.026
            case .press: 0.954
            case .launch: 1.085
            }
        }

        var brightness: Double {
            switch self {
            case .idle: 0
            case .hover: 0.026
            case .press: -0.105
            case .launch: 0.085
            }
        }
    }

    private var phase: Phase {
        if let appID, launchingAppID == appID { return .launch }
        guard enabled, launchingAppID == nil else { return .idle }
        if pressing { return .press }
        return hovering ? .hover : .idle
    }

    func body(content: Content) -> some View {
        let state = phase
        content
            .scaleEffect(reduceMotion ? 1 : state.scale)
            .brightness(state.brightness)
            .animation(enabled ? .easeOut(duration: state == .press ? 0.055 : 0.12) : nil, value: state)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }

    }
}

/// A stationary rim keeps the drop target legible even with reduced motion.
private struct DropRim: View {
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .strokeBorder(.white.opacity(0.74), lineWidth: 1.5)
            .frame(width: size, height: size)
            .transition(reduceMotion ? .opacity : .scale(scale: 0.90).combined(with: .opacity))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct AppCell: View {
    let app: AppInfo
    let iconSize: CGFloat
    var highlighted = false
    var mergeTarget = false
    var feedbackEnabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: GridLayout.titleGap) {
            ZStack {
                if mergeTarget {
                    Color.clear
                        .frame(width: iconSize, height: iconSize)
                        .modifier(FolderGlass(radius: iconSize * 0.24, compact: true))
                        .overlay { DropRim(size: iconSize) }
                        .transition(.opacity)
                }
                Image(nsImage: IconCache.shared.icon(for: app.id))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: iconSize, height: iconSize)
                    .scaleEffect(mergeTarget && !reduceMotion ? 0.60 : 1)
                    .offset(x: mergeTarget && !reduceMotion ? -iconSize * 0.15 : 0)
                    .modifier(IconFeedback(enabled: feedbackEnabled && !mergeTarget, appID: app.id))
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
        .animation(reduceMotion ? .easeOut(duration: 0.10) : .spring(duration: 0.21, bounce: 0.055), value: mergeTarget)
    }
}

/// One material surface per folder, never per miniature or per page.
struct FolderGlass: ViewModifier {
    let radius: CGFloat
    var compact = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let highContrast = contrast == .increased
        content.background {
            ZStack {
                if reduceTransparency {
                    shape.fill(Color(white: compact ? 0.28 : 0.16))
                } else {
                    Color.clear
                        .launchpadGlass(.regular.tint(.black.opacity(compact ? 0.08 : 0.18)), in: shape)
                    shape.fill(LinearGradient(colors: [
                        .white.opacity(compact ? 0.14 : 0.07), .clear,
                        .black.opacity(compact ? 0.05 : 0.11)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                shape.strokeBorder(LinearGradient(colors: [
                    .white.opacity(highContrast ? 0.85 : 0.48),
                    .white.opacity(highContrast ? 0.55 : 0.12)
                ], startPoint: .top, endPoint: .bottom), lineWidth: highContrast ? 1.5 : 1 / scale)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

struct FolderIcon: View {
    let store: LaunchpadStore
    let folder: Folder
    let size: CGFloat
    @Environment(\.displayScale) private var scale

    var body: some View {
        // Snap all three columns to the same pixel pitch, including on non-Retina screens.
        let side = (size * 0.86 * scale).rounded() / scale
        let gap = max(1, (side * 0.043 * scale).rounded()) / scale
        let tile = max(1, ((side * 0.75 - 2 * gap) * scale / 3).rounded()) / scale
        let inset = ((side - 3 * tile - 2 * gap) * scale / 2).rounded() / scale
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(folder.apps.prefix(9).enumerated()), id: \.element) { index, path in
                MiniIcon(path: path, size: tile, radius: tile * 0.245)
                    .offset(x: inset + CGFloat(index % 3) * (tile + gap),
                            y: inset + CGFloat(index / 3) * (tile + gap))
            }
        }
        .frame(width: side, height: side)
        .modifier(FolderGlass(radius: side * 0.24, compact: true))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            .overlay {
                if highlighted && !isOpen { DropRim(size: iconSize * 0.86) }
            }
            .scaleEffect(highlighted && !reduceMotion ? 1.105 : 1)
            .modifier(IconFeedback(enabled: !highlighted && !isOpen && !store.isEditing && store.drag == nil))
            .onHover { inside in
                guard inside, !isOpen, store.drag == nil else { return }
                // Nine thumbnails are already visible. Warm only the rest of the first page.
                for path in folder.apps.dropFirst(9).prefix(9) { _ = IconCache.shared.icon(for: path) }
            }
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
        .animation(reduceMotion ? .easeOut(duration: 0.10) : .spring(duration: 0.21, bounce: 0.055), value: highlighted)
    }
}

// MARK: - Folder overlay

struct FolderOverlay: View {
    let store: LaunchpadStore
    let folder: Folder
    let layout: GridLayout
    @FocusState private var nameFocused: Bool
    @State private var addingApps = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let grid = FolderLayout(count: folder.apps.count, layout: layout)
        let cell = grid.cell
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
            .onSubmit { nameFocused = false }
            .padding(.horizontal, 42)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                Button { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { addingApps.toggle() } } label: {
                    Image(systemName: addingApps ? "checkmark" : "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .launchpadGlass(.regular.interactive(), in: .circle)
                .help(addingApps ? L("Done Adding") : L("Add Apps"))
            }

            if addingApps {
                AddAppsPicker(store: store, folderID: folder.id) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { addingApps = false }
                }
                .transition(.opacity)
            } else if folder.apps.isEmpty {
                Text(L("Drag apps here, or click + to add some."))
                    .foregroundStyle(.secondary)
                    .frame(height: 80)
            } else {
                FolderPages(store: store, pager: store.folderPager, folder: folder, columns: grid.columns, rows: grid.rows, cell: cell) { path in
                    if let app = store.apps[path] {
                        let size = min(layout.iconSize, cell.width * 0.7)
                        AppCell(app: app, iconSize: size, feedbackEnabled: !store.isEditing && store.drag == nil)
                            .wiggle(store.isEditing && store.drag?.id != path, seed: path)
                            .opacity(store.drag?.id == path ? 0 : 1)
                            .frame(width: cell.width, height: cell.height)
                            .overlay { if store.drag?.id == path { LandingSlot(iconSize: size) } }
                            .contentShape(Rectangle())
                            .onTapGesture { if !store.isEditing { store.launch(app) } }
                            .modifier(IconHold(store: store))
                            .arrangeGesture(store, id: path, source: .folder(folder.id), iconSize: size)
                            .contextMenu { AppMenu(store: store, app: app, folderID: folder.id) }
                    }
                }
            }
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 24)
        .frame(width: addingApps ? max(600, grid.width) : grid.width)
        .modifier(FolderGlass(radius: 40))
        .contentShape(.rect(cornerRadius: 40, style: .continuous))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(launchpadSpace)) } action: { frame in
            if store.openFolderID == folder.id { store.folderPanelFrame = frame }
        }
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
                        withAnimation(PageInput.animation(from: store.currentPage, to: page)) { store.goToPage(page) }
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
