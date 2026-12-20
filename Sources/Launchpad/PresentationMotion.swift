import Foundation

/// A single progress value drives both the window opacity and grid transform.
struct PresentationMotion {
    let start: CGFloat
    let target: CGFloat
    let duration: TimeInterval
    let launching: Bool

    init(from amount: CGFloat, opening: Bool, reduceMotion: Bool, launching: Bool = false) {
        self.launching = launching && !opening && !reduceMotion
        start = min(1, max(0, amount))
        target = opening ? 1 : 0
        let fullDuration = reduceMotion ? 0.12 : (opening ? 0.26 : 0.18)
        duration = fullDuration * sqrt(abs(target - start))
    }

    func value(at elapsed: TimeInterval) -> CGFloat {
        guard elapsed < duration else { return target }
        let remaining = 1 - max(0, elapsed) / duration
        // Keep the selected icon visible long enough for its press to resolve.
        let progress = launching ? 1 - remaining * remaining * (3 - 2 * remaining)
                                 : 1 - remaining * remaining * remaining
        return start + (target - start) * progress
    }

    static func interactive(from start: CGFloat, opening: Bool, progress: CGFloat) -> CGFloat {
        start + ((opening ? 1 : 0) - start) * min(1, max(0, progress))
    }

    static func scale(_ amount: CGFloat, reduceMotion: Bool, launching: Bool = false) -> CGFloat {
        reduceMotion ? 1 : 1 + (launching ? 0.045 : 0.14) * (1 - amount)
    }
}
