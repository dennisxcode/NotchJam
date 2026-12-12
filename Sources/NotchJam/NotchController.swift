import AppKit
import SwiftUI

/// Connects the player, the audio and the pointer to what the notch shows.
final class NotchController {
    private let model = NotchModel()
    private let preferences = Preferences()
    private let audio = AudioTap()
    private let player = SpotifyPlayer()
    private var panel: NotchPanel!
    private var settings: SettingsWindow?

    private var screen: NSScreen?
    private var monitors: [Any] = []
    private var isAnnouncing = false
    private var isHovering = false
    private var announceEnd: DispatchWorkItem?
    private var catEntrance: DispatchWorkItem?
    private var hoverChange: DispatchWorkItem?
    private var hide: DispatchWorkItem?
    private var rest: DispatchWorkItem?
    private var hearingCheck: Timer?
    private var silentChecks = 0
    /// The cat and cover are out, playing or waiting to slide away.
    private var isPresent = false

    private static let announcement = 2.2
    /// How long the soundwave has the slim notch before the cat takes over.
    /// About as long as it takes to find a song's beat.
    private static let waveTurn = 4.0
    private static let hoverDelay = 0.15
    private static let leaveDelay = 0.25

    func start() {
        panel = NotchPanel(content: NotchView(model: model, preferences: preferences, audio: audio) { [weak self] in self?.showSettings() })
        findScreen()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.findScreen()
        }
        // Moving the pointer is the only thing watched, which needs no permission.
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in self?.pointerMoved() }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in self?.pointerMoved(); return event }) { monitors.append(monitor) }

        player.onChange = { [weak self] in self?.playerChanged($0, isPlaying: $1) }
        player.onArtwork = { [weak self] image, id in
            guard let self, self.model.track?.id == id else { return }
            self.model.artwork = image
            self.model.colors = ArtworkColors.pick(from: image)
        }
        player.start()
    }

    func stop() {
        player.stop()
        monitors.forEach(NSEvent.removeMonitor)
        audio.stopAndWait()
    }

    func showSettings() {
        if settings == nil { settings = SettingsWindow(preferences: preferences, model: model, audio: audio) }
        settings?.show()
    }

    // MARK: - Screen

    private func findScreen() {
        // Built-in display only. With the lid closed there is nowhere to be.
        screen = NSScreen.screens.first {
            guard let id = $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
            return CGDisplayIsBuiltin(id) != 0
        }
        guard let screen else { panel.orderOut(nil); return }
        model.notch = NotchSize(screen: screen)
        panel.place(on: screen)
        panel.orderFrontRegardless()
    }

    // MARK: - Player

    private func playerChanged(_ track: Track?, isPlaying: Bool) {
        let isNewSong = track != nil && track?.id != model.track?.id
        let started = isPlaying && !model.isPlaying
        if isNewSong {
            model.artwork = nil
            model.colors = [.white]
            preferences.speed = .normal
            preferences.flipsBeat = false
            audio.startNewSong()
        }
        if let track { model.track = track }
        model.isPlaying = isPlaying

        hide?.cancel()
        if isPlaying {
            rest?.cancel()
            audio.start(bundleID: SpotifyPlayer.bundleID)
            watchHearing(true)
            // Announce new songs, and songs resumed after the cat had left.
            if isNewSong || (started && !isPresent) { announce() }
            isPresent = true
        } else if isPresent {
            watchHearing(false)
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.isPresent = false
                self.settle()
                if track == nil { self.model.track = nil; self.model.artwork = nil }
            }
            hide = work
            DispatchQueue.main.asyncAfter(deadline: .now() + preferences.hideDelay, execute: work)
        }
        settle()
    }

    private func announce() {
        isAnnouncing = true
        announceEnd?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.isAnnouncing = false; self?.settle() }
        announceEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.announcement, execute: work)

        model.showsCat = false
        catEntrance?.cancel()
        let entrance = DispatchWorkItem { [weak self] in self?.model.showsCat = true }
        catEntrance = entrance
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.announcement + Self.waveTurn, execute: entrance)
    }

    /// Works out what to show from everything that is going on.
    private func settle() {
        let next: NotchStage = isHovering ? .open : (!isPresent ? .hidden : (isAnnouncing ? .announcing : .slim))
        if next != model.stage { model.stage = next }
        panel.ignoresMouseEvents = next != .open

        rest?.cancel()
        if next != .hidden { CatClip.shared.load() }
        if !isPresent, next == .hidden {
            // Once everything has slid away, stop listening and free the cat.
            let work = DispatchWorkItem { [weak self] in
                self?.audio.stop()
                CatClip.shared.unload()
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
            if self.audio.snapshot.hasHeardSound {
                self.model.cannotHear = false
                self.silentChecks = 0
            } else {
                self.silentChecks += 1
                if self.silentChecks >= 6 { self.model.cannotHear = true }
            }
        }
    }

    // MARK: - Pointer

    private func pointerMoved() {
        guard let screen else { return }
        let size = model.size(for: model.stage == .open ? .open : (isPresent ? .slim : .hidden), catSize: preferences.catSize)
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
            self.settle()
        }
        hoverChange = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? Self.hoverDelay : Self.leaveDelay), execute: work)
    }
}
