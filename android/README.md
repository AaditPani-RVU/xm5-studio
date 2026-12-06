# XM5 Studio for Android

The Android version of XM5 Studio. It provides a system-wide 10-band EQ, picks a preset automatically from the
song's genre, and controls the WH-1000XM5 (noise cancelling, ambient level, battery and the headphones' onboard EQ).
It is written in Kotlin and Jetpack Compose, needs Android 13 or later, and is tested on a Pixel 10 (Android 17).

## Build and install

```sh
cd android
./gradlew testDebugUnitTest assembleDebug      # 8 unit tests + APK
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

The build needs SDK platform `android-37.2` (`sdkmanager "platforms;android-37.2"`). `local.properties` points at the
Homebrew SDK.

On first run, open **Setup** and allow three things:

* **Now playing.** This is notification access, which Android requires for reading media sessions. The app reads only
  the media info, never the notifications themselves.
* **Bluetooth.** Used for headphone control.
* **Status notification.** A silent notification that keeps the EQ alive.

## How it maps from the Mac app

| Mac | Android |
|---|---|
| Core Audio process tap + own DSP | Android's `DynamicsProcessing` effect on the output mix (session 0), 31 bands at 1/3-octave spacing, sampled from the same biquad curve. If a phone refuses the global effect, the EQ attaches per player instead (Spotify announces its audio session). |
| Music.app genre tag (AppleScript) | Media session of **any** player: Spotify, Apple Music, YouTube Music and others. Spotify and Apple Music don't expose a genre, so the artist and title are looked up once per song in Apple's public iTunes Search catalogue (the same genres Music.app reports) and cached. This can be turned off in Setup. |
| GenreClassifier, presets, auto-EQ policy | Same rules and presets, generated from the Swift sources by `tools/gen_presets.py`. Same preset IDs. |
| IOBluetooth RFCOMM | `BluetoothSocket` to the same Sony service UUID; same framing, ACK and retry logic, and handshake. |
| — | **XM5 onboard EQ** engine (optional): writes the curve to the headphones' Custom EQ slot (Clear Bass + 5 bands), then reads it back to verify. |

## Battery

* The EQ runs inside Android's audio server, so no audio passes through the app. When EQ is off, the effect is
  disabled.
* Now playing, output changes and the headphone link are all event-driven. Nothing polls in the background.
  Battery is polled once a minute only while the app is on screen; otherwise the headphones push changes.
* Genre lookup makes one small HTTPS request per new song, and the result is cached permanently.
* The foreground service holds no wake locks and runs no timers. It exists only so Android doesn't kill the effect.

## Caveats

* **One controller at a time.** If Sony's Headphones Connect app holds the XM5 control channel, this app can't connect.
  Close or force-stop the Sony app, then tap Connect. Audio and the phone EQ are unaffected either way.
* **Other EQ apps** (Wavelet and similar) compete for the same effect. The status line shows "EQ OVERRIDDEN" when that
  happens.
* If the phone EQ ever seems to have no effect on the XM5 with **Spatial audio** on, switch to the XM5 onboard engine.
  It works no matter how Android routes audio.
* The onboard-EQ command layout (0x56/0x58, Clear Bass + 5 bands, Custom slot 0xA0) comes from the open-source
  Sony protocol projects. The app reads the headphones' current EQ first and writes only if they report that exact
  layout. It verifies every write and shows a warning if the headphones didn't take it.
