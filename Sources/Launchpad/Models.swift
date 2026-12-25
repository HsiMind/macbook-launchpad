import AppKit
import Observation

/// An installed application found on disk.
struct AppInfo: Identifiable, Hashable {
    let id: String          // absolute path, stable across launches
    let name: String
    let url: URL
    let bundleID: String?
}

struct Folder: Codable, Hashable {
    var id: UUID
    var name: String
    var apps: [String]      // app paths
}

/// One slot in the top-level grid: either an app or a folder of apps.
enum LayoutEntry: Codable, Hashable, Identifiable {
    case app(String)
    case folder(Folder)

    var id: String {
        switch self {
        case .app(let path): path
        case .folder(let folder): "folder:" + folder.id.uuidString
        }
    }

    var folder: Folder? {
        if case .folder(let folder) = self { return folder }
        return nil
    }
}

enum AppScanner {
    static let roots: [String] = [
        "/Applications",
        "/Applications/Utilities",
        "/System/Applications",
        "/System/Applications/Utilities",
        "/System/Library/CoreServices/Applications",
        NSHomeDirectory() + "/Applications",
    ]

    /// Apps that live in the scanned folders but aren't useful to launch.
    static let hidden: Set<String> = [
        "/System/Library/CoreServices/Applications/Archive Utility.app",
        "/System/Library/CoreServices/Applications/Ticket Viewer.app",
        "/System/Library/CoreServices/Applications/Expansion Slot Utility.app",
        "/System/Library/CoreServices/Applications/Wireless Diagnostics.app",
        "/System/Library/CoreServices/Applications/About This Mac.app",
    ]

    /// The app bundle at `url`, wherever it lives on disk. Nil if it isn't an app.
    static func app(at url: URL) -> AppInfo? {
        guard url.pathExtension == "app" else { return nil }
        return app(at: url, path: url.resolvingSymlinksInPath().path, bundle: Bundle(url: url))
    }

    private static func app(at url: URL, path: String, bundle: Bundle?) -> AppInfo? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        return AppInfo(id: path, name: name, url: URL(fileURLWithPath: path), bundleID: bundle?.bundleIdentifier)
    }

    static func scan() -> [AppInfo] {
        let fm = FileManager.default
        var seen = Set<String>()
        var result: [AppInfo] = []

        func add(_ url: URL) {
            let path = url.resolvingSymlinksInPath().path
            guard !hidden.contains(path), seen.insert(path).inserted else { return }
            let bundle = Bundle(url: url)
            if !path.hasPrefix("/Applications"), let info = bundle?.infoDictionary,
               (info["LSUIElement"] as? Bool == true || info["LSUIElement"] as? String == "1") {
                return // background-only system agents
            }
            if let app = app(at: url, path: path, bundle: bundle) { result.append(app) }
        }

        for root in roots {
            guard let items = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for item in items {
                if item.pathExtension == "app" {
                    add(item)
                } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                          !roots.contains(item.path) {
                    // One level of app folders, e.g. /Applications/Adobe Photoshop/Photoshop.app
                    let nested = (try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                    nested.filter { $0.pathExtension == "app" }.forEach(add)
                }
            }
        }
        // Our own app shouldn't appear in its own grid.
        let me = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        return result.filter { $0.id != me }
    }
}

@MainActor
final class IconCache {
    static let shared = IconCache()
    // Observe one path per cell. Finishing a background render should never
    // invalidate all the other icons on the page.
    @MainActor @Observable fileprivate final class Slot {
        var image: NSImage?
        @ObservationIgnored var operation: Operation?
    }

    private var slots: [String: Slot] = [:]
    private let placeholder = NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil) ?? NSImage()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Launch.icons"
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()

    func icon(for path: String) -> NSImage {
        let slot = request(path)
        return slot.image ?? placeholder
    }

    func retainInstalled(_ paths: Set<String>) {
        for path in slots.keys.filter({ !paths.contains($0) }) {
            slots.removeValue(forKey: path)?.operation?.cancel()
        }
    }

    private func request(_ path: String) -> Slot {
        if let existing = slots[path] { return existing }
        let slot = Slot()
        slots[path] = slot
        let operation = BlockOperation { [weak slot] in
            let image = autoreleasepool { Self.render(path) }
            DispatchQueue.main.async { [weak slot] in
                slot?.operation = nil
                slot?.image = image
            }
        }
        slot.operation = operation
        queue.addOperation(operation)
        return slot
    }

    nonisolated private static func render(_ path: String) -> NSImage {
        let source = NSWorkspace.shared.icon(forFile: path)
        // Both automatic layout and the icon-size slider top out at 128 pt.
        let points: CGFloat = 128, scale: CGFloat = 2
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(points * scale), pixelsHigh: Int(points * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: points, height: points)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        // The shadow fits inside the icon's built-in margin (macOS icons use 824 of 1024 points).
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = points * 0.04
        shadow.shadowOffset = NSSize(width: 0, height: -points * 0.018)
        shadow.set()
        source.draw(in: NSRect(x: 0, y: 0, width: points, height: points))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }

    func invalidate() {
        queue.cancelAllOperations()
        let old = slots
        slots.removeAll()
        for slot in old.values { slot.image = nil }
    }
}
