import AppKit
import NotchJamCore
import ServiceManagement
import SwiftUI

final class SettingsWindow {
    private let window: NSWindow
    private var closing: NSObjectProtocol?
    var onClose: (() -> Void)?

    init(preferences: Preferences, model: NotchModel, audio: AudioTap, updates: UpdateCheck, diagnostics: @escaping () -> String) {
        window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(preferences: preferences, model: model, audio: audio,
                                                                                             updates: updates,
                                                                                             diagnostics: diagnostics)))
        window.title = "NotchJam Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            // Let the window finish closing before it is freed.
            DispatchQueue.main.async { self?.onClose?() }
        }
    }

    deinit { closing.map(NotificationCenter.default.removeObserver) }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    enum Page { case general, notch, clip, wave, beat }

    @ObservedObject var preferences: Preferences
    @ObservedObject var model: NotchModel
    let audio: AudioTap
    let updates: UpdateCheck
    let diagnostics: () -> String
    @State var page = Page.general

    var body: some View {
        TabView(selection: $page) {
            GeneralPage(preferences: preferences, model: model, updates: updates, diagnostics: diagnostics)
                .tabItem { Label("General", systemImage: "gearshape") }.tag(Page.general)
            NotchPage(preferences: preferences)
                .tabItem { Label("Notch", systemImage: "macbook") }.tag(Page.notch)
            ClipPage(preferences: preferences, clip: .shared)
                .tabItem { Label("Dancer", systemImage: "cat") }.tag(Page.clip)
            WavePage(preferences: preferences, model: model, clip: .shared, audio: audio)
                .tabItem { Label("Soundwave", systemImage: "waveform") }.tag(Page.wave)
            BeatPage(preferences: preferences, model: model, clip: .shared, audio: audio)
                .tabItem { Label("Beat", systemImage: "metronome") }.tag(Page.beat)
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 430)
    }
}

private struct GeneralPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var model: NotchModel
    @ObservedObject var updates: UpdateCheck
    let diagnostics: () -> String
    @State private var copied = false
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?

    var body: some View {
        Form {
            if model.cannotHear {
                Section {
                    Text("NotchJam can't hear the music. Turn it on under System Audio Recording Only, then open NotchJam again. If the player is muted, turn it up.")
                    Button("Open Privacy Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                    }
                }
            }
            Section("Listen to") {
                ForEach(MediaApp.allCases.filter { $0.location != nil }) { app in
                    Toggle(isOn: Binding(get: { preferences.apps.contains(app) },
                                         set: { if $0 { preferences.apps.insert(app) } else { preferences.apps.remove(app) } })) {
                        HStack {
                            if let path = app.location?.path {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 20, height: 20)
                            }
                            Text(app.name)
                        }
                    }
                }
            }
            if model.isPutAway {
                Section {
                    HStack {
                        Text("NotchJam is hidden.")
                        Spacer()
                        Button("Show") { model.isPutAway = false }
                    }
                }
            }
            Section {
                Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
                Toggle("Keyboard shortcuts", isOn: $preferences.usesShortcut)
                if preferences.usesShortcut {
                    Note("\(HotKey.toggle.label) shows and hides NotchJam. Hold ⌃⌥⌘ and tap T along with the beat to fix it.")
                }
                if let loginProblem { Text(loginProblem).foregroundStyle(.orange) }
                UpdateRow(updates: updates)
                Toggle("Check for updates once a day", isOn: $preferences.checksForUpdates)
                HStack {
                    Button("Check for Updates") { updates.check(byUser: true) }
                        .disabled(updates.state != .idle && updates.state != .upToDate && !updates.isFailed)
                    Text("Version \(UpdateCheck.current)").foregroundStyle(.secondary)
                    Spacer()
                    Button("Quit NotchJam") { NSApp.terminate(nil) }
                }
            }
            Section {
                HStack {
                    Button(copied ? "Copied" : "Copy Diagnostics") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(diagnostics(), forType: .string)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                    }
                    Spacer()
                }
            } footer: {
                Note("If something isn't working, this copies what NotchJam saw in the last half hour, to paste into a message or an issue. It has no song names.")
            }
        }
        .onAppear { opensAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private func setOpensAtLogin(_ on: Bool) {
        loginProblem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginProblem = error.localizedDescription
        }
        if SMAppService.mainApp.status == .requiresApproval {
            loginProblem = "Allow NotchJam under Login Items in System Settings."
            SMAppService.openSystemSettingsLoginItems()
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct NotchPage: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        Form {
            Section("New song") {
                Picker("Expand", selection: $preferences.announcement) {
                    ForEach(AnnouncementStyle.allCases) { Text($0.label).tag($0) }
                }
            }
            if NSScreen.screens.count > 1 || preferences.screen != .builtIn {
                Section {
                    Picker("Show on", selection: $preferences.screen) {
                        ForEach(ScreenChoice.allCases) { Text($0.label).tag($0) }
                    }
                }
            }
            Section("Open notch") {
                Picker("Show", selection: $preferences.contents) {
                    ForEach(OpenContents.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Stay open while music plays", isOn: $preferences.staysOpen)
            }
            Section {
                LabeledContent("Hide after music stops") {
                    Stepper("\(Int(preferences.hideDelay)) s", value: $preferences.hideDelay, in: Preferences.hideDelays, step: 1)
                }
                Picker("When it isn't music", selection: $preferences.otherMedia) {
                    ForEach(OtherMedia.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Hide in fullscreen", isOn: $preferences.hidesInFullscreen)
            }
        }
    }
}

private struct ClipPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var clip: Clip

    var body: some View {
        Form {
            Section {
                Picker("Dancer", selection: Binding(get: { clip.choice }, set: clip.use)) {
                    ForEach(BuiltInClip.allCases) { Text($0.label).tag(Optional($0)) }
                    if let name = clip.name {
                        Divider()
                        Text(name).tag(BuiltInClip?.none)
                    }
                }
                Button(clip.isImporting ? "Loading…" : "Choose Your Own…", action: choose).disabled(clip.isImporting)
                if let problem = clip.problem { Text(problem).foregroundStyle(.orange) }
                if clip.builtIn == nil {
                    LabeledContent("Beats per loop") {
                        Stepper("\(clip.beatsPerLoop)", value: $clip.beatsPerLoop, in: Clip.beatChoices)
                    }
                }
            } footer: {
                Note("Your own can be a GIF, MP4 or MOV. It works best when the clip starts on a beat and loops cleanly. Only the first \(Int(Clip.longest)) seconds are used.")
            }
            Section {
                DisclosureGroup("A different dancer for some apps") {
                    ForEach(MediaApp.allCases.filter { preferences.apps.contains($0) && $0.location != nil }) { app in
                        Picker(app.name, selection: Binding(get: { clip.appChoices[app.rawValue] ?? "" },
                                                            set: { clip.use($0.isEmpty ? nil : $0, for: app.rawValue) })) {
                            Text("Same as above").tag("")
                            ForEach(BuiltInClip.allCases) { Text($0.label).tag($0.rawValue) }
                            if let name = clip.name { Text(name).tag("own") }
                        }
                    }
                }
            }
            Section {
                if clip.choice != .wave {
                    Slider(value: $preferences.catSize, in: Preferences.catSizes) { Text("Size in the open notch") }
                    Toggle("Dance harder when the music gets louder", isOn: $preferences.dancesHarder)
                }
            }
            Section {
                Toggle("Dance when unsure", isOn: $preferences.dancesWhenUnsure)
            } footer: {
                Note("For when NotchJam can't tell whether a browser is playing music. It may then dance to other videos too.")
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Clip.types
        panel.message = "Choose a clip that dances to the beat"
        if panel.runModal() == .OK, let url = panel.url { clip.choose(url) }
    }
}

private struct WavePage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var model: NotchModel
    @ObservedObject var clip: Clip
    let audio: AudioTap

    var body: some View {
        Form {
            Section {
                // On black, like the notch.
                Soundwave(audio: audio, preferences: preferences, colors: preferences.waveColors(cover: model.colors),
                          isPlaying: model.isPlaying, isVisible: true, isDemo: true)
                    // As in the open notch, a little magnified.
                    .frame(width: 76 * preferences.waveSize * 1.5, height: 40 * preferences.waveSize * 1.5)
                    .frame(width: 240, height: 110)
                    .background(.black, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Soundwave preview")
                Toggle("Show the soundwave instead of a dancer", isOn: Binding(get: { clip.choice == .wave }, set: clip.useWave))
            } footer: {
                Note(model.isPlaying ? "The preview follows what's playing." : "Play something to see the preview follow the music.")
            }
            Section {
                Slider(value: $preferences.waveSize, in: Preferences.waveSizes) { Text("Size") }
                Picker("Style", selection: $preferences.waveStyle) {
                    ForEach(WaveStyle.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Grow from", selection: $preferences.waveOrigin) {
                    ForEach(WaveOrigin.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                // The line draws the sound itself, so it has nothing to count.
                if preferences.waveStyle != .line {
                    LabeledContent(preferences.waveStyle == .dots ? "Number of dots" : "Number of bars") {
                        Stepper("\(preferences.waveBars)", value: $preferences.waveBars, in: Preferences.waveBarCounts)
                    }
                }
                Picker("Movement", selection: $preferences.waveMovement) {
                    ForEach(WaveMovement.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                Picker("Colors", selection: $preferences.waveColoring) {
                    ForEach(WaveColoring.allCases) { Text($0.label).tag($0) }
                }
                if preferences.waveColoring == .custom {
                    ColorPicker("Color", selection: Binding(get: { Color(nsColor: preferences.waveColor) },
                                                            set: { preferences.waveColor = NSColor($0) }), supportsOpacity: false)
                }
            }
            Section {
                Toggle("Pulse on the beat", isOn: $preferences.pulsesOnBeat)
            } footer: {
                Note("Each beat makes the soundwave swell a little. If it's off the beat, fix it on the Beat tab.")
            }
        }
    }
}

private struct BeatPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var model: NotchModel
    @ObservedObject var clip: Clip
    let audio: AudioTap

    /// A soundwave that doesn't pulse has no beat to fix.
    private var followsBeat: Bool { clip.choice != .wave || preferences.pulsesOnBeat }

    var body: some View {
        Form {
            if followsBeat {
                Section {
                    TimelineView(.periodic(from: .now, by: 0.5)) { _ in LabeledContent("Tempo", value: tempo) }
                    Picker("Speed", selection: $preferences.speed) {
                        ForEach(BeatSpeed.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Nod on the offbeat", isOn: $preferences.flipsBeat)
                } header: {
                    Text("This song")
                } footer: {
                    Note("Remembered for the next time this song plays. Still off? Tap the dancer in the open notch along with the beat, \(TapTempo.needed) times or more, or tap \(HotKey.tap.label).")
                }
            } else {
                Section {
                    Note("The soundwave doesn't follow the beat. Turn on Pulse on the beat on the Soundwave tab to use these settings.")
                }
            }
            Section {
                LabeledContent("Timing") {
                    HStack {
                        Slider(value: $preferences.timingOffset, in: Preferences.offsets)
                        Text("\(Int(preferences.timingOffset)) ms").monospacedDigit().frame(width: 60, alignment: .trailing)
                        Button("Reset") { preferences.timingOffset = 0 }.disabled(preferences.timingOffset == 0)
                    }
                }
            } footer: {
                Note("For \(preferences.outputName). Every output has its own timing. If the nods come too early, move it to the right.")
            }
        }
    }

    private var tempo: String {
        let snapshot = audio.snapshot
        guard model.isPlaying else { return "Nothing playing" }
        guard snapshot.isLocked, let clock = snapshot.clock else { return "Finding the beat…" }
        return "\(Int((clock.bpm * preferences.speed.rawValue).rounded())) BPM"
    }
}

private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What there is to know about updates, and the button to install one.
private struct UpdateRow: View {
    @ObservedObject var updates: UpdateCheck

    var body: some View {
        switch updates.state {
        case .idle: EmptyView()
        case .checking:
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Checking…").foregroundStyle(.secondary) }
        case .upToDate:
            Label("NotchJam is up to date", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .available(let version):
            HStack {
                Label("Version \(version) is available", systemImage: "arrow.down.circle.fill").foregroundStyle(.orange)
                Spacer()
                Button("What's New") { NSWorkspace.shared.open(UpdateCheck.releases) }
                Button("Install and Reopen") { updates.install() }.buttonStyle(.borderedProminent)
            }
        case .downloading(let version), .installing(let version):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(updates.state == .downloading(version: version) ? "Downloading \(version)…" : "Installing \(version)…").foregroundStyle(.secondary)
            }
        case .failed(let message):
            HStack {
                Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Spacer()
                Button("Download") { NSWorkspace.shared.open(UpdateCheck.releases) }
            }
        }
    }
}
