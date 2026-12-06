import Foundation
import Testing
@testable import XM5Core
import XM5DSP

@Suite("Presets and persistence")
struct CoreTests {
    @Test func factoryPresetsAreWellFormed() {
        let all = BuiltInPresets.all
        #expect(Set(all.map(\.id)).count == all.count)
        for name in ["Sony Reference", "Extra Bass", "Balanced", "Vocal Clarity", "Rock", "Electronic",
                     "Classical", "Warm", "Studio Neutral", "Custom", "XM5 Warm Bass"] {
            #expect(all.contains { $0.name == name }, "missing \(name)")
        }
        #expect(Set(all.map(\.name)).count == all.count, "preset names must be unique")
        #expect(all.count >= 40)
        for p in all {
            #expect(p.graphicGains.count == 10)
            #expect(p.graphicGains.allSatisfy { EQPreset.gainRange.contains($0) })
        }
    }

    @Test func libraryOperations() {
        var lib = PresetLibrary(customPresets: [])
        let factory = BuiltInPresets.sonyReferenceID
        #expect(!lib.canDelete(factory))
        let ok864 = lib.delete(BuiltInPresets.customID); #expect(!ok864)
        let ok377 = lib.update(lib.preset(factory)!); #expect(!ok377)

        let dup = lib.duplicate(BuiltInPresets.xm5WarmBassID)!
        #expect(dup.name == "XM5 Warm Bass Copy")
        #expect(!dup.isBuiltIn)
        #expect(dup.graphicGains == lib.preset(BuiltInPresets.xm5WarmBassID)!.graphicGains)
        let ok511 = lib.rename(dup.id, to: "Commute"); #expect(ok511)
        #expect(lib.preset(dup.id)?.name == "Commute")
        let dup2 = lib.duplicate(dup.id)!
        let ok732 = lib.rename(dup2.id, to: "Commute"); #expect(ok732)
        #expect(lib.preset(dup2.id)?.name == "Commute 2")
        let ok196 = lib.delete(dup.id); #expect(ok196)
        #expect(lib.preset(dup.id) == nil)
    }

    @Test func persistenceRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xm5-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = StateStore(directory: dir)
        #expect(store.load() == nil)

        var lib = PresetLibrary(customPresets: [])
        var p = lib.add(EQPreset(name: "Night", mode: .parametric, preampDB: -4, clearBassDB: 3))
        p.parametricBands[1].gainDB = 5.5
        lib.update(p)

        var state = PersistedState()
        state.customPresets = lib.customPresets
        state.deviceProfiles = [DeviceProfile(deviceUID: "BuiltInHeadphoneOutputDevice", lastKnownName: "External Headphones",
                                              kind: .xm5Wired, presetID: p.id)]
        state.settings.bufferFrames = 256
        state.settings.outputSelection = .device(uid: "abc")
        state.lastPresetID = p.id
        try store.save(state)

        let loaded = try #require(store.load())
        let lib2 = PresetLibrary(customPresets: loaded.customPresets)
        #expect(lib2.preset(p.id) == p)
        #expect(loaded.deviceProfiles.first?.kind == .xm5Wired)
        #expect(loaded.settings.bufferFrames == 256)
        #expect(loaded.settings.outputSelection == .device(uid: "abc"))
        #expect(loaded.lastPresetID == p.id)
    }

    @Test func corruptStateIsQuarantined() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xm5-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = StateStore(directory: dir)
        try Data("{not json".utf8).write(to: store.fileURL)
        #expect(store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    @Test func compilerLayoutAndHeadroom() {
        var p = EQPreset(name: "t")
        p.graphicGains[0] = 6
        p.clearBassDB = 4
        let f = DSPCompiler.filters(for: p)
        #expect(f.count == 12)
        #expect(f[0].type == .highPass && f[0].enabled)
        #expect(f[1].type == .lowShelf && f[1].gainDB == 4)
        #expect(f[2].frequency == 32 && f[2].gainDB == 6)
        let eff = DSPCompiler.effectivePreamp(for: p, autoHeadroom: true, sampleRate: 48000)
        let peak = FrequencyResponse.maxGainDB(filters: f, sampleRate: 48000)
        #expect(peak > 6)
        #expect(abs(eff + peak) < 1e-9)
        #expect(DSPCompiler.effectivePreamp(for: p, autoHeadroom: false, sampleRate: 48000) == 0)

        p.mode = .parametric
        #expect(DSPCompiler.filters(for: p).count == 2 + p.parametricBands.count)
    }

    @Test func clearBassIsAShelfNotABroadbandGain() {
        var p = EQPreset(name: "cb"); p.clearBassDB = 8
        let f = DSPCompiler.filters(for: p)
        let r = FrequencyResponse.responseDB(filters: f, sampleRate: 48000, frequencies: [40, 1000, 10000])
        #expect(r[0] > 6)
        #expect(abs(r[1]) < 0.3)
        #expect(abs(r[2]) < 0.05)
    }
}
