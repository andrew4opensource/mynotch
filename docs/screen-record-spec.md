# Screen Record — Spec

Status: agreed design, not yet implemented.

## Goals
Record the screen from the notch with optional mic, system audio and a camera bubble. Output goes straight into the existing Tray for AirDrop, conversion and transcription.

## Platform
- macOS 26, ScreenCaptureKit, app is unsandboxed.
- New permission: Screen Recording (TCC). Handle preflight, request, and a settings deep link when denied. Camera and microphone entitlements and plist keys already exist.
- Add `NSSpeechRecognitionUsageDescription` if SpeechAnalyzer or the existing `AppleDictation` path requires it.

## Entry points
- New `NotchTab.record` (new `RecordStore` created in `AppDelegate`, passed through `NotchCoordinator` into `NotchModel`). Tab shows a Start button, source summary and recent recordings.
- New global hotkey registered in `HotKeyCenter`, separate from the voice record hotkey.
- Hold the notch open during setup via `Hold`/`Pin`.

## Recorder UI
Floating always-on-top control bar (own panel controller, like `TeleprompterPanelController`), modeled on Cmd+Shift+5.
- Source: entire display (multi-display aware), single window, region.
- Region: full-screen dimmed overlay, drag to draw, handles to move/resize before pressing Record. Last region remembered.
- Toggles: mic on/off, system audio on/off, camera on/off, cursor capture, click highlights.
- Pickers: microphone device, camera device (including Continuity Camera).
- Start with 3-2-1 countdown. Pause/resume without splitting the file. Stop.
- Bar, notch panel, camera bubble controls and countdown are excluded from captured frames via SCContentFilter exclusions.

## Capture pipeline
- SCStream for video and system audio. AVCaptureSession for mic and camera, written as separate tracks/files with a shared host-time clock.
- Mic and system audio stay separate tracks until export.
- Quality: one Standard/High setting. Native (Retina) resolution, 60fps, HEVC with an H.264 toggle.
- Live device swap: mic and camera can change mid-recording; the track continues across the swap. Mic mute/unmute is instant.
- Crash safety: write fragmented or segmented output so partials are playable. On next launch, offer to recover any unfinished recording.

## Camera bubble
- Floating window shown during recording, not baked into the screen capture.
- Shapes: circle, rounded square, rectangle. Move by dragging, resize by handle or slider, mirror toggle, optional border.
- Every layout change (position, size, shape, mirror) is logged as timestamped keyframes.
- Post-edit step (after stop, before final export): adjust the camera layout over the timeline. No trim in v1.

## Export
- AVMutableComposition + AVVideoComposition: screen video, camera layer driven by keyframes, mic and system audio mixed to one stereo track (setting to keep both tracks).
- Default MP4 saved to `~/Movies/MyNotch`.
- On finish: file saved, added to `TrayStore`, result card shown in the notch.

## Result card
- Save As, AirDrop (existing `AirDropSender`), Convert (existing Tray converter: mp4, mov, gif, webm, audio extraction), Transcript, Reveal in Finder.

## Transcription
- Runs automatically after recording only if the mic was on, using the mic track only.
- Default engine: Apple SpeechAnalyzer. Alternative: Whisper via existing `WhisperEngine` (reuses the 626MB model download and the Voice language setting).
- Engine and language are global settings. Result card has "Re-transcribe with…" to run the other engine for one recording.
- Downloads: SRT, VTT, TXT. Burning captions into video is out of v1.
- Need word/segment timestamps from both engines; define a shared `TranscriptSegment` model and SRT/VTT formatters (unit-testable).

## Settings (new `RecordSettingsView`)
Save folder, quality, H.264 fallback, default cursor/click-highlight, countdown on/off, keep-separate-audio-tracks, transcription engine and language, hotkey.

## Out of scope for v1
Trim, burn-in subtitles, camera effects (blur/Center Stage), resolution/fps/bitrate controls, post-hoc audio level editing.

## Tests (Tests/MyNotchTests)
- SRT/VTT/TXT formatters.
- Keyframe log to composition instruction mapping.
- Region/source selection state machine.
- Record store state machine (idle, countdown, recording, paused, stopping, exporting, done) and recovery detection.

## Suggested build order
1. Permissions and a basic display recording to MP4.
2. Floating bar, window and region selection, exclusions.
3. Mic and system audio tracks, mute, pause, countdown.
4. Camera bubble, keyframes, export composition, post-edit.
5. Record tab, hotkey, result card, Tray, AirDrop, convert.
6. Transcription engines and subtitle export.
7. Live device swap and crash recovery.
