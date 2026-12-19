import Foundation
import Testing
@testable import Launchpad

private func touches(_ radius: CGFloat, shift: CGFloat = 0, count: Int = 4) -> [Int32: CGPoint] {
    var points: [Int32: CGPoint] = [:]
    for i in 0..<count {
        let angle = CGFloat(i) * 2 * .pi / CGFloat(count)
        points[Int32(i)] = CGPoint(x: 0.5 + shift + radius * cos(angle), y: 0.5 + radius * sin(angle))
    }
    return points
}

@Test func pinchTracksAndReverses() {
    var gesture = PinchMotion(fingers: 4)
    #expect(gesture.update(touches(0.3), time: 0).isEmpty)
    let events = gesture.update(touches(0.22), time: 0.1)
    #expect(events.first == .began(opening: true))
    guard case .progress(let value) = events.last else { Issue.record("Missing progress"); return }
    #expect(value > 0 && value < 1)
    #expect(gesture.update(touches(0.1), time: 0.2) == [.progress(1)])
    #expect(gesture.update(touches(0.3), time: 0.3) == [.progress(0)])
    #expect(gesture.update([:], time: 0.4) == [.ended(commit: false)])
}

@Test func pinchAndSpreadCompleteOnce() {
    for count in [4, 5] {
        var gesture = PinchMotion(fingers: count)
        for inward in [true, false] {
            _ = gesture.update(touches(inward ? 0.3 : 0.1, count: count), time: 0)
            let events = gesture.update(touches(inward ? 0.1 : 0.3, count: count), time: 0.2)
            #expect(events == [.began(opening: inward), .progress(1)])
            #expect(gesture.update(touches(0.15, count: count - 1), time: 0.21) == [.ended(commit: true)])
            #expect(gesture.update([:], time: 0.3).isEmpty)
        }
    }
}

@Test func swipeAndExtraContactDoNotCommit() {
    var gesture = PinchMotion(fingers: 4)
    _ = gesture.update(touches(0.25), time: 0)
    #expect(gesture.update(touches(0.18, shift: 0.2), time: 0.1).isEmpty)
    _ = gesture.update(touches(0.25), time: 0.2)
    _ = gesture.update(touches(0.1), time: 0.3)
    #expect(gesture.update(touches(0.1, count: 5), time: 0.4) == [.ended(commit: false)])
}
