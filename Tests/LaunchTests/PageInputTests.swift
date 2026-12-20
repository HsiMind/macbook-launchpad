import Foundation
import Testing
@testable import Launchpad

@MainActor @Test func discreteWheelReversalIsImmediate() {
    let wheel = PageInput()
    #expect(wheel.notch(-1, time: 0) == 1)
    #expect(wheel.notch(-2, time: 0.04) == 0)
    #expect(wheel.notch(1, time: 0.05) == -1)
    #expect(wheel.notch(1, time: 0.30) == -1)
}

@Test func reversingAFlickCancelsOldVelocity() {
    var motion = PageMotion()
    for i in 0..<6 { motion.sample(dx: -19, dy: 0, time: Double(i) * 0.009) }
    motion.sample(dx: 10, dy: 0, time: 0.055)
    #expect(motion.step(width: 1440, at: 0.06) == 0)
}

@Test func resistanceIsBoundedOnLargeDisplays() {
    var motion = PageMotion()
    motion.sample(dx: 6000, dy: 0, time: 1)
    #expect(motion.offset(width: 3840, page: 0, count: 3) < 150)
    #expect(motion.step(width: 3840, at: 2) == -1)
}
