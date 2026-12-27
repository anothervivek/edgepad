import AppKit
import CoreAudio

enum Volume {
    private static func device() -> AudioDeviceID {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }
    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static let main: AudioObjectPropertySelector = 0x766D7663 // 'vmvc', the volume the menu bar slider uses

    static func get() -> Double? {
        var a = address(main, kAudioDevicePropertyScopeOutput), v = Float32(0), size = UInt32(4)
        return AudioObjectGetPropertyData(device(), &a, 0, nil, &size, &v) == noErr ? Double(v) : nil
    }
    static func set(_ value: Double) {
        var a = address(main, kAudioDevicePropertyScopeOutput), v = Float32(value)
        AudioObjectSetPropertyData(device(), &a, 0, nil, 4, &v)
        if value > 0, isMuted() { setMuted(false) }
    }
    static func isMuted() -> Bool {
        var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput), v = UInt32(0), size = UInt32(4)
        return AudioObjectGetPropertyData(device(), &a, 0, nil, &size, &v) == noErr && v != 0
    }
    static func setMuted(_ on: Bool) {
        var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput), v: UInt32 = on ? 1 : 0
        AudioObjectSetPropertyData(device(), &a, 0, nil, 4, &v)
    }
}

/// Built-in display only; uses Apple's private DisplayServices framework.
enum Brightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

    private static func display() -> CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n = UInt32(0)
        CGGetOnlineDisplayList(16, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }
    static func get() -> Double? {
        guard let p = dlsym(lib, "DisplayServicesGetBrightness") else { return nil }
        var v = Float(0)
        return unsafeBitCast(p, to: Get.self)(display(), &v) == 0 ? Double(v) : nil
    }
    static func set(_ value: Double) {
        guard let p = dlsym(lib, "DisplayServicesSetBrightness") else { return }
        _ = unsafeBitCast(p, to: Set.self)(display(), Float(value))
    }
}

enum Keys {
    static let marker: Int64 = 0x45444745 // tags our own events so the event tap lets them through

    private static let codes: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26,
        "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "return": 36, "l": 37, "j": 38, "k": 40, "n": 45,
        "m": 46, "minus": 27, "equal": 24, "[": 33, "]": 30, ",": 43, ".": 47, "/": 44, ";": 41, "'": 39, "`": 50, "\\": 42, "delete": 51, "tab": 48, "space": 49, "escape": 53, "left": 123, "right": 124, "down": 125, "up": 126,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109,
        "f11": 103, "f12": 111]

    static func parse(_ combo: String) -> (CGKeyCode, CGEventFlags)? {
        var flags: CGEventFlags = [], code: CGKeyCode?
        for part in combo.lowercased().split(separator: "+") {
            switch part {
            case "cmd": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "option": flags.insert(.maskAlternate)
            case "ctrl": flags.insert(.maskControl)
            default:
                guard let c = codes[String(part)] else { return nil }
                code = c
                if c >= 96 { flags.insert(.maskSecondaryFn) }  // arrows and F-keys carry fn
                if c >= 123 { flags.insert(.maskNumericPad) }
            }
        }
        return code.map { ($0, flags) }
    }

    /// The combo for a recorded key press, or nil if the key can't be used.
    static func combo(_ e: NSEvent) -> String? {
        guard let key = codes.first(where: { $0.value == e.keyCode })?.key else { return nil }
        let f = e.modifierFlags
        return ((f.contains(.control) ? ["ctrl"] : []) + (f.contains(.option) ? ["option"] : []) + (f.contains(.shift) ? ["shift"] : [])
            + (f.contains(.command) ? ["cmd"] : []) + [key]).joined(separator: "+")
    }
    static func pretty(_ combo: String) -> String {
        let names = ["cmd": "⌘", "shift": "⇧", "option": "⌥", "ctrl": "⌃", "left": "←", "right": "→", "up": "↑", "down": "↓", "minus": "−", "equal": "=",
                     "space": "Space", "tab": "⇥", "return": "↩", "delete": "⌫", "escape": "esc"]
        return combo.split(separator: "+").map { names[String($0)] ?? $0.uppercased() }.joined()
    }

    static func press(_ combo: String) {
        guard let (code, flags) = parse(combo) else { return }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            e?.flags = flags   // set explicitly, so the held trigger key is not mixed in
            e?.setIntegerValueField(.eventSourceUserData, value: marker)
            e?.post(tap: .cghidEventTap)   // system shortcuts are only seen from here
        }
    }

    /// 16 play/pause, 17 next, 18 previous
    static func media(_ key: Int) {
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                               timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                               data1: (key << 16) | (state << 8), data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
