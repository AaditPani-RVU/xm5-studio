import AppKit
import SwiftUI
import XM5Control

/// `XM5Studio --snapshot <dir>` renders every section offscreen to PNG and exits.
/// Used for visual QA and documentation; the audio engine is not started in this mode.
@MainActor
enum SnapshotRenderer {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot") else { return }
        let dir = URL(fileURLWithPath: i + 1 < args.count ? args[i + 1] : "snapshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = AppModel.shared
        HeadphoneModel.suppressHardware = true
        for section in Section.allCases {
            model.section = section
            let view = RootView().environment(model).environment(MusicController.shared).frame(width: 1280, height: 840).preferredColorScheme(.dark)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            if let img = renderer.nsImage, let tiff = img.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("\(section.rawValue).png"))
            }
        }
        // Headphone control, connected to a simulated pair (no Bluetooth is touched in snapshot mode).
        HeadphoneModel.shared.installSimulatedSession()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        for (name, mode) in [("headphones-connected", NoiseMode.ambient), ("headphones-nc", .noiseCancelling)] {
            HeadphoneModel.shared.installSimulatedSession(mode: mode)
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            let content = HeadphoneControlContent().padding(18).frame(width: 1060, alignment: .topLeading)
                .background(StudioBackground()).preferredColorScheme(.dark)
            let r = ImageRenderer(content: content)
            r.scale = 1
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("\(name).png"))
            }
        }
        let menu = ImageRenderer(content: MenuBarPanel().environment(model).environment(MusicController.shared).preferredColorScheme(.dark))
        if let img = menu.nsImage, let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: dir.appendingPathComponent("menubar.png"))
        }
        exit(0)
    }
}
