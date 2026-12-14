import Carbon.HIToolbox

/// A keyboard shortcut that works in every app. Unlike watching the
/// keyboard, it needs no permission.
final class HotKey {
    static let label = "⌃⌥⌘J"

    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, owner in
            guard let owner else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(owner).takeUnretainedValue()
            DispatchQueue.main.async { hotKey.action() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        RegisterEventHotKey(UInt32(kVK_ANSI_J), UInt32(controlKey | optionKey | cmdKey),
                            EventHotKeyID(signature: OSType(0x4E4A_616D), id: 1), GetApplicationEventTarget(), 0, &reference)
    }

    deinit {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
    }
}
