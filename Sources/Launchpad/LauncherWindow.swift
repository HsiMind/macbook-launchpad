import AppKit
import QuartzCore
import SwiftUI
import Carbon.HIToolbox
import UniformTypeIdentifiers

@MainActor @Observable
private final class GridPresentation {
    @ObservationIgnored var amount: CGFloat = 0
    var launchingAppID: String?
}

private struct InteractiveGrid: View {
    let store: LaunchpadStore
    let pinch: GridPresentation

    var body: some View {
        LaunchpadView(store: store)
            .environment(\.launchingAppID, pinch.launchingAppID)
    }
}

final class LauncherPanel: NSPanel {
    weak var searchField: NSTextField?
    weak var dragStore: LaunchpadStore?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Owns the full-screen launcher window: showing, hiding, and keyboard / scroll handling.
@MainActor
final class LauncherController {
    let store: LaunchpadStore
    private let panel: LauncherPanel
    private let gridContainer = NSView()
    private let pinch = GridPresentation()
    private var openingPinch: Bool?
    private var pinchStart: CGFloat = 0
    private let wallpaper = DesktopWallpaper()
    private var monitors: [Any] = []
    private let pageInput = PageInput()
    private var focusCheck: Task<Void, Never>?
    private var focusGeneration = 0
    private var displayLink: CADisplayLink?
    private var activeMotion: (curve: PresentationMotion, start: CFTimeInterval)?
    private var completionFallback: Task<Void, Never>?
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

        // Keep the wallpaper stationary and transform the grid as a single
        // layer tree without invalidating SwiftUI layout on every display tick.
        let root = NSView()
        root.wantsLayer = true
        let background = NSHostingView(rootView: LauncherBackdrop(wallpaper: wallpaper))
        let host = NSHostingView(rootView: InteractiveGrid(store: store, pinch: pinch))
        background.sizingOptions = []
        background.safeAreaRegions = []
        host.sizingOptions = []
        host.safeAreaRegions = []
        for view: NSView in [background, gridContainer, host] {
            view.wantsLayer = true
            view.autoresizingMask = [.width, .height]
        }
        root.addSubview(background)
        root.addSubview(gridContainer)
        gridContainer.addSubview(host)
        panel.dragStore = store
        panel.contentView = root
        if let screen = NSScreen.main { wallpaper.refresh(for: screen) }

        store.cancelPaging = { [weak self] in self?.resetPaging() }
        store.didLaunch = { [weak self] app in
            guard let self, self.presented else { return }
            self.pinch.launchingAppID = app.id
            self.hide()
        }
        store.dismiss = { [weak self] in self?.hide() }
        store.chooseApps = { [weak self] in self?.chooseApps() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(spaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func toggle() { isVisible ? hide() : show() }

    private func resetPaging() {
        pageInput.cancel()
        store.swipeOffset = 0
    }

    private func resetInput() {
        resetPaging()
        store.folderPager.cancelMotion()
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
        if panel.frame != screen.frame { panel.setFrame(screen.frame, display: true) }
        // Keep the Dock and menu bar in their system-selected positions. Only the
        // backdrop extends under them. Derive fresh insets when changing screens.
        let frame = screen.frame, visible = screen.visibleFrame, safe = screen.safeAreaInsets
        let insets = EdgeInsets(
            top: max(safe.top, frame.maxY - visible.maxY),
            leading: max(safe.left, visible.minX - frame.minX),
            bottom: max(safe.bottom, visible.minY - frame.minY),
            trailing: max(safe.right, frame.maxX - visible.maxX))
        if store.screenInsets != insets { store.screenInsets = insets }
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
            stopTransition()
            pinchStart = pinch.amount
            openingPinch = opening
            panel.ignoresMouseEvents = true
        case .progress(let value):
            guard let opening = openingPinch else { return }
            present(PresentationMotion.interactive(from: pinchStart, opening: opening, progress: value))
        case .ended(let commit):
            guard let opening = openingPinch else { return }
            openingPinch = nil
            panel.ignoresMouseEvents = false
            if opening == commit {
                if opening { activatePanel() }
                settle(opening: true)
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
        stopTransition()
        hiding = false
        pinch.launchingAppID = nil
        resetInput()
        fit(to: screen)

        store.query = ""
        store.openFolderID = nil
        store.showingOrganizer = false
        store.clearUndo()
        store.swipeOffset = 0
        store.refreshInBackground()

        openingPinch = nil
        panel.ignoresMouseEvents = interactive
        if interactive {
            present(0)
            panel.orderFrontRegardless()
            return
        }
        if !panel.isVisible { present(0) }
        activatePanel()
        settle(opening: true)
    }

    private func present(_ amount: CGFloat) {
        pinch.amount = min(1, max(0, amount))
        let scale = PresentationMotion.scale(pinch.amount,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            launching: pinch.launchingAppID != nil)
        let bounds = gridContainer.bounds
        let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
            tx: bounds.midX * (1 - scale), ty: bounds.midY * (1 - scale))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gridContainer.layer?.sublayerTransform = CATransform3DMakeAffineTransform(transform)
        CATransaction.commit()
        panel.alphaValue = pinch.amount
    }

    private func settle(opening: Bool) {
        stopTransition()
        let motion = PresentationMotion(from: pinch.amount, opening: opening,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            launching: pinch.launchingAppID != nil)
        guard motion.duration > 0, let screen = panel.screen else {
            present(motion.target)
            if !opening { finishHiding() }
            return
        }
        activeMotion = (motion, CACurrentMediaTime())
        let link = screen.displayLink(target: self, selector: #selector(drawTransition(_:)))
        // Request the current display’s full cadence only during the transition.
        let peak = Float(screen.maximumFramesPerSecond)
        if peak > 60 {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: peak, preferred: peak)
        }
        displayLink = link
        link.add(to: .main, forMode: .common)
        // A disconnected or sleeping display may stop delivering frames mid-close.
        completionFallback = Task { [weak self] in
            try? await Task.sleep(for: .seconds(motion.duration + 0.1))
            guard !Task.isCancelled else { return }
            self?.completeTransition()
        }
    }

    @objc private func drawTransition(_ link: CADisplayLink) {
        guard link === displayLink, let activeMotion else { return }
        let elapsed = link.targetTimestamp - activeMotion.start
        if elapsed >= activeMotion.curve.duration {
            completeTransition()
        } else {
            present(activeMotion.curve.value(at: elapsed))
        }
    }

    private func completeTransition() {
        guard let activeMotion else { return }
        stopTransition()
        present(activeMotion.curve.target)
        if activeMotion.curve.target == 0 { finishHiding() }
    }

    private func stopTransition() {
        displayLink?.invalidate()
        displayLink = nil
        activeMotion = nil
        completionFallback?.cancel()
        completionFallback = nil
    }

    func hide() {
        guard panel.isVisible, !hiding else { return }
        openingPinch = nil
        panel.ignoresMouseEvents = true
        hiding = true
        focusCheck?.cancel()
        removeMonitors()
        resetInput()
        if pinch.launchingAppID == nil { store.closeFolder() }
        settle(opening: false)
    }

    private func finishHiding() {
        guard hiding else { return }
        panel.orderOut(nil)
        pinch.launchingAppID = nil
        store.closeFolder()
        hiding = false
        if NSApp.isActive && !NSApp.windows.contains(where: { $0.isVisible && $0 !== panel && $0.level == .normal }) {
            NSApp.hide(nil)
        }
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
            guard let self, event.window === self.panel, !self.store.editingFolderName, !self.store.showingOrganizer else { return event }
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
        // During composition the IME owns Return, Escape, Space and arrow keys.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        // Let the modal sheet handle Return, Tab and text editing without paging or launching.
        if store.showingOrganizer && event.keyCode != kVK_Escape { return false }
        if panel.searchField?.currentEditor() != nil,
           !event.modifierFlags.intersection([.command, .option, .shift]).isEmpty,
           [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow].contains(Int(event.keyCode)) {
            return false
        }
        let searching = !store.query.isEmpty
        let columns = store.gridColumns
        // Leave Control-arrow shortcuts to macOS Spaces and Mission Control.
        if event.modifierFlags.contains(.control),
           [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow].contains(Int(event.keyCode)) {
            return false
        }
        if store.openFolderID != nil, [kVK_LeftArrow, kVK_RightArrow].contains(Int(event.keyCode)) {
            guard !store.editingFolderName, !(panel.firstResponder is NSText) else { return false }
            if store.drag == nil { store.folderPager.step(Int(event.keyCode) == kVK_LeftArrow ? -1 : 1) }
            return true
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
            finishSwipe(-1)
            return true
        case kVK_RightArrow where !searching && !store.editingFolderName:
            finishSwipe(1)
            return true
        case kVK_LeftArrow where searching: return moveSelection(-1)
        case kVK_RightArrow where searching: return moveSelection(1)
        case kVK_UpArrow where searching: return moveSelection(-columns)
        case kVK_DownArrow where searching: return moveSelection(columns)
        case kVK_Tab where searching: return moveSelection(event.modifierFlags.contains(.shift) ? -1 : 1)
        case kVK_Return where searching, kVK_ANSI_KeypadEnter where searching:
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

    /// Route the original first key through AppKit so Chinese composition starts on that key.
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
        guard let field = panel.searchField, panel.makeFirstResponder(field),
              let editor = field.currentEditor() else { return false }
        editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
        return false // the normal keyDown dispatch now reaches the field editor
    }

    private func moveSelection(_ delta: Int) -> Bool {
        let count = store.searchResults.count
        guard count > 0 else { return true }
        store.selection = max(0, min(count - 1, store.selection + delta))
        return true
    }

    private func finishSwipe(_ step: Int) {
        let target = max(0, min(store.pageCount - 1, store.currentPage + step))
        withAnimation(PageInput.animation(from: store.currentPage, to: target)) {
            resetPaging()
            store.goToPage(target)
        }
    }

    private func handleScroll(_ event: NSEvent) -> Bool {
        guard store.drag == nil, openingPinch == nil else { return true }
        if store.openFolderID != nil { return store.folderPager.handleScroll(event) }
        guard store.query.isEmpty, !store.showingOrganizer, store.pageCount > 1 else {
            resetPaging()
            return false
        }
        return pageInput.handle(event, width: panel.frame.width, page: store.currentPage,
                                count: store.pageCount, update: { store.swipeOffset = $0 },
                                finish: { [weak self] in self?.finishSwipe($0) })
    }
}
