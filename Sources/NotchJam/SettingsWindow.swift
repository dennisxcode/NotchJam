import AppKit
import SwiftUI

final class SettingsWindow {
    private let window: NSWindow

    init(preferences: Preferences, model: NotchModel, audio: AudioTap) {
        window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(preferences: preferences, model: model, audio: audio)))
        window.title = "NotchJam Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

private struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var model: NotchModel
    let audio: AudioTap

    var body: some View {
        Form {
            Section("Notch") {
                Picker("When a new song starts, expand", selection: $preferences.announcement) {
                    ForEach(AnnouncementStyle.allCases) { Text($0.label).tag($0) }
                }
            }
            Section("Open notch") {
                Picker("Show", selection: $preferences.contents) {
                    ForEach(OpenContents.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Stay open while music plays", isOn: $preferences.staysOpen)
            }
            Section("Cat") {
                Slider(value: $preferences.catSize, in: Preferences.catSizes) { Text("Size in the open notch") }
                LabeledContent("Hide after music stops") {
                    Stepper("\(Int(preferences.hideDelay)) s", value: $preferences.hideDelay, in: Preferences.hideDelays, step: 1)
                }
            }
            Section {
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in LabeledContent("Tempo", value: tempo) }
                Picker("Speed for this song", selection: $preferences.speed) {
                    ForEach(BeatSpeed.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Nod on the offbeat for this song", isOn: $preferences.flipsBeat)
                LabeledContent("Timing") {
                    HStack {
                        Slider(value: $preferences.timingOffset, in: Preferences.offsets)
                        Text("\(Int(preferences.timingOffset)) ms").monospacedDigit().frame(width: 60, alignment: .trailing)
                        Button("Reset") { preferences.timingOffset = 0 }.disabled(preferences.timingOffset == 0)
                    }
                }
            } header: {
                Text("Beat")
            } footer: {
                Text("If the cat nods too early on Bluetooth headphones, move Timing to the right.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.cannotHear {
                Section("Permission") {
                    Text("NotchJam can't hear the music. Turn it on under System Audio Recording Only, then open NotchJam again. If the player is muted, turn it up.")
                    Button("Open Privacy Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                    }
                }
            }
            Section { Button("Quit NotchJam") { NSApp.terminate(nil) } }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var tempo: String {
        let snapshot = audio.snapshot
        guard model.isPlaying else { return "Nothing playing" }
        guard snapshot.isLocked, let clock = snapshot.clock else { return "Finding the beat…" }
        return "\(Int((clock.bpm * preferences.speed.rawValue).rounded())) BPM"
    }
}
