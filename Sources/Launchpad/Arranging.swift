import SwiftUI

/// The icon being dragged: where it came from, where the pointer is, and where the icon sits relative to it.
struct DragState: Equatable {
    enum Source: Equatable {
        case grid
        case folder(UUID)
    }

    var id: String              // top-level entry id, or the app path when dragging inside a folder
    var source: Source
    var grabOffset: CGSize      // icon center minus pointer
    var iconSize: CGFloat
}

/// The pointer during a drag. Kept apart from the store's other state so that moving the mouse only
/// re-renders the floating icon, never the grid.
@MainActor @Observable
final class DragPointer {
    var location: CGPoint = .zero   // in the "launchpad" coordinate space
    var absorbing = false
    var magnet: CGPoint?
    var settling = false            // true while the icon glides into its final slot
}

/// Coordinate space shared by the drag gesture, cell frames and the floating icon.
let launchpadSpace = "launchpad"

// MARK: - Drag engine

extension LaunchpadStore {

    /// Derive grid cells on demand instead of observing every icon during a swipe.
    func cellFrame(_ id: String, inFolder: Bool) -> CGRect? {
        if inFolder {
            guard let index = openFolder?.apps.firstIndex(of: id) else { return nil }
            let local = index - folderPager.page * folderGeometry.columns * folderGeometry.rows
            let frame = folderGeometry.frame(local: local)
            return frame.isEmpty ? nil : frame
        }
        if let index = index(of: id), let grid = pageGridFrames[index / perPage], !grid.isEmpty {
            let local = index % perPage
            let width = grid.width / CGFloat(gridColumns)
            let height = grid.height / CGFloat(gridRows)
            return CGRect(x: grid.minX + CGFloat(local % gridColumns) * width,
                          y: grid.minY + CGFloat(local / gridColumns) * height,
                          width: width, height: height)
        }
        return nil
    }

    /// Center of the icon inside a cell (the label sits below it).
    static func iconCenter(in frame: CGRect, iconSize: CGFloat) -> CGPoint {
        let labelBlock = GridLayout.iconOffset * 2
        return CGPoint(x: frame.midX, y: frame.midY - labelBlock / 2)
    }

    func beginDrag(_ id: String, source: DragState.Source, at start: CGPoint, iconSize: CGFloat) {
        guard drag == nil, !suppressDragUntilMouseDown else { return }
        cancelPaging?()
        dragOrigin = (entries, currentPage)
        dragStartFolder = openFolderID
        folderEntryPoint = nil
        pointer.absorbing = false
        pointer.magnet = nil
        crossedPage = false
        settleToken += 1
        let inFolder = source != .grid
        dragFolderPage = inFolder ? folderPager.page : nil
        let frame = cellFrame(id, inFolder: inFolder) ?? CGRect(origin: start, size: .zero)
        let center = frame.isEmpty ? start : Self.iconCenter(in: frame, iconSize: iconSize)
        folderTargetID = nil
        pointer.location = start
        pointer.settling = false
        drag = DragState(id: id, source: source,
                         grabOffset: CGSize(width: center.x - start.x, height: center.y - start.y), iconSize: iconSize)
        // A scrolled LazyVGrid may recycle the view that started the gesture.
        if inFolder { folderPager.cancelMotion(); followMouseUntilRelease() }
        if !isEditing { withAnimation(dragAnimation(0.24)) { isEditing = true } }
    }

    func updateDrag(to point: CGPoint) {
        guard let current = drag, !pointer.settling else { return }
        pointer.location = point

        switch current.source {
        case .folder(let folderID):
            // An edge folder can open far from the cursor. Give the user a corridor
            // to enter it before treating motion outside as a request to pull back out.
            if let entry = folderEntryPoint {
                guard !folderPanelFrame.isEmpty else { return }
                if !folderPanelFrame.contains(point) {
                    let center = CGPoint(x: folderPanelFrame.midX, y: folderPanelFrame.midY)
                    let away = hypot(point.x - center.x, point.y - center.y)
                    guard away > hypot(entry.x - center.x, entry.y - center.y) + 48 else { return }
                }
                folderEntryPoint = nil
            }
            // Leaving the panel pulls the app out onto the grid and closes the folder, like the original.
            if folderPanelFrame != .zero, !folderPanelFrame.insetBy(dx: -16, dy: -16).contains(point) {
                cancelPending()
                withAnimation(dragAnimation(0.27)) {
                    removeFromFolder(folderID, app: current.id)
                    closeFolder()
                }
                drag?.source = .grid
                crossedPage = true // resolve a quick drop against the outer grid
                updateDrag(to: point)
                return
            }
            guard let folder = openFolder, folder.id == folderID else { cancelPending(); return }
            let direction = folderGeometry.edge(at: point, page: folderPager.page, count: folderPager.count)
            if direction != 0 {
                schedule("folderEdge:\(direction)", after: 0.36, repeatDelay: 0.65) { [weak self] in
                    guard let self, self.openFolderID == folderID else { return }
                    let pager = self.folderPager
                    let point = self.pointer.location
                    guard self.folderGeometry.edge(at: point, page: pager.page, count: pager.count) == direction
                    else { self.cancelPending(); return }
                    pager.step(direction)
                    if let slot = self.folderGeometry.slot(at: point, count: folder.apps.count, page: pager.page) {
                        withAnimation(self.dragAnimation(0.24)) { self.moveInFolder(folderID, app: current.id, to: slot.index) }
                    }
                    if pager.page == 0 || pager.page == pager.count - 1 { self.cancelPending() }
                }
                return
            }
            guard let slot = folderGeometry.slot(at: point, count: folder.apps.count, page: folderPager.page),
                  folder.apps[slot.index] != current.id else { cancelPending(); return }
            schedule("f:\(slot.index)", after: 0.12) { [weak self] in
                withAnimation(self?.dragAnimation(0.24)) { self?.moveInFolder(folderID, app: current.id, to: slot.index) }
            }

        case .grid:
            let direction = DragPaging.direction(x: point.x, width: viewportWidth, page: currentPage, count: pageCount)
            if direction != 0 {
                clearFolderTarget()
                schedule("edge\(direction)", after: 0.36, repeatDelay: 0.65) { [weak self] in
                    guard let self else { return }
                    let step = DragPaging.direction(x: self.pointer.location.x, width: self.viewportWidth,
                                                    page: self.currentPage, count: self.pageCount)
                    guard step == direction else { self.cancelPending(); return }
                    self.followMouseUntilRelease()
                    self.crossedPage = true
                    withAnimation(PageInput.animation(from: self.currentPage, to: self.currentPage + step)) {
                        self.goToPage(self.currentPage + step)
                    }
                    if self.currentPage == 0 || self.currentPage == self.pageCount - 1 { self.cancelPending() }
                }
                return
            }
            // Give existing folders priority over gap previews. The pointer may
            // be near a corner of the dragged icon, so check its center as well.
            if !current.id.hasPrefix("folder:"), let target = folderDrop(at: point, drag: current) {
                if folderTargetID == LayoutEntry.folder(target.folder).id { return }
                clearFolderTarget()
                let id = LayoutEntry.folder(target.folder).id
                withAnimation(dragAnimation(0.14)) {
                    folderTargetID = id
                    pointer.magnet = target.center
                }
                schedule("open:\(id)", after: 0.72) { [weak self] in
                    self?.enterFolder(target.folder.id, target: id, dragged: current.id)
                }
                return
            }
            guard let slot = slot(at: point) else { cancelPending(); clearFolderTarget(); return }
            let occupant = slot.index < entries.count ? entries[slot.index].id : nil
            guard occupant != current.id else { cancelPending(); clearFolderTarget(); return }

            let center = Self.iconCenter(in: slot.rect, iconSize: current.iconSize)
            let locked = occupant != nil && folderTargetID == occupant
            // A wider exit radius prevents tiny corrections from repeatedly arming the target.
            let radius = min(slot.rect.width, slot.rect.height, current.iconSize * 1.2) * (locked ? 0.48 : 0.36)
            if let occupant, !occupant.hasPrefix("folder:"), !current.id.hasPrefix("folder:"),
               hypot(point.x - center.x, point.y - center.y) <= radius {
                if locked { return }
                clearFolderTarget()
                schedule("merge:\(occupant)", after: 0.30) { [weak self] in
                    guard let self, self.drag?.id == current.id, self.index(of: occupant) == slot.index else { return }
                    withAnimation(self.dragAnimation(0.21)) {
                        self.folderTargetID = occupant
                        self.pointer.magnet = CGPoint(x: center.x + current.iconSize * 0.22, y: center.y)
                    }
                }
            } else {
                clearFolderTarget()
                let index = min(slot.index, entries.count - 1)
                schedule("slot:\(index)", after: occupant?.hasPrefix("folder:") == true ? 0.42 : 0.19) { [weak self] in
                    guard let self else { return }
                    withAnimation(self.dragAnimation(0.24)) { self.moveEntry(current.id, toIndex: index) }
                }
            }
        }
    }

    private func dragAnimation(_ duration: Double) -> Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .spring(duration: duration, bounce: 0.035)
    }

    private func folderDrop(at point: CGPoint, drag: DragState) -> (folder: Folder, center: CGPoint)? {
        let artwork = CGPoint(x: point.x + drag.grabOffset.width, y: point.y + drag.grabOffset.height)
        for location in [point, artwork] {
            guard let hit = slot(at: location), entries.indices.contains(hit.index),
                  let folder = entries[hit.index].folder else { continue }
            let center = Self.iconCenter(in: hit.rect, iconSize: drag.iconSize)
            let margin = folderTargetID == entries[hit.index].id ? 0.49 : 0.42
            let reach = drag.iconSize * 0.76
            if abs(location.x - center.x) <= min(hit.rect.width * margin, reach),
               abs(location.y - center.y) <= min(hit.rect.height * margin, reach) {
                return (folder, center)
            }
        }
        return nil
    }

    private func enterFolder(_ id: UUID, target: String, dragged: String) {
        guard folderTargetID == target, drag?.id == dragged, drag?.source == .grid,
              let current = drag, folderDrop(at: pointer.location, drag: current)?.folder.id == id,
              index(of: dragged) != nil else { return }
        followMouseUntilRelease()
        folderEntryPoint = pointer.location
        withAnimation(dragAnimation(0.32)) {
            clearFolderTarget()
            // All changes are provisional while dragOrigin is present.
            merge(dragged, into: target)
            drag?.source = .folder(id)
            if let position = index(of: target) { goToPage(position / perPage) }
            openFolderID = id
            pendingFolderReveal = id
        }
    }

    func endDrag() {
        cancelPending()
        stopFollowingMouse()
        guard let current = drag, !pointer.settling else { return }
        dragStartFolder = nil
        dragFolderPage = nil
        let entering = folderEntryPoint != nil
        folderEntryPoint = nil
        var landing = cellFrame(current.id, inFolder: current.source != .grid)
        if !entering, case let .folder(id) = current.source, let folder = openFolder, folder.id == id,
           let slot = folderGeometry.slot(at: pointer.location, count: folder.apps.count, page: folderPager.page) {
            // A fast release can precede the delayed reorder preview.
            withAnimation(dragAnimation(0.24)) { moveInFolder(id, app: current.id, to: slot.index) }
            landing = slot.rect
        } else if current.source == .grid, let target = folderTargetID {
            pointer.absorbing = true
            landing = slot(at: pointer.location)?.rect ?? cellFrame(target, inFolder: false)
            withAnimation(dragAnimation(0.25)) { merge(current.id, into: target) }
        } else if current.source == .grid, !entries.isEmpty,
                  let destination = slot(at: pointer.location, clampToPage: crossedPage) {
            // Use the destination's resting geometry, including during a page slide.
            let index = min(entries.count - 1, destination.index)
            withAnimation(dragAnimation(0.24)) { moveEntry(current.id, toIndex: index) }
            landing = destination.rect.offsetBy(
                dx: CGFloat(index % gridColumns - destination.index % gridColumns) * destination.rect.width,
                dy: CGFloat(index / gridColumns - destination.index / gridColumns) * destination.rect.height)
        }
        goToPage(currentPage)
        folderTargetID = nil
        if let origin = dragOrigin { rememberManual(origin.entries) }
        dragOrigin = nil
        save()

        // Glide the floating icon into its slot, then hand over to the real cell.
        guard let landing else { pointer.magnet = nil; drag = nil; return }
        let center = Self.iconCenter(in: landing, iconSize: current.iconSize)
        withAnimation(dragAnimation(0.2)) {
            pointer.magnet = nil
            pointer.settling = true
            pointer.location = CGPoint(x: center.x - current.grabOffset.width, y: center.y - current.grabOffset.height)
        }
        let token = settleToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.settleToken == token, self.pointer.settling else { return }
            self.drag = nil
            self.pointer.settling = false
        }
    }

    func cancelDrag(mouseDown: Bool = NSEvent.pressedMouseButtons & 1 != 0) {
        // A completed drop may still be animating when a new mouse-down arrives.
        if drag != nil && !pointer.settling && mouseDown { suppressDragUntilMouseDown = true }
        settleToken += 1
        if dragOrigin != nil, openFolderID != dragStartFolder { openFolderID = nil }
        restoreDragOrigin()
        dragStartFolder = nil
        folderEntryPoint = nil
        pendingFolderReveal = nil
        pointer.magnet = nil
        pointer.absorbing = false
        if let original = dragFolderPage, openFolderID != nil {
            folderPager.step(original - folderPager.page)
        }
        dragFolderPage = nil
        crossedPage = false
        cancelPending()
        stopFollowingMouse()
        drag = nil
        pointer.settling = false
        folderTargetID = nil
    }

    // MARK: Helpers

    /// Feeds the drag from the window's own mouse events until the button is released.
    private func followMouseUntilRelease() {
        guard mouseFollower == nil else { return }
        mouseFollower = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.drag != nil, let window = event.window as? LauncherPanel,
                      window.dragStore === self, let content = window.contentView else { return }
                // The launchpad space is the full-screen content view with a top-left origin.
                let p = content.convert(event.locationInWindow, from: nil)
                let point = CGPoint(x: p.x, y: content.isFlipped ? p.y : content.bounds.height - p.y)
                self.updateDrag(to: point)
                if event.type == .leftMouseUp { self.endDrag() }
            }
            return event
        }
    }

    private func stopFollowingMouse() {
        if let mouseFollower { NSEvent.removeMonitor(mouseFollower) }
        mouseFollower = nil
    }

    /// The grid slot under a point on the current page: its index in `entries` and its rectangle.
    /// Points a little outside the grid clamp to the nearest edge slot.
    private func slot(at point: CGPoint, clampToPage: Bool = false) -> (index: Int, rect: CGRect)? {
        guard var grid = pageGridFrames[currentPage], grid.width > 0, grid.height > 0 else { return nil }
        if crossedPage { grid.origin.x = (viewportWidth - grid.width) / 2 }
        guard clampToPage || grid.insetBy(dx: -48, dy: -48).contains(point) else { return nil }
        let cellWidth = grid.width / CGFloat(gridColumns), cellHeight = grid.height / CGFloat(gridRows)
        let column = min(max(Int((point.x - grid.minX) / cellWidth), 0), gridColumns - 1)
        let row = min(max(Int((point.y - grid.minY) / cellHeight), 0), gridRows - 1)
        let rect = CGRect(x: grid.minX + CGFloat(column) * cellWidth, y: grid.minY + CGFloat(row) * cellHeight,
                          width: cellWidth, height: cellHeight)
        return (currentPage * perPage + row * gridColumns + column, rect)
    }

    private func clearFolderTarget() {
        if folderTargetID != nil {
            withAnimation(dragAnimation(0.17)) {
                folderTargetID = nil
                pointer.magnet = nil
            }
        }
    }

    /// Runs `action` once the pointer has rested on the same target for `delay`.
    private func schedule(_ key: String, after delay: TimeInterval, repeatDelay: TimeInterval? = nil, _ action: @escaping @MainActor () -> Void) {
        guard pendingKey != key else { return }
        cancelPending()
        pendingKey = key
        func arm(_ wait: TimeInterval) {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.pendingKey == key, self.drag != nil else { return }
                MainActor.assumeIsolated { action() }
                guard self.pendingKey == key else { return }
                if let repeatDelay { arm(repeatDelay) } else { self.pendingKey = nil; self.pendingWork = nil }
            }
            pendingWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
        }
        arm(delay)
    }

    private func cancelPending() {
        pendingWork?.cancel()
        pendingWork = nil
        pendingKey = nil
    }
}

// MARK: - View helpers

extension View {
    /// The drag-to-rearrange gesture shared by grid and folder cells.
    func arrangeGesture(_ store: LaunchpadStore, id: String, source: DragState.Source, iconSize: CGFloat) -> some View {
        gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named(launchpadSpace))
                .onChanged { value in
                    store.beginDrag(id, source: source, at: value.startLocation, iconSize: iconSize)
                    store.updateDrag(to: value.location)
                }
                .onEnded { value in store.updateDrag(to: value.location); store.endDrag() }
        )
    }

    /// The classic Launchpad jiggle while arranging.
    func wiggle(_ active: Bool, seed: String) -> some View {
        modifier(Wiggle(active: active, seed: seed))
    }
}

private struct Wiggle: ViewModifier {
    let active: Bool
    let seed: String

    @Environment(\.accessibilityReduceMotion) private var reduced

    private struct Pose {
        var angle: Double = 0
        var lift: Double = 0
    }

    func body(content: Content) -> some View {
        // Apple's jiggle: a small tilt (about 1.2°) on a roughly half-second cycle, with a slight vertical
        // bob out of step with it. Each icon gets its own period and direction so the grid never moves in
        // lockstep. Keyframes only drive the transform, so nothing is redrawn while it plays.
        let hash = seed.hashValue.magnitude
        let half = 0.23 + Double(hash % 7) * 0.008          // 0.23 to 0.28 s per swing
        let tilt = (hash % 2 == 0 ? 1.0 : -1.0) * 1.2
        let bob = 0.6
        // When inactive the animator rests at the initial (upright) pose, without changing view identity.
        content.keyframeAnimator(initialValue: Pose(), repeating: active && !reduced) { view, pose in
            view
                .rotationEffect(.degrees(pose.angle))
                .offset(y: pose.lift)
        } keyframes: { _ in
            KeyframeTrack(\.angle) {
                CubicKeyframe(tilt, duration: half / 2)
                CubicKeyframe(-tilt, duration: half)
                CubicKeyframe(0, duration: half / 2)
            }
            KeyframeTrack(\.lift) {
                CubicKeyframe(-bob, duration: half * 0.75)
                CubicKeyframe(bob, duration: half)
                CubicKeyframe(0, duration: half * 0.25)
            }
        }
    }
}

/// The lifted icon that follows the pointer.
struct DragGhost: View {
    let store: LaunchpadStore
    let drag: DragState
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let pointer = store.pointer
        let raw = CGPoint(x: pointer.location.x + drag.grabOffset.width, y: pointer.location.y + drag.grabOffset.height)
        let target = pointer.magnet ?? raw
        let center = reduced ? raw : CGPoint(x: raw.x + (target.x - raw.x) * 0.72,
                                             y: raw.y + (target.y - raw.y) * 0.72)
        Group {
            if drag.id.hasPrefix("folder:"), let folder = store.entries.lazy.compactMap(\.folder).first(where: { "folder:" + $0.id.uuidString == drag.id }) {
                FolderIcon(store: store, folder: folder, size: drag.iconSize)
            } else {
                Image(nsImage: IconCache.shared.icon(for: drag.id))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: drag.iconSize, height: drag.iconSize)
            }
        }
        .scaleEffect(reduced ? 1 : (pointer.settling ? (pointer.absorbing ? 0.28 : 1) : (pointer.magnet == nil ? 1.075 : 0.76)))
        .opacity(pointer.settling && pointer.absorbing ? 0 : 1)
        .position(center)
        .allowsHitTesting(false)
    }
}
