import SwiftUI
import XM5DSP

enum VisualMode: String, CaseIterable { case spectrum, circular, waveform, artwork, lcd, response
    var title: String {
        switch self {
        case .spectrum: "Classic"
        case .circular: "Circular"
        case .waveform: "Waveform"
        case .artwork: "Album art"
        case .lcd: "LCD"
        case .response: "Response"
        }
    }
}

struct AnalyzerView: View {
    @Environment(AppModel.self) private var model
    @Environment(MusicController.self) private var music
    @ViewState private var mode: VisualMode = .spectrum
    @ViewState private var showTools = true

    var body: some View {
        @Bindable var model = model
        let ring = model.settings.analyzerShowsInput ? model.processor.inputRing : model.processor.outputRing

        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 14) {
                HStack {
                    SegmentedSwitch(selection: $mode, options: VisualMode.allCases.map { ($0, $0.title) })
                    Spacer()
                    SegmentedSwitch(selection: $model.settings.analyzerShowsInput, options: [(false, "Post-EQ"), (true, "Pre-EQ")])
                    Button { withAnimation { showTools.toggle() } } label: { Image(systemName: "sidebar.right") }
                        .buttonStyle(HardwareButtonStyle(lit: showTools, compact: true)).help("Show/hide the test signal panel")
                        .accessibilityLabel("Toggle test signal panel")
                    Button { NSApp.keyWindow?.toggleFullScreen(nil) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                        .buttonStyle(HardwareButtonStyle(compact: true)).help("Full screen").accessibilityLabel("Full screen")
                }
                Panel(title: mode == .response ? "EQ frequency response" : "Real-time analyser",
                      annotation: mode == .response ? "ANALYTIC" : "FFT 4096 · HANN · \(Fmt.rate(model.sampleRate)) kHz · \(model.settings.analyzerShowsInput ? "INPUT" : "OUTPUT")",
                      screws: true) {
                    ZStack {
                        switch mode {
                        case .spectrum:
                            SpectrumView(ring: ring, sampleRate: model.sampleRate, bands: 48, segments: 28)
                        case .waveform:
                            WaveformView(ring: ring)
                        case .circular:
                            CircularSpectrum(ring: ring, sampleRate: model.sampleRate, artwork: music.monitor.artwork, tint: music.artworkTint)
                        case .artwork:
                            ArtworkReactive(ring: ring, sampleRate: model.sampleRate, artwork: music.monitor.artwork, tint: music.artworkTint)
                        case .lcd:
                            LCDPlayback(ring: ring, sampleRate: model.sampleRate, snapshot: music.snapshot)
                        case .response:
                            ResponseCurveView(filters: model.filterSpecs, sampleRate: model.sampleRate, dbRange: 15, dimmed: !model.settings.eqEnabled)
                        }
                        if mode != .response && mode != .lcd && !model.signalPresent {
                            Text(model.session == nil ? "ENGINE OFF — NO AUDIO DATA" : "NO SIGNAL")
                                .font(Theme.lcd(11, weight: .bold)).foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            if showTools { TestSignalPanel().frame(width: 280).transition(.move(edge: .trailing).combined(with: .opacity)) }
        }
    }
}

/// Built-in signal generator. Its output is mixed into the real engine input, so it exercises the
/// whole path: DSP → limiter → bypass → output device.
struct TestSignalPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Panel(title: "Test signal", annotation: "VERIFY ENGINE") {
            VStack(alignment: .leading, spacing: 14) {
                Text("Plays through the real DSP chain and output device. Use it to hear EQ vs bypass and check the analyser responds. Start at a low volume.")
                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                Picker("Waveform", selection: $model.generator.waveform) {
                    ForEach(GeneratorSettings.Waveform.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.menu)
                if model.generator.waveform == .sine {
                    VStack(alignment: .leading, spacing: 4) {
                        InstrumentLabel("Frequency · \(Fmt.hzLong(model.generator.frequency))", size: 8)
                        Slider(value: Binding(get: { log10(model.generator.frequency) }, set: { model.generator.frequency = pow(10, $0).rounded() }),
                               in: log10(20)...log10(20000))
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    InstrumentLabel("Level · \(Int(model.generator.levelDB)) dBFS", size: 8)
                    Slider(value: $model.generator.levelDB, in: -48 ... -6, step: 1)
                }
                HStack {
                    LEDToggle(isOn: $model.generator.enabled, title: model.generator.enabled ? "Generator on" : "Generator off")
                    Spacer()
                    LEDToggle(isOn: $model.settings.eqEnabled, title: "EQ (A/B)")
                }
                if model.generator.enabled && !model.settings.systemWideEnabled {
                    Advisory(icon: "info.circle", text: "System-wide processing is off, so only the generator is routed through the engine.")
                }
                Divider().overlay(Theme.chrome.opacity(0.12))
                EngineStatsBlock()
            }
        }
    }
}

struct EngineStatsBlock: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            InstrumentLabel("Engine measurements", size: 8, color: Theme.ice)
            stat("DSP load (avg)", String(format: "%.2f %%", model.dspLoad * 100))
            stat("DSP load (peak)", String(format: "%.2f %%", model.dspLoadPeak * 100))
            stat("Overloads", "\(model.overloads)")
            stat("Latency (est.)", model.latencyMs.map { String(format: "%.1f ms", $0) } ?? "—")
            stat("Buffer", model.session.map { "\($0.bufferFrames) frames" } ?? "—")
            stat("Tap format", model.session?.tapFormatDescription ?? "—")
            Button("Reset counters") { model.resetDiagnostics() }.buttonStyle(HardwareButtonStyle(compact: true))
        }
    }
    private func stat(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(v).font(Theme.lcd(10.5, weight: .semibold)).foregroundStyle(Theme.cyan)
        }
    }
}
