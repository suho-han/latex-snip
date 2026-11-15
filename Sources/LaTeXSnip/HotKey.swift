import Carbon.HIToolbox
import AppKit

/// Global hot keys through Carbon's RegisterEventHotKey.
/// This API needs no Accessibility permission, unlike event taps.
public final class HotKeyCenter {
    public static let shared = HotKeyCenter()

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var action: (() -> Void)?

    private init() {}

    @discardableResult
    public func register(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) -> Bool {
        unregister()
        self.action = action

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, _, userData in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { center.action?() }
            return noErr
        }

        let installStatus = InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, userData, &handlerRef)
        guard installStatus == noErr else {
            Log.shared.write("hotkey: InstallEventHandler failed (\(installStatus))")
            return false
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x4C534E50), id: 1) // 'LSNP'
        let registerStatus = RegisterEventHotKey(keyCode, modifiers, hotKeyID,
                                                 GetApplicationEventTarget(), 0, &hotKeyRef)
        guard registerStatus == noErr else {
            Log.shared.write("hotkey: RegisterEventHotKey failed (\(registerStatus)) for keyCode=\(keyCode) modifiers=\(modifiers)")
            if let handlerRef { RemoveEventHandler(handlerRef) }
            handlerRef = nil
            return false
        }
        Log.shared.write("hotkey: registered keyCode=\(keyCode) modifiers=\(modifiers)")
        return true
    }

    public func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
        if let handlerRef { RemoveEventHandler(handlerRef) }
        handlerRef = nil
        action = nil
    }
}

public enum HotKeyNames {
    // Carbon modifier masks
    public static let cmd = UInt32(cmdKey)
    public static let shift = UInt32(shiftKey)
    public static let option = UInt32(optionKey)
    public static let control = UInt32(controlKey)

    private static let ansiKeyCodes: [UInt32: String] = [
        0: "A", 11: "B", 8: "C", 2: "D", 14: "E", 3: "F", 5: "G", 4: "H",
        34: "I", 38: "J", 40: "K", 37: "L", 46: "M", 45: "N", 31: "O", 35: "P",
        12: "Q", 15: "R", 1: "S", 17: "T", 32: "U", 9: "V", 13: "W", 7: "X",
        16: "Y", 6: "Z", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6",
        26: "7", 28: "8", 25: "9", 29: "0", 49: "Space", 36: "Return", 53: "Esc",
    ]

    public static func name(forKeyCode code: UInt32) -> String {
        ansiKeyCodes[code] ?? "#\(code)"
    }

    public static func describe(keyCode: UInt32, modifiers: UInt32) -> String {
        var text = ""
        if modifiers & control != 0 { text += "\u{2303}" }
        if modifiers & option != 0 { text += "\u{2325}" }
        if modifiers & shift != 0 { text += "\u{21E7}" }
        if modifiers & cmd != 0 { text += "\u{2318}" }
        return text + name(forKeyCode: keyCode)
    }
}
