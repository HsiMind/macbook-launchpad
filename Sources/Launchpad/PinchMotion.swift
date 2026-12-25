import Foundation

/// Positive motion gathers fingers (open), negative motion spreads them (close).
struct PinchMotion {
    enum Event: Equatable {
        case began(opening: Bool)
        case progress(CGFloat)
        case ended(commit: Bool)
    }

    private struct Frame {
        let time: Double
        let center: CGPoint
        let radii: [Int32: CGFloat]
        let radius: CGFloat

        init(points: [Int32: CGPoint], time: Double) {
            self.time = time
            let count = CGFloat(points.count)
            let x = points.values.reduce(0) { $0 + $1.x } / count
            let y = points.values.reduce(0) { $0 + $1.y } / count
            center = CGPoint(x: x, y: y)
            radii = points.mapValues { point in
                let dx = point.x - x, dy = (point.y - y) * 0.7
                return (dx * dx + dy * dy).squareRoot()
            }
            radius = radii.values.reduce(0, +) / count
        }
    }

    let fingers: Int
    private var start: Frame?
    private var opening: Bool?
    private var waitingForLift = false
    private var progress: CGFloat = 0

    init(fingers: Int) { self.fingers = fingers }

    private mutating func finish(commit: Bool, lifted: Bool) -> [Event] {
        let active = opening != nil
        start = nil
        opening = nil
        progress = 0
        waitingForLift = active && !lifted
        return active ? [.ended(commit: commit)] : []
    }

    mutating func contactChange(count: Int) -> [Event] {
        if waitingForLift {
            if count == 0 { waitingForLift = false }
            return []
        }
        // Ordinary scrolling and pointer movement arrive here on every touch frame.
        guard start != nil else { return [] }
        return finish(commit: count < fingers && progress >= 0.5, lifted: count == 0)
    }

    mutating func update(_ points: [Int32: CGPoint], time: Double) -> [Event] {
        if waitingForLift {
            if points.isEmpty { waitingForLift = false }
            return []
        }
        guard points.count == fingers else {
            return contactChange(count: points.count)
        }
        let frame = Frame(points: points, time: time)
        guard let origin = start, origin.radii.keys == frame.radii.keys else {
            if opening != nil { return finish(commit: false, lifted: false) }
            start = frame
            return []
        }
        let drift = hypot(frame.center.x - origin.center.x, (frame.center.y - origin.center.y) * 0.7)
        guard drift < max(0.055, origin.radius * 0.55) else {
            return finish(commit: false, lifted: false)
        }
        let delta = origin.radius - frame.radius
        var events: [Event] = []
        if opening == nil {
            guard time - origin.time < 0.7 else { start = frame; return [] }
            let inward = delta > 0
            guard origin.radius >= (inward ? 0.10 : 0.035),
                  abs(delta) >= max(0.014, origin.radius * 0.12),
                  origin.radii.allSatisfy({ id, radius in
                      let change = radius - frame.radii[id]!
                      return (inward ? change : -change) > radius * 0.035
                  }) else { return [] }
            opening = inward
            events.append(.began(opening: inward))
        }
        let inward = opening == true
        let travel = inward ? max(0.06, origin.radius * 0.52) : max(0.085, origin.radius * 0.8)
        progress = min(1, max(0, ((inward ? delta : -delta) - 0.01) / travel))
        events.append(.progress(progress))
        return events
    }
}
