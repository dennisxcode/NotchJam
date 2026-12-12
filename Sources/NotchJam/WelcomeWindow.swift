import AppKit
import SwiftUI

/// Shown once, before macOS starts asking for permissions.
final class WelcomeWindow {
    private let window: NSWindow
    private var closing: NSObjectProtocol?

    /// - Parameter onDone: called once, however the window is closed.
    init(hasNotch: Bool, onDone: @escaping () -> Void) {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        self.window = window
        window.contentViewController = NSHostingController(rootView: WelcomeView(hasNotch: hasNotch) { [weak window] in window?.close() })
        window.title = "Welcome to NotchJam"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            DispatchQueue.main.async(execute: onDone)
        }
    }

    deinit { closing.map(NotificationCenter.default.removeObserver) }

    func show() {
        window.layoutIfNeeded()
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

struct WelcomeView: View {
    let hasNotch: Bool
    let start: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
            Text("Welcome to NotchJam").font(.title.bold()).padding(.top, 8)
            Text("Play some music, and macOS will ask for a few permissions. Here is what they are for.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 4)
            VStack(alignment: .leading, spacing: 16) {
                row("waveform", "System audio recording", "To hear the beat. Sound is never saved or sent.")
                row("music.note", "Control of Spotify", "To see the song and its cover, and to play, pause or skip.")
                row("globe", "Control of your browser", "To see whether the tab that's playing is music.")
                row("gearshape", hasNotch ? "Hover over the notch to open it" : "Hover over the top middle of the screen",
                    "The gear in its corner has the settings, and the way to quit.")
            }
            .padding(.vertical, 24)
            Button(action: start) { Text("Start").frame(width: 120) }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 36).padding(.top, 12).padding(.bottom, 28)
        .frame(width: 440)
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
