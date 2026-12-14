import Carbon.HIToolbox

/// A keyboard shortcut that works in every app. Unlike watching the
/// keyboard, it needs no permission.
final class HotKey {
    /// Shows and hides the notch.
    static let toggle = (key: kVK_ANSI_J, id: UInt32(1), label: "⌃⌥⌘J")
    /// Taps the beat. The modifiers can stay held while T is tapped.
    static let tap = (key: kVK_ANSI_T, id: UInt32(2), label: "⌃⌥⌘T")

    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let id: UInt32
    private let action: () -> Void

    init(key: Int, id: UInt32, action: @escaping () -> Void) {
        self.id = id
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // Every shortcut's handler hears every press, so each checks the id.
        InstallEventHandler(GetApplicationEventTarget(), { _, event, owner in
            guard let event, let owner else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<HotKey>.fromOpaque(owner).takeUnretainedValue()
            var pressed = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard pressed.id == hotKey.id else { return OSStatus(eventNotHandledErr) }
            // Already on the main thread; acting now keeps taps on time.
            hotKey.action()
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey | cmdKey),
                            EventHotKeyID(signature: OSType(0x4E4A_616D), id: id), GetApplicationEventTarget(), 0, &reference)
    }

    deinit {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
    }
}
