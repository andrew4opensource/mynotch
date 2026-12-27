# mynotch v1 spec

Agreed 2026-12-07.

## Product

- A notch app for macOS 26 or later. Screens without a notch get a floating pill.
- Free and open source under the MIT license.
- Released on GitHub as a notarized download with auto-update and a Homebrew cask. Not on the Mac App Store, so it is not sandboxed.
- The signature feature is Claude Code status and approvals.
- The layout follows the reference app (a wide panel with columns and top tabs), with its own polish.

## Notch behavior

### Opening and closing

- Opens after a 0.2s hover. The duration is adjustable and haptics can be turned off.
- Also opens with a global shortcut. Click-to-open is available as a setting.
- Dragging a file to the notch opens the Tray.
- Closes when the pointer leaves.

### Displays

- Shows on one chosen display by default, with a "show on all displays" setting.
- Approval cards appear on the display the user is working on.

### Closed notch priority

1. Agent approval request
2. Timer ending, or a meeting starting within 5 minutes
3. Voice note recording
4. File conversion in progress, or just finished
5. Agent working
6. Music

## Claude Code integration

- An approval request expands the notch into a small card that does not take keyboard focus.
- The card shows the command, in full or expandable, with **Allow once** and **Deny** only. It can be answered by click or global shortcut.
- mynotch never auto-approves and never writes permission rules.
- If the user does not answer, or mynotch is not running, Claude Code asks in the terminal as usual.
- Codex, Antigravity, Gemini CLI and OpenCode are also supported. Codex and OpenCode have approval cards. Antigravity and Gemini CLI show status only, because their hooks cannot answer a permission prompt.
- A documented local protocol lets other agents be added.

## Tabs

Home, Tray, Agents, Clipboard, Teleprompter, Voice, Record, Game. The header also shows battery level, Settings and Close.

### Home

Widgets can be enabled, disabled and reordered by dragging, with a "space used" meter.

| Widget | Behavior |
| --- | --- |
| Player | Artwork, scrubber and playback controls for any player, including browsers. Falls back to Apple Music and Spotify scripting. Synced lyrics from a free online database, with an option to show the current line in the closed notch and to turn lyrics lookups off. Music live activity in the closed notch. |
| Calendar | Today's events and a date strip from the Mac's calendars, with a toggle per calendar. |
| Bookmarks | Shortcuts to apps, links and folders. |
| Notes | One local scratchpad. |
| Timer | Pomodoro, 25/5/15 minutes by default, adjustable. |
| Mirror | Camera preview, running only while visible. Selectable shape and camera source. |

### Tray

- Accepts files, folders and links, and sends them with AirDrop.
- Stores references, not copies. Items persist across restarts until removed.
- An item whose file is deleted elsewhere disappears from the tray.

### Converter

Added after v1 planning. It lives in the Tray tab.

- A Convert column sits beside AirDrop and accepts files from outside or from the Tray. Folders, links and unsupported files are refused.
- Dropping takes over the tab with an animated machine. Back returns to the Tray without stopping the work.
- One target format per kind of file, with no quality settings. More drops queue up, and the running batch can be cancelled.
- Kinds: images, audio, video and PDF. The format every input already has is not offered.
- macOS converters are used first; an installed ffmpeg covers MP3, OGG and WebM. Without it those are greyed out. ffmpeg is not bundled.
- Results can be dragged out, saved to Downloads or added to the Tray. They are deleted after 24 hours unless the Tray holds them.
- A failed file shows why, and the rest of the batch carries on.
- Pictures also offer Remove BG (transparent PNG) and Copy Text (to the clipboard and a text file), both on-device.

#### Link downloads

Added after v1 planning. Part of the Converter, not a separate tab.

- A link can be pasted or typed into the Convert area, dropped on the Convert column, or taken from the clipboard through a "Use copied link" button. Any site yt-dlp supports is allowed.
- Each link is checked with a yt-dlp metadata lookup. A valid link shows its title, uploader, length and thumbnail. An invalid one is refused with a plain reason.
- Single videos only. Playlists, channels and live streams are refused. A video URL that carries a playlist id downloads just that video.
- Outputs are picked per link, several at once: MP4 (best quality, no resolution setting), MP3, Subtitles (SRT, English and Indonesian when they exist) and Thumbnail (PNG).
- yt-dlp and ffmpeg are installed by the user and not bundled. Both are required: without them links are refused with the install hint. They are searched in the usual install folders, with a per-tool override in Settings > Tray.
- The first time a link is offered, a notice says to save only content the user has the right to save. Download is disabled until it is acknowledged once.
- Downloads share the Converter's queue, progress, cancel, results, 24-hour cleanup and the closed-notch conversion activity. The closed notch says "Downloading" while one runs.
- Failures show a short reason, including "brew upgrade yt-dlp" when yt-dlp looks out of date. There is no cookie or login support, so age-restricted and private videos fail.

### Agents

- Shows plan usage and reset times for Claude Code, Codex or Antigravity, one at a time, read from that agent's CLI only while the tab is visible.
- Lists agent sessions that are working or need the user, with project, state and current action. Idle sessions are hidden.
- Clicking a session jumps to its terminal or app. How precisely it can target a tab may vary by terminal.

### Clipboard

- Searchable history of text, links and images, with a "clear history" action.
- Stored only on the Mac. Keeps 7 days or 200 items.
- Skips entries that password managers mark as concealed.
- Supports per-app exclusions.

### Teleprompter

Added after v1 planning, built alongside the milestones.

- Multiple plain-text scripts, stored only on the Mac and named from their first line. A script list sits beside the editor. The panel stays open while typing.
- Play opens a reading view under the camera of the display it was started on. It shows 5 lines: the current one bright, the others dimmed, scrolling smoothly. It stays up wherever the pointer is.
- Play counts down 3 seconds; resuming does not. Pause holds the place and allows scrolling by hand. Stop closes and rewinds. At the end it holds for 3 seconds, then closes.
- Speed is 60 to 250 words per minute in steps of 10, 130 by default. Three text sizes.
- Controls appear on hover. While a session is active, ⌃⌥ with Space, ↑, ↓, ← and → controls playback.
- Opening the notch or receiving an approval request pauses it.
- Hidden from screen sharing and recording by default, with a setting to show it.

### Voice

Added after v1 planning.

- Records voice notes from the system's default microphone, from the tab or with ⌃⌥R. The shortcut does not open the notch.
- Recording continues while the notch is closed, stops at 30 minutes, and also stops when the Mac sleeps or the microphone changes. A stopped recording is always saved, except one shorter than a second.
- While recording, Apple's dictation shows a rough live preview in one language, chosen with an ID / EN switch.
- After stopping, Whisper (Large v3 Turbo through WhisperKit, on the Mac) writes the final text, for notes that mix Indonesian and English. Its model, about 626 MB, is downloaded on the first recording.
- If Whisper cannot run, Apple's text is kept and labelled, and the note offers "Re-transcribe with Whisper".
- Each note keeps text and audio on the Mac until deleted. Text is editable and named from its first line.
- Text can be copied; copying automatically is a setting, off by default. Text (.txt) and audio (.m4a) can be dragged out, saved to Downloads or added to the Tray.

### Game

- Opens on a picker of four games. A back button returns to the picker.
- The notch stays open while a game is open; only a click outside closes it. The panel takes keyboard focus so keys reach the game.
- High scores and stats are stored locally.

| Game | Behavior |
| --- | --- |
| Wordle | Daily word from the date, offline, plus unlimited random puzzles. Streak and guess distribution for daily games. |
| Spelling Bee | Seven-letter honeycomb with a bundled dictionary. Daily puzzle from the date plus random puzzles. Found words persist per puzzle. |
| Dino | Endless runner. Space or Up jumps, Down ducks. Best score saved. |
| Tetris | Horizontal: a wide board where pieces fall left to right and full columns clear. Next, hold and ghost piece. Best score saved. |

## Style settings

- Backgrounds: Dark, Frosted, Liquid Glass.
- Text and panel size options.
- Idle faces beside the notch in full screen (for example googly eyes, clock or next event). Hidden on the desktop so they never cover menus.

## Other

- Swift 6, SwiftUI, with AppKit for the notch window.
- Launch at login.
- Permissions are requested per feature (calendar, camera, microphone, automation), with their status shown in Settings.
- No premium tier, no telemetry.
- English only.

## Milestones

Each milestone ends in a working app and includes that feature's basic settings.

1. Notch shell: window, open/close behavior, tabs, displays
2. Claude Code: status, approval card, Agents tab
3. Music and lyrics
4. Calendar
5. Tray and AirDrop
6. Clipboard, timer, notes, mirror, bookmarks
7. Settings polish (widget reorder, backgrounds, idle faces) and release

## Open risks

| Risk | How to resolve |
| --- | --- |
| Since macOS 15.4 the system "Now Playing" API is restricted. The unofficial workaround works on macOS 27.0.1 (milestone 3), but an update could break it. | The scripting fallback covers Apple Music and Spotify. |
| Notarizing needs a Developer ID Application certificate. None is installed on the development Mac. | Needs a paid Apple Developer membership before milestone 7. |
