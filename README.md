<p align="center">
  <img src="docs/images/banner.svg" alt="XM5 Studio: system-wide EQ, Auto EQ and WH-1000XM5 control for macOS and Android" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.2%2B-07182C?style=for-the-badge&logo=apple&logoColor=B9E7FF&labelColor=0A1D33" alt="macOS 14.2+">
  <img src="https://img.shields.io/badge/Android-13%2B-07182C?style=for-the-badge&logo=android&logoColor=8CFFB4&labelColor=0A1D33" alt="Android 13+">
  <img src="https://img.shields.io/badge/Swift-6-07182C?style=for-the-badge&logo=swift&logoColor=FF8A65&labelColor=0A1D33" alt="Swift 6">
  <img src="https://img.shields.io/badge/Kotlin-Compose-07182C?style=for-the-badge&logo=kotlin&logoColor=A68AFF&labelColor=0A1D33" alt="Kotlin + Compose">
  <img src="https://img.shields.io/badge/dependencies-none-07182C?style=for-the-badge&labelColor=0A1D33&color=369CFF" alt="No dependencies">
</p>

<p align="center">
  <b>A system-wide equaliser and control centre for the Sony WH-1000XM5</b><br>
  styled after 2000s Sony hardware: blue-backlit LCDs, seven-segment digits, chrome faders and a jog dial.
</p>

---

## ✦ At a glance

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>🎚️ System-wide EQ</h3>
      Every app goes through the EQ: Spotify, Apple Music, YouTube, browsers. On the Mac it runs through a Core Audio process tap with no virtual driver. On Android it uses the audio server's own <code>DynamicsProcessing</code> effect, so the app itself does no audio work.
    </td>
    <td width="50%" valign="top">
      <h3>🧠 Auto EQ by genre</h3>
      Reads what's playing, works out the genre and loads a matching preset: 38 genre categories and 49 factory presets. Choose a preset yourself during a song and it's remembered for that song.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <h3>🎧 XM5 control, no Sony app</h3>
      Noise cancelling, ambient level, focus on voice and battery, using the headphones' own Bluetooth control protocol. On Android the app can also run the curve on the XM5's onboard EQ.
    </td>
    <td valign="top">
      <h3>🔋 Light on battery</h3>
      Everything is event-driven, with no background polling and no wake locks. Genre lookups are cached for good, and the spectrum display runs only while it's on screen.
    </td>
  </tr>
</table>

## ✦ macOS

<p align="center">
  <img src="docs/images/mac-dashboard.png" alt="XM5 Studio for macOS: dashboard" width="92%">
</p>
<p align="center">
  <img src="docs/images/mac-equalizer.png" alt="XM5 Studio for macOS: 10-band graphic equaliser with response curve and master knobs" width="92%">
</p>

## ✦ Android

<table>
  <tr>
    <td align="center"><img src="docs/images/android-output.png" alt="Android: engine status and output device" width="240"><br><sub><b>Deck</b>: engine status and output</sub></td>
    <td align="center"><img src="docs/images/android-deck.png" alt="Android: response curve, jog dial, power button and noise control" width="240"><br><sub><b>Deck</b>: jog dial, power and noise control</sub></td>
    <td align="center"><img src="docs/images/android-eq.png" alt="Android: 10-band faders" width="240"><br><sub><b>EQ</b>: 10-band faders</sub></td>
    <td align="center"><img src="docs/images/android-presets.png" alt="Android: preset library with curve previews" width="240"><br><sub><b>Presets</b>: library</sub></td>
  </tr>
</table>

## ✦ How it works

```mermaid
flowchart LR
    subgraph Players["🎵 Any player"]
        S["Spotify"]
        A["Apple Music"]
        O["YouTube, browsers, ..."]
    end
    subgraph Engine["XM5 Studio"]
        NP["Now playing"] --> G["Genre classifier"] --> P["Preset"]
        P --> EQ["10-band EQ + Clear Bass + limiter"]
        HC["Headphone control"]
    end
    S --> EQ
    A --> EQ
    O --> EQ
    EQ --> XM5(("🎧 WH-1000XM5"))
    HC <-.->|"Bluetooth: NC, ambient, battery"| XM5
```

| | 🍎 macOS | 🤖 Android |
|---|---|---|
| **Audio path** | Core Audio process tap → own real-time DSP (biquads, Accelerate) | `DynamicsProcessing` on the output mix, 31 bands sampled from the same curve |
| **Now playing** | Music.app scripting dictionary | Media sessions from any player (Spotify, Apple Music, YouTube Music, …) |
| **Genre** | The track's genre tag | Apple's public iTunes catalogue, one lookup per song, cached |
| **Headphone link** | IOBluetooth RFCOMM | `BluetoothSocket` RFCOMM, same protocol and framing |
| **UI** | SwiftUI | Jetpack Compose |
| **Tests** | 51 (DSP accuracy, presets, music, protocol) | 8 (presets, genre, headroom, protocol) |

Presets and genre rules are shared: `android/tools/gen_presets.py` generates the Kotlin data from the Swift sources, so both apps stay in step.

## ✦ Quick start

<details open>
<summary><b>🍎 macOS</b> (Apple Silicon, macOS 14.2+, Command Line Tools are enough)</summary>

```sh
scripts/build_app.sh               # builds and signs build/XM5 Studio.app
open "build/XM5 Studio.app"
scripts/test.sh                    # unit tests
```

On first launch, allow **System Audio Recording** so the engine can receive app audio.
Full guide: **[docs/MAC.md](docs/MAC.md)**

</details>

<details open>
<summary><b>🤖 Android</b> (Android 13+, tested on a Pixel 10)</summary>

```sh
cd android
./gradlew testDebugUnitTest assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

Open **Setup** and allow *Now playing*, *Bluetooth* and the *status notification*.
Full guide: **[android/README.md](android/README.md)**

</details>

## ✦ Repository layout

```
├── Sources/            macOS app: XM5DSP · XM5Core · XM5Audio · XM5Music · XM5Control · XM5Studio
├── Tests/              Swift Testing suites
├── scripts/            build, test and icon scripts
├── android/            Android app (Kotlin + Compose)
│   ├── app/src/main/java/local/xm5studio/
│   │   ├── audio/      DynamicsProcessing EQ, output monitor, live spectrum
│   │   ├── core/       presets, DSP maths, genre classifier (generated data)
│   │   ├── headphones/ Sony protocol framing, RFCOMM session
│   │   ├── music/      media-session listener, genre lookup
│   │   └── ui/         Compose screens and hardware-style components
│   └── tools/          gen_presets.py (Swift → Kotlin preset data)
└── docs/               macOS guide and images
```

## ✦ Good to know

- **One headphone controller at a time.** Close Sony's Headphones Connect app before connecting XM5 Studio.
- **Don't stack EQs.** If the XM5's own EQ is on (set in Sony's app), it adds to this one. The Android app can flatten it for you.
- Factory presets are starting points tuned by ear, not measurements of your ears or fit.
- This is an independent project with an original design. It is not affiliated with Sony and uses none of Sony's logos or artwork. The headphone protocol work builds on the open-source [SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient).

<p align="center"><sub>Built with Swift, Kotlin and too many hours of listening.</sub></p>
