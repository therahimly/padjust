import AppKit
import CoreAudio
import AudioToolbox
import CoreGraphics
import Foundation

enum Volume {
    private static func address(_ sel: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        .init(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static var device: AudioObjectID? {
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var id = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        let r = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return r == noErr && id != 0 ? id : nil
    }

    /// What is playing, e.g. "MacBook Pro Speakers"; Apple's panel shows it too.
    static var output: String? {
        guard let device else { return nil }
        var addr = address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal), name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    static func get() -> Float? {
        #if DRIVE
        return Drive.level(.volume)
        #endif
        guard let device else { return nil }
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var settable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(device, &addr, &settable) == noErr, settable.boolValue else { return nil }
        var v = Float(0), size = UInt32(MemoryLayout<Float>.size)
        return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    /// The level, or nothing while it is muted.
    static var heard: Float? {
        #if DRIVE
        return Drive.muted ? 0 : Drive.level(.volume)
        #endif
        guard let device, let level = get() else { return nil }
        var addr = address(kAudioDevicePropertyMute), muted: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        let known = AudioObjectHasProperty(device, &addr) && AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &muted) == noErr
        return known && muted != 0 ? 0 : level
    }

    private static var beforeMute: Float = 0.25

    /// Mutes or unmutes; returns the level now heard, nil when the output has no volume control.
    static func toggleMute() -> Float? {
        #if DRIVE
        Drive.muted.toggle(); return heard
        #endif
        guard let device, let level = get() else { return nil }
        var addr = address(kAudioDevicePropertyMute), muted: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        let hasMute = AudioObjectHasProperty(device, &addr) && AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &muted) == noErr
        if (hasMute && muted != 0) || level <= 0.001 {
            let back = level > 0.001 ? level : beforeMute
            set(back)                       // also clears the mute switch
            return back
        }
        beforeMute = level
        guard hasMute else { set(0); return 0 }
        muted = 1
        AudioObjectSetPropertyData(device, &addr, 0, nil, size, &muted)
        return 0
    }

    static func set(_ value: Float) {
        #if DRIVE
        Drive.muted = false; return Drive.put(.volume, value)
        #endif
        guard let device else { return }
        var v = value
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float>.size), &v)
        var mute: UInt32 = value <= 0.001 ? 1 : 0
        var muteAddr = address(kAudioDevicePropertyMute)
        if AudioObjectHasProperty(device, &muteAddr) {
            AudioObjectSetPropertyData(device, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &mute)
        }
    }
}

/// Built-in display brightness. macOS has no public API for this, hence the private framework.
enum Brightness {
    private typealias Getter = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Setter = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getter = lib.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: Getter.self) }
    private static let setter = lib.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: Setter.self) }

    static var display: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return nil }
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static func get() -> Float? {
        #if DRIVE
        return Drive.level(.brightness)
        #endif
        guard let display, let getter else { return nil }
        var v = Float(0)
        return getter(display, &v) == 0 ? v : nil
    }

    static func set(_ value: Float) {
        #if DRIVE
        return Drive.put(.brightness, value)
        #endif
        guard let display, let setter else { return }
        _ = setter(display, value)
    }
}

/// Sets levels away from the main thread: brightness alone takes 3 ms, and a speaker over Bluetooth can take far longer.
/// Only the latest value of each counts.
enum Later {
    private static let queue = DispatchQueue(label: "levels", qos: .userInteractive), lock = NSLock()
    private static var wanted: [Role: Float] = [:], busy = false
    private(set) static var last = 0.0          // when a level was last set

    static func set(_ r: Role, _ v: Float) {
        lock.lock(); defer { lock.unlock() }
        last = ProcessInfo.processInfo.systemUptime
        wanted[r] = v
        if !busy { busy = true; queue.async(execute: run) }
    }
    private static func run() {
        while true {
            lock.lock()
            guard let (r, v) = wanted.first else { busy = false; lock.unlock(); return }
            wanted[r] = nil
            lock.unlock()
            switch r { case .volume: Volume.set(v); case .brightness: Brightness.set(v); case .keyboard: KeyboardLight.set(v); case .apps: break }
        }
    }
    static func ask<T>(_ what: @escaping () -> T, then: @escaping (T) -> Void) {
        queue.async { let v = what(); DispatchQueue.main.async { then(v) } }
    }
}

/// With "Tap to click" on, an edge tap would also click whatever is under the pointer.
/// This drops that one click; it works only with Accessibility access.
/// It has a thread of its own: every click on the Mac waits for it, so it must never wait for the app.
enum ClickFilter {
    private static var port: CFMachPort?
    private static var until = 0.0, dropping = false
    private static let lock = NSLock()

    static func dropNextClick() { lock.lock(); until = ProcessInfo.processInfo.systemUptime + 0.3; lock.unlock() }

    static func start() {
        #if DRIVE
        return
        #endif
        guard port == nil else { return }
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue | 1 << CGEventType.leftMouseUp.rawValue)
        port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, _ in
            ClickFilter.lock.lock(); defer { ClickFilter.lock.unlock() }
            switch type {
            case .leftMouseDown where ProcessInfo.processInfo.systemUptime < ClickFilter.until: ClickFilter.dropping = true; return nil
            case .leftMouseUp where ClickFilter.dropping: ClickFilter.dropping = false; return nil
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                if let p = ClickFilter.port, NativeKeys.allowed { CGEvent.tapEnable(tap: p, enable: true) }
            default: break
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil)
        guard let port, let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return }
        let t = Thread { CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes); CFRunLoopRun() }
        t.qualityOfService = .userInteractive
        t.start()
    }
}

/// Keyboard backlight, through the private CoreBrightness framework.
enum KeyboardLight {
    private static let client: NSObject? = {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        guard let c = (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init(),
              ["copyKeyboardBacklightIDs", "brightnessForKeyboard:", "setBrightness:forKeyboard:", "isKeyboardBuiltIn:"].allSatisfy({ c.responds(to: Selector(($0))) })
        else { return nil }
        return c
    }()

    private static var keyboard: UInt64? {
        guard let client else { return nil }
        let ids = (client.perform(Selector(("copyKeyboardBacklightIDs")))?.takeRetainedValue() as? [NSNumber])?.map(\.uint64Value) ?? []
        let s = Selector(("isKeyboardBuiltIn:")), f = unsafeBitCast(client.method(for: s), to: (@convention(c) (NSObject, Selector, UInt64) -> Bool).self)
        return ids.first { f(client, s, $0) } ?? ids.first
    }

    static func get() -> Float? {
        #if DRIVE
        return Drive.level(.keyboard)
        #endif
        guard let client, let keyboard else { return nil }
        let s = Selector(("brightnessForKeyboard:"))
        return unsafeBitCast(client.method(for: s), to: (@convention(c) (NSObject, Selector, UInt64) -> Float).self)(client, s, keyboard)
    }

    static func set(_ value: Float) {
        #if DRIVE
        return Drive.put(.keyboard, value)
        #endif
        guard let client, let keyboard else { return }
        let s = Selector(("setBrightness:forKeyboard:"))
        _ = unsafeBitCast(client.method(for: s), to: (@convention(c) (NSObject, Selector, Float, UInt64) -> Bool).self)(client, s, value, keyboard)
    }
}
