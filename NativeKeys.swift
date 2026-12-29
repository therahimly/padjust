import AppKit
import ApplicationServices

/// Presses the Mac's own volume/brightness keys, so macOS shows its real panel.
/// Shift+Option makes each press a quarter step (1/64 of the range).
enum NativeKeys {
    static let steps: Float = 64
    static var allowed: Bool { AXIsProcessTrusted() }

    static func requestAccess() {
        guard !allowed else { return }
        // Drops what an older version was given, or macOS shows it as allowed and asks nothing.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "Accessibility", Bundle.main.bundleIdentifier ?? "local.padjust"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        p.terminationHandler = { _ in DispatchQueue.main.async { prompt() } }
        do { try p.run() } catch { prompt() }
    }

    private static func prompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func press(volume: Bool, up: Bool, count: Int = 1) {
        for _ in 0..<count { post((volume ? 0 : 2) + (up ? 0 : 1), [.shift, .option]) }   // NX_KEYTYPE_SOUND_UP/DOWN, BRIGHTNESS_UP/DOWN
    }

    static func mute() { post(7, []) }              // NX_KEYTYPE_MUTE

    private static func post(_ key: Int, _ extra: NSEvent.ModifierFlags) {
            for phase in [0xA, 0xB] {               // down, up
                let flags = NSEvent.ModifierFlags(rawValue: UInt(phase << 8)).union(extra)
                NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                   timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                   data1: key << 16 | phase << 8, data2: -1)?
                    .cgEvent?.post(tap: .cghidEventTap)
            }
    }
}
