import AppKit
import CoreImage
import ImageIO
import SwiftUI

struct WallpaperTone {
    /// Preserve the zero and maximum positions of the Darken slider.
    static func dim(_ percent: Int, brightness: Double) -> Double {
        let base = min(0.7, max(0, Double(percent) / 100))
        let weight = min(1, base / 0.25, (0.7 - base) / 0.25)
        return base + (min(1, max(0, brightness)) - 0.4) * 0.32 * weight
    }
}

struct WallpaperFrame: Sendable {
    let image: CGImage
    let brightness: Double
    let isOpaque: Bool
}

/// Serialise expensive work and retain only the last rendered still.
actor WallpaperRenderer {
    private struct Key: Equatable {
        let url: URL
        let modified: Date?
        let size: CGSize
        let blur: Int
    }

    private lazy var context = CIContext(options: [.cacheIntermediates: false])
    private let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private var cache: (Key, WallpaperFrame)?

    func render(url: URL, size: CGSize, blur: Int) -> WallpaperFrame? {
        guard !Task.isCancelled, size.width > 0, size.height > 0 else { return nil }
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let key = Key(url: url, modified: modified, size: size, blur: blur)
        if modified != nil, let cache, cache.0 == key { return cache.1 }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: blur >= 12 ? 960 : 2560
        ]
        guard let still = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              !Task.isCancelled else { return nil }
        let input = CIImage(cgImage: still)
        let extent = input.extent
        let scale = min(extent.width / size.width, extent.height / size.height)
        let crop = CGRect(x: (extent.width - size.width * scale) / 2,
                          y: (extent.height - size.height * scale) / 2,
                          width: size.width * scale, height: size.height * scale).integral.intersection(extent)
        let average = input.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: crop)])
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(average, toBitmap: &pixel, rowBytes: 4,
                       bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: space)
        let brightness = (0.2126 * Double(pixel[0]) + 0.7152 * Double(pixel[1]) + 0.0722 * Double(pixel[2])) / 255
        let image: CGImage
        if blur > 0 {
            // Clamp before blurring to avoid transparent borders. Bake the color lift once.
            let result = input.clampedToExtent()
                .applyingGaussianBlur(sigma: CGFloat(blur) * scale)
                .cropped(to: crop)
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.10])
            guard !Task.isCancelled,
                  let output = context.createCGImage(result, from: crop, format: .RGBA8, colorSpace: space)
            else { return nil }
            image = output
        } else {
            image = still
        }
        // CI's RGBA output always has an alpha channel. Clamping the source
        // before blur preserves opacity, so check the original thumbnail.
        let opaque: [CGImageAlphaInfo] = [.none, .noneSkipFirst, .noneSkipLast]
        let frame = WallpaperFrame(image: image, brightness: brightness,
                                   isOpaque: opaque.contains(still.alphaInfo))
        cache = (key, frame)
        return frame
    }
}

@MainActor @Observable
final class DesktopWallpaper {
    private var frame: WallpaperFrame?
    var image: CGImage? { frame?.image }
    var isOpaque: Bool { frame?.isOpaque == true }
    var brightness: Double { frame?.brightness ?? 0.4 }
    private var source: URL?
    private var size: CGSize = .zero
    private let renderer = WallpaperRenderer()
    private struct Request: Equatable {
        let url: URL
        let size: CGSize
        let blur: Int
    }
    private var pending: Request?
    private var load: Task<Void, Never>?

    func refresh(for screen: NSScreen) {
        let url = NSWorkspace.shared.desktopImageURL(for: screen)
        if source != url {
            source = url
            frame = nil
        }
        size = screen.frame.size
        updateBlur(Preferences.shared.backgroundBlur)
    }

    func updateBlur(_ blur: Int, debounce: Bool = false) {
        let request = source.flatMap { $0.isFileURL ? Request(url: $0, size: size, blur: blur) : nil }
        // Opening during the initial render can otherwise discard a decoded
        // thumbnail and start the same blur again. Recheck mtime after completion.
        guard pending != request else { return }
        load?.cancel()
        pending = request
        guard let request else { load = nil; return }
        load = Task {
            if debounce { try? await Task.sleep(for: .milliseconds(90)) }
            guard !Task.isCancelled else { return }
            let result = await renderer.render(url: request.url, size: request.size, blur: request.blur)
            guard !Task.isCancelled else { return }
            pending = nil
            load = nil
            guard frame?.image !== result?.image else { return }
            frame = result
        }
    }
}

struct LauncherBackdrop: View {
    let wallpaper: DesktopWallpaper
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let prefs = Preferences.shared
        GeometryReader { geo in
            ZStack {
                if reduceTransparency {
                    Color(red: 0.13, green: 0.16, blue: 0.21)
                } else {
                    // Keep the fallback behind the initial fade, then remove
                    // it entirely for opaque wallpapers. Transparent PNGs
                    // still need this layer under their translucent pixels.
                    if !wallpaper.isOpaque {
                        LinearGradient(colors: [Color(red: 0.32, green: 0.46, blue: 0.62),
                                                Color(red: 0.16, green: 0.18, blue: 0.32)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                            .zIndex(-1)
                            .transition(reduceMotion ? .identity : .asymmetric(
                                insertion: .identity,
                                removal: .opacity.animation(.linear(duration: 0).delay(0.16))))
                    }
                    if let image = wallpaper.image {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                    }
                    Color.black.opacity(WallpaperTone.dim(prefs.backgroundDim, brightness: wallpaper.brightness))
                    LinearGradient(colors: [.white.opacity(0.045), .clear, .black.opacity(0.085)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: wallpaper.image != nil)
        }
        .onChange(of: prefs.backgroundBlur) { _, radius in wallpaper.updateBlur(radius, debounce: true) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
