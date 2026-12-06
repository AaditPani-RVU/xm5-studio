import CoreBluetooth
import Foundation

/// macOS gates Bluetooth behind a privacy permission (Privacy & Security › Bluetooth).
public enum BluetoothAccess {
    public enum Status: Sendable { case allowed, denied, notDetermined }

    public static var status: Status {
        switch CBManager.authorization {
        case .allowedAlways: .allowed
        case .denied, .restricted: .denied
        case .notDetermined: .notDetermined
        @unknown default: .notDetermined
        }
    }

    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!
}
