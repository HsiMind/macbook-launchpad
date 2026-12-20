import Testing
@testable import Launchpad

@Test func presentationReversal() {
    let opening = PresentationMotion(from: 0, opening: true, reduceMotion: false)
    let halfway = opening.value(at: 0.08)
    let closing = PresentationMotion(from: halfway, opening: false, reduceMotion: false)
    #expect(closing.value(at: 0) == halfway)
    #expect(closing.duration < 0.18)
    #expect(closing.value(at: closing.duration) == 0)
    #expect(opening.value(at: 1) == 1)
    for i in 1...30 {
        let t = Double(i) / 100
        #expect(opening.value(at: t) >= opening.value(at: t - 0.01))
        #expect(closing.value(at: t) <= closing.value(at: t - 0.01))
    }
}

@Test func reducedMotionAndCompletedPinch() {
    #expect(PresentationMotion.scale(0, reduceMotion: true) == 1)
    #expect(PresentationMotion.scale(1, reduceMotion: false) == 1)
    let done = PresentationMotion(from: 1, opening: true, reduceMotion: true)
    #expect(done.duration == 0)
    #expect(done.value(at: 0) == 1)
}

@Test func pinchTakesOverDuringOpening() {
    #expect(PresentationMotion.interactive(from: 0.6, opening: false, progress: 0) == 0.6)
    #expect(PresentationMotion.interactive(from: 0.6, opening: false, progress: 0.5) == 0.3)
    #expect(PresentationMotion.interactive(from: 0.6, opening: false, progress: 1) == 0)
}

@Test func launchingPreservesIconContrastBeforeFading() {
    let launch = PresentationMotion(from: 1, opening: false, reduceMotion: false, launching: true)
    let close = PresentationMotion(from: 1, opening: false, reduceMotion: false)
    #expect(launch.value(at: 0.06) > close.value(at: 0.06))
    #expect(launch.value(at: launch.duration) == 0)
    #expect(PresentationMotion.scale(0.5, reduceMotion: false, launching: true) < PresentationMotion.scale(0.5, reduceMotion: false))
    #expect(PresentationMotion.scale(0.5, reduceMotion: true, launching: true) == 1)
}
