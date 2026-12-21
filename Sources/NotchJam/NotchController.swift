import AppKit
import Combine
import IOKit
import NotchJamCore
import SwiftUI

/// Connects the players, the audio and the pointer to what the notch shows.
final class NotchController {
    private let model = NotchModel()
    private let preferences = Preferences()
    private let audio = AudioTap()
    private let spotify = SpotifyPlayer()
    private let others = SystemPlayer()
    private let musicCheck = MusicCheck()
    private var changes: Set<AnyCancellable> = []
    private var follower = SourceFollower<MediaApp>()
    private var tracks: [MediaApp: Track] = [:]
    private var artwork: [MediaApp: (trackID: String, image: NSImage)] = [:]
    private var panel: NotchPanel!
    private var settings: SettingsWindow?
    private var welcome: WelcomeWindow?
    private let output = OutputWatcher()
    private var hotKeys: [HotKey] = []
    private let updates = UpdateCheck()
    /// Opened by tapping the beat on the keyboard, to show the count.
    private var isShowingTaps = false
    private var tapTempo = TapTempo()
    private var tapReset: DispatchWorkItem?

    private var screen: NSScreen?
    private var monitors: [Any] = []
    private var isAnnouncing = false
    private var isHovering = false
    private var announceEnd: DispatchWorkItem?
    private var catEntrance: Timer?
    private var hoverChange: DispatchWorkItem?
    private var hide: DispatchWorkItem?
    private var rest: DispatchWorkItem?
    private var hearingCheck: Timer?
    private var silentChecks = 0
    private var hoverCheck: Timer?
    private var isAsleep = false
    private var isFullscreen = false
    /// The music check could not tell.
    private var isUnsure = false
    /// Corrections are being filled in, not made by the user.
    private var isRecalling = false
    /// The cat and cover are out, playing or waiting to slide away.
    private var isPresent = false

    private static let announcement = 2.2
    /// The soundwave has the slim notch for at least this long, then until
    /// the beat is found and the cat can take over.
    private static let waveTurn = 1.0
    private static let hoverDelay = 0.15
    private static let leaveDelay = 0.25

    func start() {
        panel = NotchPanel(content: NotchView(model: model, preferences: preferences, audio: audio,
                                              send: { [weak self] in self?.send($0) },
                                              openPlayer: { [weak self] in self?.openPlayer() },
                                              tapped: { [weak self] in self?.tapped() },
                                              openSettings: { [weak self] in self?.showSettings() }))
        findScreen()
        preferences.$screen.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.findScreen() }.store(in: &changes)
        preferences.$usesShortcut.receive(on: DispatchQueue.main).sink { [weak self] on in
            self?.hotKeys = on ? [HotKey(key: HotKey.toggle.key, id: HotKey.toggle.id) { self?.model.isPutAway.toggle() },
                                  HotKey(key: HotKey.tap.key, id: HotKey.tap.id) { self?.tapped(onKeyboard: true) }] : []
            if !on { self?.model.isPutAway = false }
        }.store(in: &changes)
        updates.onNewer = { [weak self] in self?.model.newVersion = $0 }
        preferences.$checksForUpdates.receive(on: DispatchQueue.main).sink { [weak self] on in
            if on { self?.updates.start() } else { self?.updates.stop(); self?.model.newVersion = nil }
        }.store(in: &changes)
        model.$isPutAway.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateVisibility() }.store(in: &changes)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.findScreen()
        }
        // Nobody is watching while the display is off.
        let workspace = NSWorkspace.shared.notificationCenter
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.isAsleep = asleep; self?.listen() }
        }
        workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.updateVisibility() }
        // Moving the pointer is the only thing watched, which needs no permission.
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in self?.pointerMoved() }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in self?.pointerMoved(); return event }) { monitors.append(monitor) }

        spotify.onChange = { [weak self] in self?.sourceChanged(.spotify, $0, isPlaying: $1) }
        spotify.onArtwork = { [weak self] in self?.artworkArrived($0, trackID: $1, from: .spotify) }
        others.onChange = { [weak self] in self?.sourceChanged($0, $1, isPlaying: $2) }
        others.onArtwork = { [weak self] in self?.artworkArrived($0, trackID: $1, from: $2) }
        others.onControlChange = { [weak self] in self?.updateControls() }
        others.isEnabled = { [weak self] in self?.preferences.apps.contains($0) ?? false }
        output.onChange = { [weak self] in self?.preferences.useOutput($0, name: $1) }
        output.start()

        if UserDefaults.standard.bool(forKey: "welcomed") {
            follow()
        } else {
            welcome = WelcomeWindow(hasNotch: model.notch.isReal) { [weak self] in
                UserDefaults.standard.set(true, forKey: "welcomed")
                self?.welcome = nil
                self?.follow()
            }
            welcome?.show()
        }
    }

    /// Starts looking for players, which is when macOS asks for permission.
    private func follow() {
        others.start()
        // A bigger cat needs sharper frames.
        preferences.objectWillChange.debounce(for: 0.4, scheduler: DispatchQueue.main).sink { [weak self] in
            guard let self, self.model.stage != .hidden else { return }
            self.loadClip()
        }.store(in: &changes)
        preferences.$staysOpen.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.settle() }.store(in: &changes)
        preferences.$otherMedia.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updatePresence(isNewSong: false) }.store(in: &changes)
        preferences.$hidesInFullscreen.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateVisibility() }.store(in: &changes)
        preferences.$dancesWhenUnsure.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] in
            guard let self, self.isUnsure else { return }
            self.model.isMusic = $0
            self.updatePresence(isNewSong: false)
        }.store(in: &changes)
        preferences.$speed.dropFirst().sink { [weak self] in self?.remember(speed: $0, flipsBeat: nil) }.store(in: &changes)
        preferences.$flipsBeat.dropFirst().sink { [weak self] in self?.remember(speed: nil, flipsBeat: $0) }.store(in: &changes)
        preferences.$apps.receive(on: DispatchQueue.main).sink { [weak self] in self?.chosenAppsChanged($0) }.store(in: &changes)
    }

    func stop() {
        spotify.stop()
        others.stop()
        monitors.forEach(NSEvent.removeMonitor)
        audio.stopAndWait()
    }

    func showSettings() {
        if let welcome { welcome.show(); return }
        if settings == nil {
            settings = SettingsWindow(preferences: preferences, model: model, audio: audio, updates: updates,
                                      diagnostics: { [weak self] in self?.diagnostics() ?? "" })
        }
        settings?.onClose = { [weak self] in self?.settings = nil }
        settings?.show()
    }

    // MARK: - Screen

    private func findScreen() {
        let screens = NSScreen.screens
        switch preferences.screen {
        case .builtIn:
            // With a laptop's lid closed there is nowhere to be, while a
            // desktop Mac uses its main screen.
            screen = screens.first {
                guard let id = $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
                return CGDisplayIsBuiltin(id) != 0
            } ?? (Self.isLaptop ? nil : screens.first)
        // The first screen is the one with the menu bar.
        case .main: screen = screens.first
        case .pointer: screen = Self.screenWithPointer ?? screens.first
        }
        defer { updateVisibility() }
        guard let screen else { return }
        let notch = NotchSize(screen: screen)
        if notch != model.notch { model.notch = notch }
        panel.place(on: screen)
    }

    private var canBeSeen: Bool { screen != nil && !model.isPutAway && !(isFullscreen && preferences.hidesInFullscreen) }

    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    private static var screenWithPointer: NSScreen? {
        NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
    }

    private func updateVisibility() {
        isFullscreen = screen.map(Fullscreen.isOn) ?? false
        if canBeSeen { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
        listen()
    }

    /// Only laptops have a lid to report on.
    private static let isLaptop: Bool = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0) != nil
    }()

    // MARK: - Player

    /// Apps that were switched off are left alone completely.
    private func chosenAppsChanged(_ apps: Set<MediaApp>) {
        if apps.contains(.spotify) {
            spotify.start()
        } else {
            spotify.stop()
            sourceChanged(.spotify, nil, isPlaying: false)
        }
        others.refresh()
    }

    private func sourceChanged(_ source: MediaApp, _ track: Track?, isPlaying: Bool) {
        // An answer may still arrive just after an app was switched off.
        guard preferences.apps.contains(source) || !isPlaying else { return }
        tracks[source] = track
        let before = follower.current
        follower.update(source, isPlaying: isPlaying && track != nil)
        if Clip.shared.app != follower.current?.rawValue { Clip.shared.app = follower.current?.rawValue }
        // News from a player that is not being followed can wait its turn.
        guard let current = follower.current, source == current || before != current else { return }
        show(tracks[current], from: current, isPlaying: follower.isPlaying)
    }

    /// Players keep one cover each, for when the notch comes back to them.
    private func artworkArrived(_ image: NSImage, trackID: String, from player: MediaApp) {
        artwork[player] = (trackID, image)
        if trackID != model.track?.id {
            SpotifyPlayer.log.notice("Cover from \(player.name, privacy: .public) is for another song than the one shown (shown from \(self.follower.current?.name ?? "none", privacy: .public))")
        }
        showArtwork()
    }

    /// A report to paste into a message, without song names.
    func diagnostics() -> String {
        Diagnostics.report(model: model, preferences: preferences, helper: others, following: follower.current)
    }

    private func checkForMusic(_ track: Track, from source: MediaApp) {
        guard source.isBrowser else {
            // Podcasts and adverts in Spotify are not for dancing either.
            model.isMusic = !track.id.hasPrefix("spotify:episode:") && !track.id.hasPrefix("spotify:ad:")
            return
        }
        musicCheck.check(track, in: source) { [weak self] id, isMusic in
            guard let self, self.model.track?.id == id else { return }
            self.isUnsure = isMusic == nil
            self.model.isMusic = isMusic ?? self.preferences.dancesWhenUnsure
            self.updatePresence(isNewSong: false)
        }
    }

    private func send(_ command: PlayerCommand) {
        guard let current = follower.current else { return }
        if current == .spotify { spotify.send(command) } else { others.send(command, to: current) }
    }

    private func openPlayer() {
        guard let location = follower.current?.location else { return }
        NSWorkspace.shared.openApplication(at: location, configuration: .init())
    }

    private func updateControls() {
        let canControl = follower.current.map { $0 == .spotify || others.canControl($0) } ?? false
        if canControl != model.canControl { model.canControl = canControl }
    }

    private func showArtwork() {
        guard let image = artwork.values.first(where: { $0.trackID == model.track?.id })?.image, image !== model.artwork else { return }
        model.artwork = image
        model.colors = ArtworkColors.pick(from: image)
    }

    private func show(_ track: Track?, from source: MediaApp, isPlaying: Bool) {
        let isNewSong = track != nil && track?.id != model.track?.id
        if isNewSong {
            tapTempo = TapTempo()
            model.tapState = .idle
            model.artwork = nil
            model.colors = [.white]
            model.isMusic = false
            isUnsure = false
            if let track { checkForMusic(track, from: source) }
            audio.startNewSong()
        }
        if let track { model.track = track }
        if isNewSong { recall(speed: .normal) }
        showArtwork()
        updateControls()
        model.isPlaying = isPlaying

        updatePresence(isNewSong: isNewSong)
    }

    /// Brings the notch out for what is playing, or puts it away.
    private func updatePresence(isNewSong: Bool) {
        hide?.cancel()
        if isWanted {
            rest?.cancel()
            listen()
            // Announce new songs, and songs resumed after the cat had left.
            if isNewSong || !isPresent { announce() }
            isPresent = true
        } else if isPresent {
            watchHearing(false)
            let work = DispatchWorkItem { [weak self] in
                self?.isPresent = false
                self?.settle()
                self?.forgetClosedPlayer()
            }
            hide = work
            DispatchQueue.main.asyncAfter(deadline: .now() + preferences.hideDelay, execute: work)
        } else {
            forgetClosedPlayer()
        }
        settle()
    }

    /// Playing, and something the user wants to see.
    private var isWanted: Bool { model.isPlaying && (model.isMusic || preferences.otherMedia == .wave) }

    private func forgetClosedPlayer() {
        guard follower.current.flatMap({ tracks[$0] }) == nil, model.track != nil else { return }
        model.track = nil
        model.artwork = nil
    }

    // MARK: - Corrections

    /// Goes back to what the user chose for this song before.
    private func recall(speed: BeatSpeed) {
        let flips = model.track.flatMap { preferences.songs[$0.id] }?.flipsBeat ?? false
        isRecalling = true
        if preferences.speed != speed { preferences.speed = speed }
        if preferences.flipsBeat != flips { preferences.flipsBeat = flips }
        isRecalling = false
    }

    private func remember(speed: BeatSpeed?, flipsBeat: Bool?) {
        guard !isRecalling, let song = model.track?.id else { return }
        let speed = speed ?? preferences.speed, flips = flipsBeat ?? preferences.flipsBeat
        let snapshot = audio.snapshot
        var tempo = preferences.songs[song]?.tempo
        // Without a beat there is no tempo to correct yet.
        if snapshot.isLocked, let bpm = snapshot.clock?.bpm { tempo = speed == .normal ? nil : bpm * speed.rawValue }
        preferences.remember(tempo == nil && !flips ? nil : SongCorrection(tempo: tempo, flipsBeat: flips), for: song)
    }

    /// Tapping the dancer to the beat, or its shortcut, sets the tempo and
    /// where the beats fall.
    private func tapped(onKeyboard: Bool = false) {
        let time = AudioTap.now() - preferences.timingOffset / 1000
        guard model.isPlaying, model.isMusic, isPresent, canBeSeen, !Clip.shared.isWave || preferences.pulsesOnBeat else { return }
        let clock = tapTempo.tap(at: time)
        model.lastTapWasKeyboard = onKeyboard
        model.taps += 1
        model.tapState = clock != nil ? .synced : (tapTempo.count < TapTempo.needed ? .counting(tapTempo.count) : .uneven)
        // Open the notch, so that the count can be seen.
        if onKeyboard, !isShowingTaps { isShowingTaps = true; settle() }
        // A pause starts the taps over, and the hint goes back to normal.
        tapReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in
            self?.model.tapState = .idle
            if self?.isShowingTaps == true { self?.isShowingTaps = false; self?.settle() }
        }
        tapReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: reset)
        guard let clock else { return }
        isRecalling = true
        preferences.speed = .normal
        preferences.flipsBeat = false
        isRecalling = false
        audio.adopt(clock)
        if let song = model.track?.id { preferences.remember(SongCorrection(tempo: clock.bpm, flipsBeat: false), for: song) }
        model.showsCat = true
    }

    /// Listens only while something plays and the notch can be seen.
    private func listen() {
        let isWatched = canBeSeen && !isAsleep
        if isWanted, isWatched, let current = follower.current {
            audio.start(bundleID: current.rawValue)
            watchHearing(true)
        } else {
            watchHearing(false)
            if !isWatched { audio.stop() }
        }
    }

    private func loadClip() {
        Clip.shared.load(height: model.catHeight(preferences) * (screen?.backingScaleFactor ?? 2))
    }

    private func announce() {
        isAnnouncing = true
        announceEnd?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.isAnnouncing = false; self?.settle() }
        announceEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.announcement, execute: work)

        model.showsCat = false
        catEntrance?.invalidate()
        let earliest = Date.now + Self.announcement + Self.waveTurn
        catEntrance = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
            guard let self, self.isPresent else { timer.invalidate(); return }
            guard Date.now >= earliest, self.model.isMusic, self.audio.snapshot.isLocked else { return }
            if let song = self.model.track?.id, let correction = self.preferences.songs[song], correction.tempo != nil,
               let bpm = self.audio.snapshot.clock?.bpm {
                self.recall(speed: BeatSpeed(rawValue: correction.speed(for: bpm, among: BeatSpeed.allCases.map(\.rawValue))) ?? .normal)
            }
            self.model.showsCat = true
            timer.invalidate()
        }
        catEntrance?.tolerance = 0.1
    }

    /// Works out what to show from everything that is going on.
    private func settle() {
        let next: NotchStage = isHovering || (isPresent && (preferences.staysOpen || isShowingTaps)) ? .open : (!isPresent ? .hidden : (isAnnouncing ? .announcing : .slim))
        if next != model.stage { model.stage = next }
        // The window is larger than the notch, so it only takes clicks while
        // the pointer is on the notch itself.
        panel.ignoresMouseEvents = next != .open || !isHovering

        rest?.cancel()
        if next != .hidden { loadClip() }
        if !isPresent, next == .hidden {
            // Once everything has slid away, stop listening and free the cat.
            let work = DispatchWorkItem { [weak self] in
                self?.audio.stop()
                Clip.shared.unload()
            }
            rest = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
        }
    }

    /// macOS gives silence instead of an error when permission is missing.
    private func watchHearing(_ on: Bool) {
        hearingCheck?.invalidate()
        hearingCheck = nil
        silentChecks = 0
        guard on else { return }
        hearingCheck = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.silentChecks += 1
            if self.audio.snapshot.hasHeardSound {
                if self.model.cannotHear { self.model.cannotHear = false }
                self.watchHearing(false)
            } else if self.silentChecks == 6 {
                self.model.cannotHear = true
            }
        }
    }

    // MARK: - Pointer

    /// Moves over the open notch's own window are not always reported.
    private func watchForLeaving(_ on: Bool) {
        hoverCheck?.invalidate()
        hoverCheck = on ? Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in self?.pointerMoved() } : nil
    }

    private func pointerMoved() {
        // Follow the pointer to another display, unless the notch is in use.
        if preferences.screen == .pointer, !isHovering, let pointed = Self.screenWithPointer,
           Self.displayID(of: pointed) != screen.flatMap(Self.displayID) {
            findScreen()
        }
        guard let screen, canBeSeen else { return }
        let size = model.size(for: model.stage == .open ? .open : (isPresent ? .slim : .hidden), preferences: preferences)
        let margin: CGFloat = model.stage == .open ? 10 : 0
        let zone = NSRect(x: screen.frame.midX - size.width / 2 - margin, y: screen.frame.maxY - size.height - margin,
                          width: size.width + margin * 2, height: size.height + margin + 1)
        let inside = zone.contains(NSEvent.mouseLocation)
        guard inside != isHovering else { hoverChange?.cancel(); hoverChange = nil; return }
        guard hoverChange == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hoverChange = nil
            self.isHovering = inside
            self.watchForLeaving(inside)
            self.settle()
        }
        hoverChange = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? Self.hoverDelay : Self.leaveDelay), execute: work)
    }
}
