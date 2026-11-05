# Rainfall

An iOS focus timer: curated chill music during Focus, rain during Break. SwiftUI, iOS 17+.
The MVP is one polished loop: pick an interval and a genre, focus to music, break to rain, repeat.

Spec: [Rainfall — Spec Stories (v1)](https://claude.ai/artifact/4RjTvGg37Ey2YeNxUnXYnp). Story IDs (RF-xxx) are referenced in code comments.

## Run it

Open `Rainfall.xcodeproj`, pick the **Rainfall** scheme and an iPhone simulator, and run. To run on a device, set your team under Signing & Capabilities for both the `Rainfall` and `RainfallLiveActivity` targets. Both use the App Group `group.com.baileyvanwormer.rainfall`.

```bash
xcodebuild -project Rainfall.xcodeproj -scheme Rainfall -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

Debug launch arguments (Scheme ▸ Run ▸ Arguments):

| Argument | Effect |
| --- | --- |
| `-RFSecondsPerMinute 1` | One plan minute lasts 1 second, so a 50/10 loop takes a minute |
| `-RFDemo home` | Skips onboarding (name "Bailey") |
| `-RFDemo session` | Also starts a session, without notifications or the Live Activity |

## Layout

| Path | What's there |
| --- | --- |
| `App/Session` | Timer engine: `SessionPlan` (presets, loops), `ActiveSession` (timestamp-driven state), `SessionClock` (monotonic time), `SessionStore` |
| `App/Audio` | `AudioEngine` (AVAudioEngine: music, rain, and bell nodes, crossfades), `Fader`, `TrackCatalog` + `ShuffleQueue`, `TrackDownloader` |
| `App/System` | Now Playing / remote commands, notifications, Live Activity, haptics |
| `App/Profile` | `ProfileStore` (name, lifetime totals), `SettingsStore` |
| `App/Design` | Motion tokens, scene palette math (WCAG contrast + scrim), formatting |
| `App/Views` | Onboarding, Home, Session, Complete, Settings; the Canvas scene, rain, and gauge |
| `Shared` | Color tokens and the Live Activity model, used by the app and the extension |
| `LiveActivity` | Widget extension: lock screen and Dynamic Island |
| `Tests` | Engine, profile, shuffle, gauge, and render tests |
| `infra`, `scripts` | CloudFront/S3 template, content upload, music import, rain and bell generator |
| `design` | `AppIcon.png` (or `.svg`), the app icon source; run `scripts/render-app-icon.sh` after changing it |

## How it works

- **Timer (Epic 1).** No counter ticks. Remaining time is always `blockEndsAt - now`, and `ActiveSession.advance(to:)` rolls the session through every block boundary up to any moment. That one function handles backgrounding, locking, and restore after termination. While the process lives, `SessionClock` derives dates from `ContinuousClock`, so changing the device clock doesn't affect a running session.
- **Audio (Epic 2).** Music and rain are separate player nodes, each on its own mixer, so they overlap during the 6-second equal-power crossfade (`AudioEngine.crossfadeDuration`). The two mixers carry the volume sliders. Tracks are scheduled two ahead for gapless playback. The rain loop is a single buffer looped sample-accurately. The bell rings 1.1 s before the crossfade.
- **Scene (RF-403).** `SceneMoment` is computed from engine timestamps each frame and drawn with Canvas + TimelineView. Text color blends between Deep Night and Cloud by background luminance. A radial scrim adds just enough contrast to keep WCAG AA through mid-tones.

## Music

v1 bundles 18 tracks: 5 lofi, 5 chill jazz, 4 piano, and 4 ambient. Track titles and artists aren't shown in v1.

To replace or add music, put files named by genre and number (`Lofi1.mp3`, `Jazz3.m4a`, …) in one folder and run:

```bash
python3 -I scripts/import_music.py ~/Downloads
```

The script replaces the bundled music and rewrites `manifest.json`. Each file is loudness-matched to −18 LUFS, given a 1 s fade-in and 2 s fade-out, resampled to 44.1 kHz stereo (the audio engine's format), and encoded as 192 kbps AAC.

The rain loop and bell are synthesized; regenerate them with `scripts/generate-audio.sh`.

## Content delivery (RF-206)

Not used in v1: everything ships in the app. To serve extra tracks from S3 later, put them and a manifest in `content/`, then:

```bash
aws cloudformation deploy --stack-name rainfall-content --template-file infra/content-delivery.yaml
```

```bash
scripts/upload-content.sh rainfall-content
```

Then set the `RF_CONTENT_BASE_URL` build setting to the printed URL. With it empty, the app uses bundled and cached tracks only.

## Decisions made while building

These were open in the spec. Each is easy to change.

- Break is rain only. The bell rings only when Focus ends. There is one sun arc per Focus block.
- **The notification prompt is shown on Home when Start is tapped.** The session begins after the user answers. This satisfies RF-503 (ask at first start) and RF-408 (no prompts during a session).
- **Block-end alerts are silent while the bell is on** (RF-207), and play the chime when it's off. Limitation: if iOS kills the app with the bell on, alerts arrive silent.
- **Skipping or ending a Focus block credits the minutes already spent.** A skipped block doesn't count as a completed loop or a rainfall.
- **The long break is 3× the normal break, after every 4th loop, never the last.** It stays off by default. With it on, the session runs past the exact hour, and the setup line shows the real end time.
- **The gauge fills to planned Focus time.** A full session reads as full. Free-range rescales smoothly once the level passes 80%.
- The active session is stored as JSON in the App Group's UserDefaults. SwiftData waits for session history (RF-701).
- Track changes fade because the import script adds a 1 s fade-in and 2 s fade-out to every song (RF-408); there's no overlapping crossfade between songs.
