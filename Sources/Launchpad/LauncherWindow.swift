import AppKit
import SwiftUI
import Carbon.HIToolbox
import UniformTypeIdentifiers

@MainActor @Observable
private final class PinchPresentation {
    var amount: CGFloat = 1
}

private struct InteractiveGrid: View {
    let store: LaunchpadStore
    let pinch: PinchPresentation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LaunchpadView(store: store)
            .scaleEffect(reduceMotion ? 1 : 1 + 0.18 * (1 - pinch.amount))
    }
}

final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Owns the full-screen launcher window: showing, hiding, and keyboard / scroll handling.
@MainActor
final class LauncherController {
    let store: LaunchpadStore
    private let panel: LauncherPanel
    private let pinch = PinchPresentation()
    private var openingPinch: Bool?
    private let wallpaper = DesktopWallpaper()
    private var monitors: [Any] = []
    private var motion = PageMotion()
    private var focusCheck: Task<Void, Never>?
    private var focusGeneration = 0
    private var wheelEnd: Task<Void, Never>?
    private var transition = 0
    private var lastWheelPage = Date.distantPast
    private var hiding = false
    private var optionJiggle = false

    private var presented: Bool { panel.isVisible && !hiding }
    var isVisible: Bool { presented && panel.isOnActiveSpace }

    init(store: LaunchpadStore) {
        self.store = store
        panel = LauncherPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                              backing: .buffered, defer: false)
        // Sit just under the Dock so it stays visible, like the original Launchpad.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        let host = NSHostingView(rootView: InteractiveGrid(store: store, pinch: pinch)
            .background { LauncherBackdrop(wallpaper: wallpaper) })
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host

        store.cancelPaging = { [weak self] in self?.resetPaging() }
        store.dismiss = { [weak self] in self?.hide() }
        store.chooseApps = { [weak self] in self?.chooseApps() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(spaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func toggle() { isVisible ? hide() : show() }

    private func resetPaging() {
        wheelEnd?.cancel()
        motion = PageMotion()
        store.swipeOffset = 0
    }

    private func resetInput() {
        resetPaging()
        optionJiggle = false
        store.cancelDrag()
        store.isEditing = false
    }

    // Spaces can report deactivation before the window changes Spaces. Leave the
    // panel on its desktop instead of fading it while WindowServer slides it away.
    func lostFocus() {
        guard presented else { return }
        resetInput()
        focusCheck?.cancel()
        let generation = focusGeneration
        focusCheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled, let self, generation == self.focusGeneration,
                  self.isVisible, !NSApp.isActive else { return }
            self.hide()
        }
    }

    @objc private func spaceChanged() {
        handlePinch(.ended(commit: false))
        guard presented else { return }
        focusGeneration += 1
        focusCheck?.cancel()
        resetInput()
        if panel.isOnActiveSpace {
            if let screen = panel.screen { wallpaper.refresh(for: screen) }
            panel.makeKey()
        }
    }

    func regainedFocus() {
        focusCheck?.cancel()
        if isVisible { panel.makeKey() }
    }

    /// Sizes the window and the grid for a screen. Called on open and whenever displays change.
    private func fit(to screen: NSScreen) {
        panel.setFrame(screen.frame, display: true)
        // Keep the Dock and menu bar in their system-selected positions. Only the
        // backdrop extends under them. Derive fresh insets when changing screens.
        let frame = screen.frame, visible = screen.visibleFrame, safe = screen.safeAreaInsets
        store.screenInsets = EdgeInsets(
            top: max(safe.top, frame.maxY - visible.maxY),
            leading: max(safe.left, visible.minX - frame.minX),
            bottom: max(safe.bottom, visible.minY - frame.minY),
            trailing: max(safe.right, frame.maxX - visible.maxX))
        wallpaper.refresh(for: screen)
        let grid = GridLayout.fittingGrid(size: screen.frame.size, insets: store.screenInsets)
        store.setGrid(columns: grid.columns, rows: grid.rows)
    }

    @objc private func screensChanged() {
        guard isVisible else { return }
        guard let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first else { hide(); return }
        fit(to: screen)
    }

    func handlePinch(_ event: PinchMotion.Event) {
        switch event {
        case .began(let opening):
            // Keep macOS Show Desktop independent. Reversing an active pinch still works.
            guard opening || Preferences.shared.spreadToClose else { return }
            guard openingPinch == nil, !hiding, opening != isVisible, store.drag == nil,
                  !store.showingOrganizer, store.openFolderID == nil else { return }
            resetPaging()
            if opening {
                show(interactive: true)
                guard panel.isVisible else { return }
            }
            openingPinch = opening
            panel.ignoresMouseEvents = true
        case .progress(let value):
            guard let opening = openingPinch else { return }
            let amount = opening ? value : 1 - value
            pinch.amount = amount
            panel.alphaValue = amount
        case .ended(let commit):
            guard let opening = openingPinch else { return }
            openingPinch = nil
            panel.ignoresMouseEvents = false
            if opening == commit {
                if opening { activatePanel() }
                withAnimation(.spring(duration: 0.24, bounce: 0.04)) { pinch.amount = 1 }
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.15
                    panel.animator().alphaValue = 1
                }
            } else {
                hide()
            }
        }
    }

    private func activatePanel() {
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
        installMonitors()
    }

    func show(interactive: Bool = false) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main ?? NSScreen.screens.first else { return }
        focusCheck?.cancel()
        transition += 1
        hiding = false
        resetInput()
        fit(to: screen)

        store.query = ""
        store.openFolderID = nil
        store.showingOrganizer = false
        store.clearUndo()
        store.swipeOffset = 0
        store.refreshInBackground()

        panel.alphaValue = 0
        openingPinch = nil
        panel.ignoresMouseEvents = interactive
        pinch.amount = interactive ? 0 : 1
        if interactive {
            // A tentative pinch must not steal focus from the current application.
            store.isShown = true
            panel.orderFrontRegardless()
            return
        }
        activatePanel()
        withAnimation(.snappy(duration: 0.3)) { store.isShown = true }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        guard panel.isVisible, !hiding else { return }
        openingPinch = nil
        panel.ignoresMouseEvents = false
        hiding = true
        transition += 1
        let token = transition
        focusCheck?.cancel()
        removeMonitors()
        resetInput()
        store.closeFolder()
        withAnimation(.easeIn(duration: 0.16)) {
            if pinch.amount < 1 { pinch.amount = 0 }
            store.isShown = false
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.hiding, self.transition == token else { return }
                self.panel.orderOut(nil)
                self.hiding = false
                if NSApp.isActive && !NSApp.windows.contains(where: { $0.isVisible && $0 !== self.panel && $0.level == .normal }) {
                    NSApp.hide(nil) // return focus to the previous app
                }
            }
        })
    }

    /// L("Add Application…"): pick apps from anywhere on disk to put on the grid.
    private func chooseApps() {
        let open = NSOpenPanel()
        open.message = L("Choose apps to add to Launch")
        open.prompt = L("Add")
        open.allowedContentTypes = [.applicationBundle]
        open.allowsMultipleSelection = true
        open.treatsFilePackagesAsDirectories = false
        open.directoryURL = URL(fileURLWithPath: NSHomeDirectory() + "/Downloads")
        open.level = NSWindow.Level(rawValue: panel.level.rawValue + 1) // above the full-screen launcher
        open.begin { [weak self] response in
            guard response == .OK, let self else { return }
            withAnimation(.spring(duration: 0.35)) { _ = self.store.addApps(open.urls) }
        }
    }

    // MARK: Event handling

    private func installMonitors() {
        removeMonitors()
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.store.suppressDragUntilMouseDown = false
            return event
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handleKey(event) ? nil : event
        } as Any)
        // Holding Option jiggles the icons, like the original Launchpad.
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self, event.window === self.panel, !self.store.editingFolderName else { return event }
            let option = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option
            if option != self.optionJiggle, self.store.drag == nil {
                self.optionJiggle = option
                withAnimation(.spring(duration: 0.3)) { self.store.isEditing = option }
            }
            return event
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handleScroll(event) ? nil : event
        } as Any)
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let searching = !store.query.isEmpty
        let columns = store.gridColumns
        // Leave Control-arrow shortcuts to macOS Spaces and Mission Control.
        if event.modifierFlags.contains(.control),
           [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow].contains(Int(event.keyCode)) {
            return false
        }
        switch Int(event.keyCode) {
        case kVK_Escape:
            if store.drag != nil { store.cancelDrag() }
            else if store.showingOrganizer { withAnimation(.spring(duration: 0.3)) { store.showingOrganizer = false } }
            else if store.isEditing { withAnimation(.spring(duration: 0.3)) { store.isEditing = false } }
            else if store.openFolderID != nil { withAnimation(.spring(duration: 0.34, bounce: 0.05)) { store.closeFolder() } }
            else if searching { store.query = "" }
            else { hide() }
            return true
        case kVK_LeftArrow where !searching && !store.editingFolderName:
            withAnimation(.snappy(duration: 0.32)) { store.goToPage(store.currentPage - 1) }
            return true
        case kVK_RightArrow where !searching && !store.editingFolderName:
            withAnimation(.snappy(duration: 0.32)) { store.goToPage(store.currentPage + 1) }
            return true
        case kVK_LeftArrow where searching: return moveSelection(-1)
        case kVK_RightArrow where searching: return moveSelection(1)
        case kVK_UpArrow where searching: return moveSelection(-columns)
        case kVK_DownArrow where searching: return moveSelection(columns)
        case kVK_Tab where searching: return moveSelection(event.modifierFlags.contains(.shift) ? -1 : 1)
        case kVK_Return where searching:
            store.launchSelection()
            return true
        case kVK_ANSI_Comma where event.modifierFlags.contains(.command):
            store.openSettings?()
            return true
        case kVK_ANSI_W where event.modifierFlags.contains(.command):
            hide()
            return true
        default:
            return typeIntoSearch(event)
        }
    }

    /// Type-to-search: while the search field isn't focused, typed characters go straight into the query and
    /// the field is asked to take focus, so nothing is lost while focus moves over.
    private func typeIntoSearch(_ event: NSEvent) -> Bool {
        guard !(panel.firstResponder is NSText), // a field is already being edited
              store.openFolderID == nil, !store.showingOrganizer,
              event.modifierFlags.intersection([.command, .control]).isEmpty,
              let chars = event.characters, let first = chars.unicodeScalars.first,
              !(0xF700...0xF8FF).contains(first.value), // arrow / function keys
              !chars.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !(store.query.isEmpty && chars.trimmingCharacters(in: .whitespaces).isEmpty)
        else { return false }
        resetPaging()
        store.query += chars
        store.searchFocusRequest += 1
        return true
    }

    private func moveSelection(_ delta: Int) -> Bool {
        let count = store.searchResults.count
        guard count > 0 else { return true }
        store.selection = max(0, min(count - 1, store.selection + delta))
        return true
    }

    private func finishSwipe(at time: TimeInterval, cancelled: Bool = false) {
        wheelEnd?.cancel()
        let step = cancelled ? 0 : motion.step(width: panel.frame.width, at: time)
        motion = PageMotion()
        let target = max(0, min(store.pageCount - 1, store.currentPage + step))
        let bounce = target == store.currentPage
        let animation: Animation? = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? nil : .spring(duration: bounce ? 0.32 : 0.36, bounce: bounce ? 0.14 : 0.035)
        withAnimation(animation) {
            store.goToPage(target)
            store.swipeOffset = 0
        }
    }

    private func handleScroll(_ event: NSEvent) -> Bool {
        guard store.drag == nil, openingPinch == nil else { return true }
        guard store.query.isEmpty, store.openFolderID == nil, !store.showingOrganizer else {
            if store.swipeOffset != 0 { finishSwipe(at: event.timestamp, cancelled: true) }
            return false
        }
        if event.phase.contains(.cancelled) || event.phase.contains(.ended) {
            finishSwipe(at: event.timestamp, cancelled: event.phase.contains(.cancelled))
            return true
        }
        guard event.momentumPhase.isEmpty else { return true }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        if event.hasPreciseScrollingDeltas {
            if event.phase.contains(.began) { motion = PageMotion() }
            guard event.phase.isEmpty || event.phase.contains(.began) || event.phase.contains(.changed) else { return true }
            motion.sample(dx: dx, dy: dy, time: event.timestamp)
            store.swipeOffset = motion.offset(width: panel.frame.width, page: store.currentPage, count: store.pageCount)
            wheelEnd?.cancel()
            if event.phase.isEmpty {
                // Some precision wheels don't emit a terminal event.
                let time = event.timestamp
                wheelEnd = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(85))
                    guard !Task.isCancelled else { return }
                    self?.finishSwipe(at: time)
                }
            }
            return true
        }
        let delta = abs(dx) > abs(dy) ? dx : dy
        guard abs(delta) > 0.5, Date().timeIntervalSince(lastWheelPage) > 0.26 else { return true }
        lastWheelPage = Date()
        withAnimation(.snappy(duration: 0.3)) { store.goToPage(store.currentPage + (delta < 0 ? 1 : -1)) }
        return true
    }
}
