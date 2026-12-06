# XM5 Studio for macOS

A native macOS (14.2+, Apple Silicon) system-wide equaliser and audio control centre, designed around
the Sony WH-1000XM5 (wired or Bluetooth) and usable with any output. Swift, SwiftUI, Core Audio, Accelerate.
No dependencies, accounts, analytics or network access.

The look borrows from 2000s Sony hardware: brushed-aluminium faceplate, blue-backlit seven-segment LCDs,
segmented spectrum displays, chrome faders and knobs, and a jog dial for presets. It's an original design
with no Sony logos or assets.

## Quick start

```sh
scripts/build_app.sh             # builds and ad-hoc signs build/XM5 Studio.app
open "build/XM5 Studio.app"
scripts/build_app.sh --install   # optional: copy to /Applications (recommended for Launch at Login)
scripts/test.sh                  # 51 unit tests (DSP, presets/persistence, Music module, headphone control)
swift run -c release xm5-bench           # DSP CPU benchmark (generated pink noise, 22 filters)
swift run xm5-bench devices              # list output devices as XM5 Studio sees them
```

On first launch macOS asks for **System Audio Recording** (Privacy & Security › Screen & System Audio Recording).
Allow it, or the engine can't receive app audio.
Ad-hoc signatures change on every rebuild, so macOS may ask again after each `build_app.sh`. Install once to
/Applications and keep that copy to avoid this; a Developer ID signature (`SIGN_IDENTITY=…`) removes it entirely.

Requirements: Command Line Tools (Swift 6) are enough; Xcode isn't required.

## How system-wide EQ works

```
 Spotify / Music / Safari / VLC …
            │  (their normal output)
            ▼
 Core Audio process tap  ── global stereo tap, excludes XM5 Studio, "muted while tapped"
            │
 private aggregate device  = [physical output] + [tap]   (drift-compensated, clocked by the output)
            │  IOProc on Core Audio's real-time thread
            ▼
 DSPProcessor: test generator → preamp → Clear Bass → 10-band graphic or ≤20 parametric biquads
               → peak limiter → bypass crossfade → meters / analyser rings
            │
            ▼
 Physical output (External Headphones = your wired XM5, or the XM5 over Bluetooth)
```

* **No virtual driver.** macOS 14.2 added process taps (`AudioHardwareCreateProcessTap`), which capture app audio
  directly. BlackHole or a custom HAL driver would add an install step, a second device to choose in Sound settings,
  and a way to end up silent if XM5 Studio isn't running. With a tap, apps keep playing to their normal device. The tap
  silences them only *while XM5 Studio is reading*, so if the app quits or crashes, audio falls back to the plain path
  immediately.
* **Honest status.** "SYSTEM-WIDE EQ ACTIVE" appears only while the IOProc is actually receiving callbacks
  (a heartbeat watchdog reports *ENGINE STALLED* otherwise). Other states: *PROCESSING BYPASSED*,
  *TEST SIGNAL ONLY*, *AUDIO ROUTING UNAVAILABLE* (with the Core Audio error), *PERMISSION REQUIRED*,
  *OUTPUT DEVICE DISCONNECTED*, *ENGINE OFF*. There is no "virtual device not installed" state because no virtual device is needed.
* **Latency** ≈ 2 × buffer + device latency + safety offset (≈ 22 ms at 512 frames / 48 kHz; choose 128–1024 in
  Settings). Bluetooth adds its own codec delay on top.

### Wired vs Bluetooth XM5

* **Wired (3.5 mm):** macOS sees *External Headphones* (`BuiltInHeadphoneOutputDevice`) and can't tell which headphones
  are connected, so XM5 Studio asks you to confirm ("Is this your WH-1000XM5 on the cable?"). Over the cable, Sony's app EQ
  doesn't apply, so XM5 Studio is the only EQ in the path. The XM5 sounds different powered on (noise cancelling active)
  vs off (passive), so tune in the state you listen in.
* **Bluetooth:** a device named "WH-1000XM5" is offered as a *suggestion* you confirm. A name match alone is never trusted.
  XM5 Studio can't read or change the EQ stored in the headphones, so turn off Sony's Headphones Connect EQ to avoid
  stacking two curves. XM5 Studio's profile is the source of truth for its own processing.
* Each output device has its own profile (XM5 wired / XM5 Bluetooth / other headphones / speakers) and remembered preset,
  switched automatically when the device changes.

## Headphone control (noise cancelling, ambient sound, battery)

Sony's Headphones Connect app doesn't exist for macOS, so the **Headphones** section (⌘0) talks to the headphones
directly over their Bluetooth control channel (RFCOMM, Sony's "MDR" V2 protocol, the same one the phone app uses).

* **Noise cancelling / Ambient sound / Off**, ambient level (1–20) and *Focus on voice*, plus battery level.
  Button presses on the headphones are reflected in the app live.
* It is **only a control link**. Audio routing and the EQ are untouched, so sound can keep playing over the 3.5 mm
  cable while you change noise cancelling here. Pair the headphones with the Mac first (System Settings › Bluetooth).
* The headphones accept **one controller at a time**: quit Headphones Connect on your phone if connecting times out.
* First use asks for **Bluetooth** access (Privacy & Security › Bluetooth). Nothing is sent anywhere.
* Which parameter block a model speaks is probed at connect time (WH-1000XM5 uses the dual NC/ambient block); a
  model that answers none still connects and shows battery.
* Code: `Sources/XM5Control` (framing, messages, session, IOBluetooth transport). The session is tested against
  packets captured from a real V2 Sony device and against a simulated headphone (`SimulatedHeadphones`).
* Protocol reference: the open-source [SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient) (libmdr).

## DSP

* RBJ cookbook biquads (peaking, low/high shelf, low/high pass, notch) in Double precision, transposed direct form II.
* 10-band graphic (32 Hz – 16 kHz, Q 1.41, ±12 dB) or up to 20 parametric bands (type, frequency, gain, Q, per-band enable).
  Drag nodes directly on the response curve.
* **Clear Bass:** a 105 Hz low shelf (Q 0.65). While boosting, an 18 Hz subsonic high-pass engages, so the boost goes to
  audible bass rather than wasted infrasonic headroom. It is a frequency-dependent shelf, not a volume increase (tested).
* **Gain staging:** preamp (−18…+6 dB) plus optional *auto headroom* (preamp lowered by the curve's highest boost),
  a −0.3 dBFS instant-attack/80 ms-release stereo-linked limiter, and a hard clamp as a last resort.
* **Real-time safety:** no allocation, locks (only `trylock` on a parameter mailbox), Objective-C or I/O on the audio thread.
  Parameters glide (20 ms one-pole, coefficients redesigned every 32 samples). Topology/enable changes crossfade per stage (15 ms),
  bypass crossfades in 20 ms and is bit-exact once complete. Non-finite filter state self-resets.
* **Cost:** worst case (22 filters + limiter + generator) ≈ 0.4 % of one core, at 230× real time (`xm5-bench`).

## Verification

`scripts/test.sh` covers:
* coefficient correctness (centre gains, shelf midpoints, −3 dB pass corners, notch depth) and a stability sweep of 2,430
  parameter combinations × 6 filter types;
* processed sine RMS matching the analytic response at 5 frequencies within 0.1 dB, plus preamp accuracy;
* bypass bit-exactness, and that EQ changes the output while bypass restores it;
* limiter ceiling with +24 dB of boost, the clamp without the limiter, click-free glides through gain jumps, topology changes and
  bypass, finite output under noise with 24 extreme filters;
* analyser calibration (a full-scale sine reads 0 dBFS in the right band);
* preset library rules (factory presets immutable, unique naming, duplicate/rename/delete), JSON round-trip, corrupt-file quarantine;
* Music module: genre classification, auto-EQ policy, listening accumulator, history store, Apple Event parsing, injection-safe IDs.

In the app, the *Visualiser › Test signal* panel injects sine / pink / white noise / log sweep into the real engine input,
so you can hear and see EQ vs bypass through your headphones. *Engine measurements* shows DSP load (average and peak),
overloads (`kAudioDeviceProcessorOverload`), estimated latency, buffer and tap format.

## Apple Music companion (optional)

Off by default; enable it in *Settings › Music integration* or the **Music** section. It uses Music.app's public scripting
dictionary (Automation permission), not private APIs: now playing with artwork, transport, library and playlists, an opt-in local
listening history, auto-EQ by genre tag (38 genre categories, each with its own factory preset), a mini player (⌥⌘M), and five engine-driven visualisers.
Full details, the answers to the feasibility questions, and why Auto-Mix was **not** built: [MUSIC_FEASIBILITY.md](MUSIC_FEASIBILITY.md).

## Project layout

```
Package.swift
Sources/
  XM5DSP/       Biquad.swift (design + analytic response), DSPProcessor.swift (RT chain, mailbox, telemetry, rings),
                SpectrumAnalyzer.swift (vDSP FFT)
  XM5Core/      Models.swift, BuiltInPresets.swift, DSPCompiler.swift (preset → slot layout, headroom), StateStore.swift
  XM5Audio/     CoreAudioHelpers.swift, AudioDeviceManager.swift, SystemAudioRouter.swift (tap/aggregate/IOProc),
                CapturePermission.swift
  XM5Music/     Music.app bridge, now-playing monitor, library service, genre classifier, listening history
  XM5Studio/    App/ (entry, commands, snapshot renderer), Models/ (AppModel, MusicController), Views/…
  XM5Bench/     CPU benchmark + device probe
Tests/          XM5DSPTests, XM5CoreTests, XM5MusicTests (Swift Testing)
Resources/      Info.plist, entitlements
scripts/        build_app.sh, test.sh, make_icon.swift (renders the app icon)
docs/           MAC.md (this file), MUSIC_FEASIBILITY.md, images/
```

State lives in `~/Library/Application Support/XM5 Studio/` (`state.json`, `music.json`, and the opt-in `listening-history.json`).

## Distribution

`build_app.sh` produces a hardened-runtime bundle. For distribution: set `SIGN_IDENTITY` to a Developer ID Application
identity, then `ditto -c -k --keepParent "build/XM5 Studio.app" XM5.zip && xcrun notarytool submit XM5.zip --wait`
(requires Xcode's notarytool), staple, and wrap in a DMG (`hdiutil create -srcfolder build -volname "XM5 Studio" XM5Studio.dmg`).

## Known limitations

* **macOS 14.2+ required** for system-wide capture. On older systems only the test-signal path works (the app says so).
* **Permission prompts after rebuilds** with ad-hoc signing (see Quick start).
* There is no public API to query the System Audio Recording permission. XM5 Studio uses the TCC preflight function only as a
  diagnostic hint and never depends on it; the engine itself is the source of truth (the heartbeat and signal LEDs).
* Apps that use exclusive ("hog mode") output or bypass the HAL can't be tapped.
* Processing is stereo; on multichannel interfaces only the first pair is driven (others are silenced).
* Bluetooth codec latency is outside XM5 Studio's control and isn't included in the latency estimate.
* Genre matching is a word-start keyword match on the track's genre tag, so a niche or mislabelled tag can still land in a neighbouring category. Per-track choices override it.
* Factory presets are taste-based starting points, not measurements of your headphones, fit or ears.
* Building with the Command Line Tools: the macOS 27 SDK declares `@State` as a macro whose plugin ships only with Xcode,
  so views use `@ViewState` (an alias of SwiftUI's `State` property wrapper with identical behaviour). The Swift Testing macro
  plugin occasionally fails to load in parallel builds; `scripts/test.sh` retries that specific failure.
* `--snapshot <dir>` renders every screen offscreen for visual QA. AppKit-backed controls (pickers, sliders, tables)
  appear as placeholders in those images only.
