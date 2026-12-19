import AppKit
import Carbon.HIToolbox
import MultitouchBridge

/// System-wide keyboard shortcut via Carbon (needs no Accessibility permission).
@MainActor
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &spec, context, &handlerRef)
    }

    func register(_ combo: HotKeyCombo) {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        let id = EventHotKeyID(signature: OSType(0x4C4E_4348), id: 1) // 'LNCH'
        let status = RegisterEventHotKey(combo.keyCode, combo.carbonModifiers, id, GetApplicationEventTarget(), 0, &ref)
        if status != noErr { NSLog("Hot key registration failed: \(status)") }
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }
}

/// Polls the pointer position; fires when it rests in the chosen screen corner.
@MainActor
final class HotCorner {
    private var timer: Timer?
    private var enteredAt: Date?
    private var fired = false
    private let action: () -> Void

    init(action: @escaping () -> Void) { self.action = action }

    func update(_ corner: ScreenCorner) {
        timer?.invalidate()
        timer = nil
        guard corner != .none else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(corner) }
        }
    }

    private func tick(_ corner: ScreenCorner) {
        let p = NSEvent.mouseLocation
        let inCorner = NSScreen.screens.contains { screen in
            let f = screen.frame, slop: CGFloat = 3
            let left = p.x <= f.minX + slop, right = p.x >= f.maxX - slop
            let bottom = p.y <= f.minY + slop, top = p.y >= f.maxY - slop
            guard f.insetBy(dx: -1, dy: -1).contains(p) else { return false }
            switch corner {
            case .topLeft: return top && left
            case .topRight: return top && right
            case .bottomLeft: return bottom && left
            case .bottomRight: return bottom && right
            case .none: return false
            }
        }
        guard inCorner else { enteredAt = nil; fired = false; return }
        if enteredAt == nil { enteredAt = Date() }
        if !fired, let start = enteredAt, Date().timeIntervalSince(start) > 0.12 {
            fired = true
            action()
        }
    }
}

/// Serialize device callbacks, and drop queued events from previous registrations.
final class PinchDetector: @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var shared: PinchDetector?
    private var motion: PinchMotion
    private let action: @MainActor (PinchMotion.Event) -> Void

    private init(fingers: Int, action: @escaping @MainActor (PinchMotion.Event) -> Void) {
        motion = PinchMotion(fingers: fingers)
        self.action = action
    }

    static func start(fingers: Int, action: @escaping @MainActor (PinchMotion.Event) -> Void) -> Int {
        stop()
        lock.withLock { shared = PinchDetector(fingers: fingers, action: action) }
        return Int(mtb_start { count, xs, ys, ids, timestamp in
            guard let xs, let ys, let ids else { return }
            PinchDetector.lock.withLock {
                guard let detector = PinchDetector.shared else { return }
                let events: [PinchMotion.Event]
                if count == detector.motion.fingers {
                    var points: [Int32: CGPoint] = [:]
                    for i in 0..<Int(count) {
                        points[ids[i]] = CGPoint(x: CGFloat(xs[i]), y: CGFloat(ys[i]))
                    }
                    events = detector.motion.update(points, time: timestamp)
                } else {
                    events = detector.motion.contactChange(count: Int(count))
                }
                guard !events.isEmpty else { return }
                DispatchQueue.main.async {
                    guard PinchDetector.lock.withLock({ PinchDetector.shared === detector }) else { return }
                    for event in events { detector.action(event) }
                }
            }
        })
    }

    static func stop() {
        lock.withLock { shared = nil }
        mtb_stop()
    }
}
