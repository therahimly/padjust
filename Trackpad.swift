import Foundation

private typealias FrameCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32

private let frameCallback: FrameCallback = { _, data, count, _, _ in
    // MTTouch layout: 96 bytes; id @16, state @20, normalised x @32, y @36, major axis (mm) @60.
    var touches: [Touch] = []
    if let data {
        for i in 0..<Int(max(count, 0)) {
            let p = data + i * 96
            let state = p.load(fromByteOffset: 20, as: Int32.self)
            guard state == 3 || state == 4 else { continue }   // finger is on the surface
            touches.append(Touch(id: p.load(fromByteOffset: 16, as: Int32.self),
                                 x: p.load(fromByteOffset: 32, as: Float.self),
                                 y: p.load(fromByteOffset: 36, as: Float.self),
                                 major: p.load(fromByteOffset: 60, as: Float.self)))
        }
    }
    Trackpad.shared.pass(touches)
    return 0
}

/// Raw touches of the built-in trackpad through the private MultitouchSupport framework.
final class Trackpad {
    static let shared = Trackpad()
    var onTouches: (([Touch]) -> Void)?

    private let lock = NSLock()
    private var waiting: [[Touch]] = []
    /// Should the main thread be late, it gets where the fingers are now, not everywhere they have been. No finger is ever skipped.
    fileprivate func pass(_ t: [Touch]) {
        lock.lock(); defer { lock.unlock() }
        if let old = waiting.last, !t.isEmpty, old.map(\.id) == t.map(\.id) { waiting[waiting.count - 1] = t; return }
        waiting.append(t)
        if waiting.count == 1 { DispatchQueue.main.async(execute: deliver) }
    }
    private func deliver() {
        lock.lock(); let all = waiting; waiting = []; lock.unlock()
        for t in all { onTouches?(t) }
    }

    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias IsBuiltIn = @convention(c) (UnsafeRawPointer) -> Bool
    private typealias Register = @convention(c) (UnsafeRawPointer, FrameCallback) -> Void
    private typealias Start = @convention(c) (UnsafeRawPointer, Int32) -> Int32
    private typealias Stop = @convention(c) (UnsafeRawPointer) -> Int32

    private let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private var list: CFArray?               // keeps the device objects alive
    private var devices: [UnsafeRawPointer] = []

    private func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        lib.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }

    #if DRIVE
    func inject(_ t: [Touch]) { pass(t) }
    #endif

    @discardableResult
    func start() -> Bool {
        #if DRIVE
        return true
        #endif
        stop()
        guard let create = symbol("MTDeviceCreateList", CreateList.self),
              let builtIn = symbol("MTDeviceIsBuiltIn", IsBuiltIn.self),
              let register = symbol("MTRegisterContactFrameCallback", Register.self),
              let start = symbol("MTDeviceStart", Start.self),
              let array = create()?.takeRetainedValue() else { return false }
        list = array
        for i in 0..<CFArrayGetCount(array) {
            guard let d = CFArrayGetValueAtIndex(array, i), builtIn(d) else { continue }
            register(d, frameCallback)
            if start(d, 0) == 0 { devices.append(d) }
        }
        return !devices.isEmpty
    }

    func stop() {
        let unregister = symbol("MTUnregisterContactFrameCallback", Register.self)
        let stop = symbol("MTDeviceStop", Stop.self)
        for d in devices { unregister?(d, frameCallback); _ = stop?(d) }
        devices = []
        list = nil
    }
}
