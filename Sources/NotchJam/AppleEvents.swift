import AppKit

/// Talks to scriptable apps with plain Apple events, which unlike
/// NSAppleScript can be sent off the main thread.
struct ScriptableApp {
    let bundleID: String

    private var target: NSAppleEventDescriptor { NSAppleEventDescriptor(bundleIdentifier: bundleID) }

    /// Asks for permission the first time, and waits for the answer. Never
    /// launches the app.
    func isAllowed() -> Bool {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty,
              let address = target.aeDesc else { return false }
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, true) == noErr
    }

    /// The permission as it stands, without asking: noErr when allowed.
    func permission() -> OSStatus {
        guard let address = target.aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, false)
    }

    func get(_ object: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        let event = event(AEEventClass(kAECoreSuite), AEEventID(kAEGetData))
        event.setParam(object, forKeyword: keyDirectObject)
        return try? event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 2).paramDescriptor(forKeyword: keyDirectObject)
    }

    func send(_ eventClass: String, _ eventID: String) {
        _ = try? event(Self.code(eventClass), Self.code(eventID)).sendEvent(options: [.noReply, .neverInteract], timeout: 2)
    }

    private func event(_ eventClass: AEEventClass, _ eventID: AEEventID) -> NSAppleEventDescriptor {
        NSAppleEventDescriptor(eventClass: eventClass, eventID: eventID, targetDescriptor: target,
                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    }

    static func property(_ property: String, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        specifier(typeProperty, form: OSType(formPropertyID), key: .init(typeCode: code(property)), container)
    }

    static func every(_ type: String, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        var all = OSType(kAEAll)
        let key = NSAppleEventDescriptor(descriptorType: DescType(typeAbsoluteOrdinal), bytes: &all, length: MemoryLayout<OSType>.size)!
        return specifier(code(type), form: OSType(formAbsolutePosition), key: key, container)
    }

    private static func specifier(_ type: OSType, form: OSType, key: NSAppleEventDescriptor,
                                  _ container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(.init(typeCode: type), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        record.setDescriptor(.init(enumCode: form), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(key, forKeyword: AEKeyword(keyAEKeyData))
        return record.coerce(toDescriptorType: typeObjectSpecifier) ?? record
    }

    static func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}

extension NSAppleEventDescriptor {
    /// The texts in a list of lists, in order. Missing ones become empty.
    var flatTexts: [String] {
        guard descriptorType == typeAEList else { return [stringValue ?? ""] }
        return numberOfItems == 0 ? [] : (1...numberOfItems).flatMap { atIndex($0)?.flatTexts ?? [""] }
    }
}
