import AppKit
import Foundation

/// Status of the macOS "System Audio Recording" permission that process taps require.
///
/// Apple provides no public API to query this permission. As a *diagnostic hint only*, we
/// look up the TCC preflight function at runtime; if it is unavailable the status is
/// `.unknown`. The engine never depends on this check: the system shows its own prompt
/// the first time the tap starts.
public enum CapturePermission: Equatable, Sendable {
    case authorized, denied, unknown

    public static func current() -> CapturePermission {
        typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
        guard let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW),
              let sym = dlsym(handle, "TCCAccessPreflight") else { return .unknown }
        let preflight = unsafeBitCast(sym, to: Preflight.self)
        switch preflight("kTCCServiceAudioCapture" as CFString, nil) {
        case 0: return .authorized
        case 1: return .denied
        default: return .unknown
        }
    }

    @MainActor
    public static func openSystemSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy",
        ]
        for s in urls { if let u = URL(string: s), NSWorkspace.shared.open(u) { return } }
    }
}
