import Foundation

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
        let instant = (horizontal ? dx : dy) / max(dt, 1.0 / 240)
        let weight = 1 - exp(-dt / 0.032)
        speed += (instant - speed) * weight
    }

    func offset(width: CGFloat, page: Int, count: Int) -> CGFloat {
        let edge = distance > 0 ? page == 0 : page >= count - 1
        let limit = max(1, width * 0.13)
        if edge { return distance * 0.48 / (1 + abs(distance) * 0.48 / limit) }
        return min(width, max(-width, distance))
    }

    func step(width: CGFloat, at time: TimeInterval) -> Int {
        guard width > 0, abs(distance) >= 12 else { return 0 }
        let velocity = time - (last ?? time) < 0.085 ? speed : 0
        let projected = distance + max(-width * 0.32, min(width * 0.32, velocity * 0.16))
        guard projected * distance > 0, abs(projected) >= min(width * 0.15, 215) else { return 0 }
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
