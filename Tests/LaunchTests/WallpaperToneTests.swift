import Foundation
import CoreGraphics
import Testing
@testable import Launchpad

@Test func adaptiveWallpaperDimming() {
    #expect(WallpaperTone.dim(25, brightness: 0) < 0.25)
    #expect(WallpaperTone.dim(25, brightness: 1) > 0.4)
    for brightness in [0.0, 0.4, 1.0] {
        #expect(WallpaperTone.dim(0, brightness: brightness) == 0)
        #expect(WallpaperTone.dim(70, brightness: brightness) == 0.7)
        for i in 1...70 {
            #expect(WallpaperTone.dim(i, brightness: brightness) > WallpaperTone.dim(i - 1, brightness: brightness))
        }
    }
}

@Test func wallpaperRenderAndCache() async throws {
    let renderer = WallpaperRenderer()
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Launch.png")
    let size = CGSize(width: 1600, height: 900)
    let first = await renderer.render(url: url, size: size, blur: 32)
    let frame = try #require(first)
    #expect(frame.image.width <= 960)
    #expect(abs(Double(frame.image.width) / Double(frame.image.height) - 16.0 / 9) < 0.01)
    #expect((0...1).contains(frame.brightness))
    let cached = await renderer.render(url: url, size: size, blur: 32)
    #expect(cached?.image === frame.image)
    let sharp = await renderer.render(url: url, size: size, blur: 0)
    #expect(sharp != nil && sharp?.image !== frame.image)
}
