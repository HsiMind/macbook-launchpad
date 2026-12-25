import SwiftUI
import ServiceManagement
import Carbon.HIToolbox

struct SettingsView: View {
    @Bindable var store: LaunchpadStore
    let hotKey: HotKey
    @Bindable private var prefs = Preferences.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Picker(L("Language"), selection: $prefs.language) {
                Text("简体中文").tag(LaunchLanguage.chinese)
                Text("English").tag(LaunchLanguage.english)
            }
            Section(L("Open Launch")) {
                LabeledContent(L("Keyboard shortcut")) {
                    HotKeyRecorder(combo: $prefs.hotKey, hotKey: hotKey)
                }
                Picker(L("Hot corner"), selection: $prefs.hotCorner) {
                    ForEach(ScreenCorner.allCases) { Text(L($0.label)).tag($0) }
                }
                Toggle(L("Trackpad pinch"), isOn: $prefs.pinchEnabled)
                if prefs.pinchEnabled {
                    Picker(L("Fingers"), selection: $prefs.pinchFingers) {
                        Text(L("Thumb + 3 fingers")).tag(4)
                        Text(L("Thumb + 4 fingers")).tag(5)
                    }
                    Toggle(L("Spread to close Launch"), isOn: $prefs.spreadToClose)
                    Text(L("The system uses this gesture to show the desktop. Enabling it here may trigger both actions."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                PinchConflictControls(prefs: prefs)
            }

            Section(L("Layout")) {
                Toggle(L("Automatically categorize new apps"), isOn: $store.autoCategorize)
                Button(store.didImportLegacyLayout ? L("Layout imported from Launchpad") : L("Import Layout from Launchpad…")) {
                    confirmImport()
                }
                .disabled(store.didImportLegacyLayout)
                Toggle(L("Classic grid (7 × 5)"), isOn: $prefs.autoGrid)
                if !prefs.autoGrid {
                    Stepper(LF("Columns: %@", String(prefs.columns)), value: $prefs.columns, in: 4...12)
                    Stepper(LF("Rows: %@", String(prefs.rows)), value: $prefs.rows, in: 3...8)
                }
                adjustment(L("Icon size"), $prefs.iconSize, 48...128, automatic: true)
                adjustment(L("Horizontal gap"), $prefs.horizontalSpacing, 4...100, automatic: true)
                adjustment(L("Vertical gap"), $prefs.verticalSpacing, 4...100, automatic: true)
                adjustment(L("Label size"), $prefs.labelSize, 11...17)
                Text(L("Launch reduces spacing and icon size when needed to fit your screen."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(L("Background")) {
                adjustment(L("Wallpaper blur"), $prefs.backgroundBlur, 0...60)
                adjustment(L("Darken"), $prefs.backgroundDim, 0...70, unit: "%")
                Button(L("Restore Classic Appearance")) { prefs.restoreAppearance() }
                Text(L("Restores grid and background settings. App order and folders stay unchanged."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(L("General")) {
                Toggle(L("Open at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                HStack {
                    Button(L("Rescan Apps")) { IconCache.shared.invalidate(); store.reload() }
                    Button(LF("Show Hidden Apps (%@)", String(store.hiddenApps.count))) { store.unhideAll() }
                        .disabled(store.hiddenApps.isEmpty)
                    Spacer()
                    Button(L("Reset Layout…"), role: .destructive) { confirmReset() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: min(660, (NSScreen.main?.visibleFrame.height ?? 760) - 84))
    }

    // One detent below the minimum lets automatic sizing coexist with precise overrides.
    private func adjustment(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>,
                            automatic: Bool = false, unit: String = " pt") -> some View {
        let lower = automatic ? range.lowerBound - 1 : range.lowerBound
        let slider = Binding<Double>(
            get: { Double(min(range.upperBound, max(lower, value.wrappedValue))) },
            set: { value.wrappedValue = automatic && Int($0) == lower ? 0 : Int($0) }
        )
        let label = automatic && value.wrappedValue == 0 ? L("Auto") : String(value.wrappedValue) + unit
        return LabeledContent(title) {
            Slider(value: slider, in: Double(lower)...Double(range.upperBound), step: 1)
                .frame(width: 180)
                .accessibilityLabel(title)
                .accessibilityValue(label)
            Text(label).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 62, alignment: .trailing)
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func confirmImport() {
        let alert = NSAlert()
        alert.messageText = L("Replace your Launch layout?")
        alert.informativeText = L("Launch will back up your current layout and import the order and folders of visible apps from Launchpad once. The two apps won’t sync.")
        alert.addButton(withTitle: L("Import"))
        alert.addButton(withTitle: L("Cancel"))
        alert.buttons[0].hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try store.importLegacyLayout()
        } catch {
            let failure = NSAlert()
            failure.messageText = L("Couldn’t import layout")
            failure.informativeText = error.localizedDescription
            failure.runModal()
        }
    }

    private func confirmReset() {
        let alert = NSAlert()
        alert.messageText = L("Reset layout?")
        alert.informativeText = L("All folders are removed and apps are sorted alphabetically.")
        alert.addButton(withTitle: L("Reset"))
        alert.addButton(withTitle: L("Cancel"))
        alert.buttons[0].hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn { store.resetLayout() }
    }
}

struct HotKeyRecorder: View {
    @Binding var combo: HotKeyCombo
    let hotKey: HotKey
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button(recording ? L("Press shortcut…") : combo.displayString) {
            recording ? stop() : start()
        }
        .frame(minWidth: 120)
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        hotKey.unregister()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let code = Int(event.keyCode)
            if code == kVK_Escape && mods.isEmpty { stop(); return nil }
            let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                                kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
            guard !mods.isEmpty || functionKeys.contains(code) else { NSSound.beep(); return nil }
            combo = HotKeyCombo(keyCode: UInt32(code), modifiers: mods)
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        hotKey.register(combo)
    }
}
