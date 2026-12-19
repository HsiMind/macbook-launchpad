import Foundation
import Testing
@testable import Launchpad

@Test func restoresInheritedAndExplicitSwitchesAcrossRelaunch() throws {
    for initial in [PinchConflict.Value.inherited, .enabled, .disabled] {
        let name = "Launch.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        var setting = initial
        let manager = PinchConflict(defaults: defaults, read: { setting }, write: { setting = $0 })
        try manager.resolve()
        try manager.resolve()
        #expect(setting == .disabled)
        let again = PinchConflict(defaults: UserDefaults(suiteName: name)!, read: { setting }, write: { setting = $0 })
        if initial == .disabled { #expect(!again.hasBackup) }
        else {
            #expect(again.hasBackup)
            try again.restore()
            #expect(setting == initial)
            #expect(!again.hasBackup)
        }
    }
}

@Test func failedGestureWriteKeepsOriginal() throws {
    let name = "Launch.test." + UUID().uuidString
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let manager = PinchConflict(defaults: defaults, read: { .enabled }, write: { _ in })
    #expect(throws: PinchConflict.Failure.self) { try manager.resolve() }
    #expect(manager.hasBackup)
    let blocked = PinchConflict(defaults: defaults, read: { .disabled }, write: { _ in })
    #expect(throws: PinchConflict.Failure.self) { try blocked.restore() }
    #expect(blocked.hasBackup)
}
