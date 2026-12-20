import SwiftUI

/// A physical gesture owns one page. System momentum is not a second gesture.
struct PageMotion {
    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var horizontal: Bool?
    private var last: TimeInterval?
    private var speed: CGFloat = 0
    var distance: CGFloat { horizontal == nil ? 0 : (horizontal == true ? x : y) }

    mutating func sample(dx: CGFloat, dy: CGFloat, time: TimeInterval) {
        x += dx
        y += dy
        if horizontal == nil && max(abs(x), abs(y)) >= 4 { horizontal = abs(x) >= abs(y) }
        defer { last = time }
        guard let horizontal, let previous = last else { return }
        let dt = time - previous
        guard dt > 0, dt < 0.09 else { speed = 0; return }
        let delta = horizontal ? dx : dy
        // A deliberate reversal should not coast in the old direction.
        if delta * speed < 0 && abs(delta) >= 1.5 { speed = 0 }
        let instant = delta / max(dt, 1.0 / 240)
        let weight = 1 - exp(-dt / 0.032)
        speed += (instant - speed) * weight
    }

    func offset(width: CGFloat, page: Int, count: Int) -> CGFloat {
        let edge = distance > 0 ? page == 0 : page >= count - 1
        let limit = max(1, min(150, width * 0.13))
        if edge { return distance * 0.48 / (1 + abs(distance) * 0.48 / limit) }
        return min(width, max(-width, distance))
    }

    func step(width: CGFloat, at time: TimeInterval) -> Int {
        guard width > 0, abs(distance) >= 12 else { return 0 }
        let age = max(0, time - (last ?? time))
        let velocity = speed * min(1, max(0, (0.09 - age) / 0.06))
        let projected = distance + max(-width * 0.32, min(width * 0.32, velocity * 0.16))
        guard projected * distance > 0, abs(projected) >= min(215, max(60, width * 0.15)) else { return 0 }
        return projected < 0 ? 1 : -1
    }
}

enum DragPaging {
    static func direction(x: CGFloat, width: CGFloat, page: Int, count: Int) -> Int {
        guard width > 0 else { return 0 }
        let band = min(64, max(32, width * 0.035))
        if x <= band && page > 0 { return -1 }
        if x >= width - band && page + 1 < count { return 1 }
        return 0
    }
}

/// Shared event handling for the launcher and folder, with independent state per surface.
@MainActor
final class PageInput {
    private var motion = PageMotion()
    private var wheelEnd: Task<Void, Never>?
    private var wheelTime = -Double.infinity
    private var wheelDirection = 0

    static func animation(from page: Int, to target: Int) -> Animation? {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              abs(target - page) <= 1 else { return nil }
        return target == page ? .spring(duration: 0.28, bounce: 0.095)
                              : .spring(duration: 0.34, bounce: 0.035)
    }

    func cancel() {
        wheelEnd?.cancel()
        wheelEnd = nil
        motion = PageMotion()
    }

    func notch(_ delta: CGFloat, time: TimeInterval) -> Int {
        let direction = delta < 0 ? 1 : -1
        guard abs(delta) > 0.5, direction != wheelDirection || time - wheelTime >= 0.22 else { return 0 }
        wheelDirection = direction
        wheelTime = time
        return direction
    }

    func handle(_ event: NSEvent, width: CGFloat, page: Int, count: Int,
                update: (CGFloat) -> Void, finish: @escaping @MainActor (Int) -> Void) -> Bool {
        guard width > 0, count > 1 else { return false }
        guard event.momentumPhase.isEmpty else { return true }
        let phase = event.phase, time = event.timestamp
        if phase.contains(.cancelled) || phase.contains(.ended) {
            finish(phase.contains(.cancelled) ? 0 : motion.step(width: width, at: time))
            return true
        }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas {
            let direction = notch(abs(dx) > abs(dy) ? dx : dy, time: time)
            if direction != 0 { finish(direction) }
            return true
        }
        if phase.contains(.began) { cancel() }
        guard phase.isEmpty || phase.contains(.began) || phase.contains(.changed) else { return true }
        motion.sample(dx: dx, dy: dy, time: time)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            update(motion.offset(width: width, page: page, count: count))
        }
        wheelEnd?.cancel()
        if phase.isEmpty {
            // Phase-less precision wheels have no explicit finger lift.
            wheelEnd = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(85))
                guard !Task.isCancelled, let self else { return }
                finish(self.motion.step(width: width, at: time))
            }
        }
        return true
    }
}
