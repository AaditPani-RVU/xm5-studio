# XM5 Studio — Apple Music integration: feasibility report & plan

Status: **prototype built and isolated** (`Sources/XM5Music`, behind *Settings › Music integration*, off by default).
Verified on this machine: macOS 27.2, Music.app present. The Music scripting dictionary was read from
`/System/Applications/Music.app/Contents/Resources/com.apple.Music.sdef`, and every AppleScript in the module
compiles against it (`osacompile`). Live calls into Music need your one-time Automation consent, so they
haven't been exercised end-to-end yet. See "What still needs your hands" below.

## Answers to the ten questions

| # | Question | Answer |
|---|----------|--------|
| 1 | Can Music.app be controlled reliably through AppleScript? | **Yes.** The dictionary provides `play`, `pause`, `playpause`, `next track`, `previous track`, `player position` (read/write), `sound volume`, `shuffle enabled`, `song repeat`. These are stable, documented terms and have existed since iTunes. Calls take a few ms. |
| 2 | Now-playing metadata and artwork? | **Yes.** `current track` exposes name, artist, album, album artist, genre, year, track number/count, duration, persistent ID, favorited, sample rate, bit rate, kind, per-track EQ. Artwork: `raw data of artwork 1 of current track`. Some streamed tracks have no artwork data available to scripts; the UI then shows a placeholder rather than guessing. |
| 3 | Position and duration monitoring? | **Yes**, with no per-second polling. Music posts the `com.apple.Music.playerInfo` distributed notification on play/pause/track change (confirmed present in the Music binary). It isn't formally documented, so it is used only as a *trigger* to re-read state through the scripting interface. Position is extrapolated locally from the last sync. A 5-second fallback poll covers the case where the notification stops being delivered. |
| 4 | Can MusicKit access the library on macOS? | **Technically yes**, via MusicKit for Swift (`MusicLibraryRequest`, macOS 14+). It needs an app signed by a paid Apple Developer team with the MusicKit app service enabled. This build is ad-hoc signed with the Command Line Tools, so MusicKit isn't usable today. MusicKit sees the *cloud* library (Sync Library / Apple Music); it does **not** read Music.app's local database, and local-only files that aren't synced won't appear. |
| 5 | Playlists and favourites? | **Yes, via scripting:** `user playlist` (name, smart, special kind, tracks), `favorited` on tracks, playlist creation (`make new user playlist`) and adding tracks (`duplicate … to playlist`). Smart and Genius playlists are read-only. |
| 6 | Credentials and permissions required? | Scripting path: **none** beyond the user's Automation consent (`NSAppleEventsUsageDescription`, plus the `com.apple.security.automation.apple-events` entitlement under the hardened runtime). MusicKit path: Apple Developer Program membership, an App ID with MusicKit enabled, and (for the web Apple Music API) a developer token signed with a MusicKit private key. The user then grants `MusicAuthorization`; catalogue playback requires an active subscription. |
| 7 | Which operations need Automation permission? | **Every** Apple Event to Music: reads (now playing, artwork, library) and writes (transport, volume, shuffle, playlists). XM5 Studio checks the status with the public `AEDeterminePermissionToAutomateTarget` without prompting, and asks only when you click *Enable* / *Request permission*. It never launches Music on its own. |
| 8 | Can auto-EQ switch without interfering with playback? | **Yes.** Auto-EQ only *selects a preset*, like a click would. The DSP glides filter parameters over 20 ms and crossfades topology changes, so there are no clicks. Music's playback is never touched. The genre comes from the track's genre tag (no audio analysis). |
| 9 | How does the visualiser get audio data? | From the existing engine's lock-free sample rings (`DSPProcessor.outputRing` / `inputRing`), written on the audio thread and read by the UI. Every mode (classic, circular, waveform, album-art, LCD) reads these. They reflect **all** audio passing through the system-wide EQ, not only Music. With the engine off, the visualisers say so instead of animating. |
| 10 | What works without an Apple Music subscription? | Everything in the prototype: now playing, artwork, controls, local library, playlists, play counts, auto-EQ, local history. A subscription only matters for streaming catalogue tracks (which then show up in Music and are handled the same way) and for MusicKit catalogue playback. |

## Data sources: what Apple exposes vs what XM5 Studio collects

* **Apple-provided (via Music's scripting interface):** play counts, last played date, date added, favourites, genres and durations.
  Statistics › "From the Music app" is computed from these. It is read into memory on demand and never written to disk.
* **XM5 Studio-collected (opt-in, off by default):** a local log of tracks you listened to for ≥ 30 s
  (title, artist, album, genre, seconds, start time) in `~/Library/Application Support/XM5 Studio/listening-history.json`.
  You can clear it from Statistics, and it is never transmitted.
* **No library duplication:** the library index lives only in memory. *Refresh* re-reads it.

## Architecture

```
Sources/XM5Music          (no dependency on XM5DSP / XM5Audio)
  MusicModels.swift        PlayerSnapshot, TrackInfo, PlaylistInfo, LibraryTrack, errors
  MusicAppBridge.swift     AppleScript bridge (NSAppleScript, main thread, cached compiled scripts),
                           Automation permission check, transport, artwork, playlist writes
  NowPlayingMonitor.swift  distributed-notification trigger + workspace launch/quit + 5 s fallback poll
  MusicLibraryService.swift bulk library/playlist reads via `osascript` subprocess (column-wise,
                           ~12 Apple Events for the whole library), LibraryAnalytics (pure)
  GenreClassifier.swift    GenreCategory keyword classifier + AutoEQPolicy (overrides > genre > device)
  ListeningHistory.swift   opt-in store, ListeningAccumulator (counts only playing time), analytics,
                           MusicSettings
Sources/XM5Studio/Models/MusicController.swift   glue: auto-EQ → AppModel.selectPreset(origin: .auto)
Sources/XM5Studio/Views/Music/*                  Now Playing, Library, Playlists, Statistics, Mini Player
```

Isolation guarantees:
* The DSP/routing code doesn't import `XM5Music`. Disabling the integration stops the monitor and restores the device preset.
* Automatic preset choices never overwrite a device's saved preset (`PresetOrigin.auto`).
* User-supplied strings are escaped before going into AppleScript, and persistent IDs must be hex-only (unit-tested), so there's no script injection.

## Auto-Mix: decision — **not implemented**

Investigated: crossfading, beat-matched transitions, automatic levelling, and seamless playlist transitions.

* Music's scripting interface has **no** control over transitions. You can only skip or seek. Music's own Crossfade option (and AutoMix,
  on versions of Music that have it) is a user preference inside Music and aren't exposed through the dictionary.
* XM5 Studio only receives the *already mixed* system output. Building a crossfade would need two
  independently decoded streams (the outgoing and incoming tracks). Apple Music catalogue audio is DRM-protected
  and isn't available to third-party decoders, and faking it with pre-emptive skips plus volume ramps would fight
  Music's own playback engine.
* MusicKit's `ApplicationMusicPlayer` plays inside *your* app with its own queue. It's a separate player, not a
  way to control Music.app's transitions, and it needs the developer-team setup above.

Conclusion: no supported, reliable route, so it's omitted per the brief. There is no Auto-Mix UI at all.
(Music's built-in transition settings still work normally, and XM5 Studio's EQ applies on top.)
**Automatic volume levelling** is the one partial exception: Music's own *Sound Check* already does it with
Apple's loudness metadata. XM5 Studio deliberately leaves it to Music rather than adding a second, competing leveller.

## What still needs your hands

1. *Settings › Music integration › Connect* (or the **Music** section). macOS asks once: "XM5 Studio wants to control Music". Click **OK**.
2. Play something in Music. Now Playing should update within ~0.2 s of a track change.
3. If you use Music's own equaliser, XM5 Studio warns you because the two would stack.

## Implementation plan

| Phase | Scope | Status |
|-------|-------|--------|
| 1 | Music.app connection, permission flow, now-playing metadata, artwork, transport (play/pause/next/prev/seek/volume/shuffle/repeat/favourite), mini-player | **Built** — awaiting live consent test |
| 2 | Library (recently played/added, albums, artists, favourites, search), playlists (browse, play, create, add current track) | **Built** (scripting-based) |
| 3 | Visualiser modes driven by the engine (classic, circular, waveform, album-art reactive, LCD) | **Built** |
| 4 | Statistics: Apple-provided play counts + opt-in local history, clear button | **Built** |
| 5 | Auto-EQ by genre with editable mapping, per-track overrides, manual override, off switch | **Built** (off by default) |
| 6 | Optional MusicKit layer (catalogue search, cloud library) | **Blocked on a paid developer team + MusicKit-enabled App ID.** Would add `MusicAuthorization`, `MusicCatalogSearchRequest` and `MusicLibraryRequest` behind the same `XM5Music` interfaces. |
| 7 | Per-app visualiser source (a second, Music-only process tap) | Future. Uses the same Core Audio tap API with a process list instead of a global tap. |
