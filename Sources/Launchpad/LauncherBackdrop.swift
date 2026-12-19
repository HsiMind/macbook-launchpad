import AppKit
import ImageIO
import SwiftUI

/// One decoded wallpaper at a time. Never capture other windows or require screen recording.
@MainActor @Observable
final class DesktopWallpaper {
    private(set) var image: CGImage?
    private var source: URL?
    private var modified: Date?
    private var load: Task<Void, Never>?

    func refresh(for screen: NSScreen) {
        load?.cancel()
        let url = NSWorkspace.shared.desktopImageURL(for: screen)
        if source != url {
            source = url
            image = nil
            modified = nil
        }
        guard let url, url.isFileURL else { return }
        let cachedDate = modified
        load = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> (CGImage?, Date?) in
                let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                if let date, date == cachedDate { return (nil, date) }
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return (nil, nil) }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2560
                ]
                return (CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary), date)
            }.value
            guard !Task.isCancelled else { return }
            if let date = result.1, date == cachedDate { return }
            image = result.0
            modified = image == nil ? nil : result.1
        }
    }
}

struct LauncherBackdrop: View {
    let wallpaper: DesktopWallpaper
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let prefs = Preferences.shared
        let radius = CGFloat(prefs.backgroundBlur)
        GeometryReader { geo in
            ZStack {
                Color(red: 0.13, green: 0.16, blue: 0.21)
                if !reduceTransparency {
                    // Some animated wallpapers expose a directory or movie instead of a still.
                    LinearGradient(colors: [Color(red: 0.32, green: 0.46, blue: 0.62),
                                            Color(red: 0.16, green: 0.18, blue: 0.32)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    if let image = wallpaper.image {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .blur(radius: radius, opaque: true)
                    }
                    Color.black.opacity(Double(prefs.backgroundDim) / 100)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: wallpaper.image != nil)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
