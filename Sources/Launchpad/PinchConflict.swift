import AppKit
import SwiftUI

/// The system Apps switch is independent of the trackpad's shared pinch/spread flags.
struct PinchConflict {
    enum Value: String { case inherited, enabled, disabled }
    enum Failure: LocalizedError {
        case unsupported, read, write, backup
        var errorDescription: String? {
            switch self {
            case .unsupported: "This version of macOS has not been verified. Use System Settings to change the gesture."
            case .read: "Could not read the system pinch setting. Check Trackpad settings."
            case .write: "The system did not confirm the change. The original setting was saved."
            case .backup: "Could not confirm the saved original setting. No change was made."
            }
        }
    }

    private let defaults: UserDefaults
    private let backupKey = "spotlightPinchOriginal.v1"
    let read: () throws -> Value
    private let write: (Value) throws -> Void

    init(defaults: UserDefaults = .standard,
         read: @escaping () throws -> Value = { try systemRead() },
         write: @escaping (Value) throws -> Void = { try systemWrite($0) }) {
        self.defaults = defaults
        self.read = read
        self.write = write
    }

    var hasBackup: Bool { defaults.object(forKey: backupKey) != nil }

    func resolve() throws {
        let current = try read()
        guard current != .disabled else { return }
        if !hasBackup {
            defaults.set(current.rawValue, forKey: backupKey)
            guard defaults.synchronize() else { throw Failure.backup }
        }
        guard let raw = defaults.string(forKey: backupKey), let original = Value(rawValue: raw),
              original != .disabled else { throw Failure.backup }
        try write(.disabled)
        guard try read() == .disabled else { throw Failure.write }
    }

    func restore() throws {
        guard let raw = defaults.string(forKey: backupKey), let original = Value(rawValue: raw),
              original != .disabled else { throw Failure.backup }
        if try read() != original { try write(original) }
        guard try read() == original else { throw Failure.write }
        defaults.removeObject(forKey: backupKey)
    }

    private static let domain = "com.apple.spotlight" as CFString
    private static let key = "trackpadAppBrowseEnabled" as CFString

    private static func systemRead() throws -> Value {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        guard os.majorVersion == 27 && os.minorVersion >= 3 else { throw Failure.unsupported }
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
              !CFPreferencesAppValueIsForced(key, domain) else { throw Failure.read }
        guard let value = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        else { return .inherited }
        guard CFGetTypeID(value) == CFBooleanGetTypeID(), let bool = value as? Bool else { throw Failure.read }
        return bool ? .enabled : .disabled
    }

    private static func systemWrite(_ value: Value) throws {
        _ = try systemRead()
        let raw: CFBoolean? = value == .inherited ? nil : (value == .enabled ? kCFBooleanTrue : kCFBooleanFalse)
        CFPreferencesSetValue(key, raw, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { throw Failure.write }
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.apple.IOTrackpadPropertyDidChangeNotification"),
            object: nil, userInfo: nil, deliverImmediately: true)
    }
}

struct PinchConflictControls: View {
    @Bindable var prefs: Preferences
    private let conflict = PinchConflict()
    @State private var value: PinchConflict.Value?
    @State private var backedUp = false
    @State private var error: String?
    @State private var otherLauncher = false

    private var four: Bool { prefs.pinchEnabled && prefs.pinchFingers == 4 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if four || backedUp {
                VStack(alignment: .leading, spacing: 8) {
                    if let value {
                        if value == .disabled {
                            Label(L("System app browsing by pinch is off"), systemImage: "checkmark.circle")
                        } else if four {
                            Label(L("A four-finger pinch also opens the system Apps panel"), systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                    }
                    if four && value != nil && value != .disabled {
                        Text(L("Only the Spotlight pinch shortcut is disabled. Show Desktop, pinch to zoom and switching Spaces keep their settings."))
                            .font(.caption).foregroundStyle(.secondary)
                        Button(L("Resolve Four-Finger Pinch Conflict")) { perform(restore: false) }
                    }
                    if backedUp {
                        Text(L("Restoring the original setting disables four-finger pinch in Launch. Restore it before uninstalling."))
                            .font(.caption).foregroundStyle(.secondary)
                        Button(L("Restore Original System Setting")) { perform(restore: true) }
                    }
                    if let error { Text(error).foregroundStyle(.red).font(.caption) }
                    if otherLauncher && four {
                        Text(L("Launchpad is running. Check that its pinch gesture is off.")).font(.caption)
                    }
                    HStack {
                        Button(L("Check Again")) { refresh() }
                        Button(L("Open Trackpad Settings")) {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            }
        }
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onReceive(DistributedNotificationCenter.default().publisher(for:
            Notification.Name("com.apple.IOTrackpadPropertyDidChangeNotification"))) { _ in refresh() }
    }

    private func refresh() {
        backedUp = conflict.hasBackup
        otherLauncher = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.shivvyas.Launchpad").isEmpty
        do { value = try conflict.read(); error = nil }
        catch { value = nil; self.error = (error as? PinchConflict.Failure).map { L($0.errorDescription ?? "") } ?? error.localizedDescription }
    }

    private func perform(restore: Bool) {
        do {
            if restore {
                try conflict.restore()
                if four { prefs.pinchEnabled = false }
            } else { try conflict.resolve() }
            refresh()
        } catch {
            refresh()
            self.error = (error as? PinchConflict.Failure).map { L($0.errorDescription ?? "") } ?? error.localizedDescription
        }
    }
}
