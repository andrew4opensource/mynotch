<p align="center"><img src="docs/logo/mynotch-logo.svg" width="128" alt="mynotch logo"></p>

# mynotch

A notch app for macOS 15 or later. See [SPEC.md](SPEC.md) for the plan.

## Build

Requires Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
xcodebuild -project MyNotch.xcodeproj -scheme MyNotch -derivedDataPath build build
open build/Build/Products/Debug/MyNotch.app
```

Run the tests with `xcodebuild -project MyNotch.xcodeproj -scheme MyNotch -derivedDataPath build test`.

## Use

- Hover the notch, press ⌃⌥N, or drag a file onto it.
- The menu bar icon opens Settings and quits the app.

## Music

The Player widget on Home shows what is playing in any app, including browsers, with artwork, a scrubber and playback controls. While music plays and no agent needs the notch, the closed notch shows the artwork, a wave that moves with the audio, and the previous, current and next lyric lines.

- The wave needs the System Audio Recording permission. The sound is only measured, never saved. Turn it off in Settings → Player.

- Reading other apps' playback relies on an unofficial macOS interface, run through the built-in `osascript` (tested on macOS 27.0.1). If it stops working, allow Apple Music or Spotify in Settings → Player.
- Synced lyrics come from [LRCLIB](https://lrclib.net). The title, artist, album and length of the track are sent there. Turn this off in Settings → Player.
- Product icons are read from the apps installed on your Mac; none ship with mynotch.

## Calendar

The Calendar widget on Home shows the events of the selected day, with the days before and after beside it. Five minutes before a timed event starts, the closed notch shows its title and a countdown, unless an agent needs you.

- Click Allow Access on the widget, or in Settings → Calendar. Events are only read, on this Mac.
- Settings → Calendar turns each calendar on or off, and the meeting notice with them.
- Local builds are signed ad hoc, so macOS may ask for the permission again after a rebuild.

## Bookmarks, Notes, Timer and Mirror

- **Bookmarks** open apps, folders and links. Add them with the + on Home or in Settings → Bookmarks, where you can also rename and reorder them.
- **Notes** is one scratchpad, saved on this Mac as you type.
- **Timer** is a Pomodoro timer: 25 minute focus, 5 minute break, 15 minutes after the fourth focus. The lengths are in Settings → Timer. It keeps time through sleep. The closed notch shows the last minute and the end, unless an agent needs your approval. The next countdown waits for you to press play.
- **Mirror** shows your camera after you click it, and stops when you click again or the notch closes. Shape and camera are in Settings → Mirror.

## Clipboard

The Clipboard tab keeps copied text, links and images. Click a card to copy it again.

- History stays on this Mac, unencrypted, in `~/Library/Application Support/mynotch/Clipboard`, for 7 days or 200 items.
- Copies that password managers mark as concealed or temporary are skipped, as are copies made while an excluded app is in front (Settings → Clipboard). A password manager that does not mark its copies and copies from a menu bar popup can still be recorded.
- Only plain text is kept from formatted text, and copied files are not recorded.
- Clear Clipboard History deletes everything stored. Turn history off in Settings → Clipboard.

## Voice notes

Press ⌃⌥R anywhere, or Record in the Voice tab, and press it again to stop. While you speak, Apple's dictation shows a rough preview in the language picked with the ID / EN switch. Then Whisper, running on your Mac, writes the final text, including mixed Indonesian and English.

The first recording downloads the Whisper model (about 626 MB). Until it is ready, notes keep Apple's text and offer **Use Whisper** later. Notes keep their audio, can be edited and copied, and both `.txt` and `.m4a` can be dragged out, saved to Downloads or added to the Tray.

## Teleprompter

Open the Teleprompter tab, type or paste a script, and press Play. After a 3-second countdown the script scrolls under the camera: the current line is bright, the two before and after are dimmed. Hover it for controls, or use these shortcuts while a script is playing or paused:

| Shortcut | Action |
| --- | --- |
| ⌃⌥Space | Play or pause |
| ⌃⌥↑ / ⌃⌥↓ | Faster or slower, in steps of 10 words per minute |
| ⌃⌥← / ⌃⌥→ | Back or forward one line |

Opening the notch or receiving an approval request pauses it. The script is hidden from screen sharing by default (Settings → Teleprompter); some capture tools can still record it.

## Tray

Drag files, folders or links to the notch to keep them in the Tray, then drag them back out into any app.

- The Tray remembers where a file is and never copies it, so it follows moves and renames. A file that is deleted or moved to the Trash leaves the Tray.
- Double-click an item to open it. Right-click it for Show in Finder, AirDrop and Remove.
- Drop onto the AirDrop column to send straight away, or click the column to send everything in the Tray.
- Dragging a file out to a Finder folder may move it, as dragging the file itself would.
- Items that exist only as a promise to create a file, such as photos dragged from Photos, are not accepted.

## Convert

Drop pictures, sound, video or PDFs on the Convert column of the Tray, then pick a format. Drag the results out, save them to Downloads or keep them in the Tray.

| Input | Output |
| --- | --- |
| PNG, JPG, HEIC, TIFF, GIF, WebP, BMP | JPG, PNG, HEIC, TIFF, PDF (several pictures make one PDF) |
| MP3, WAV, M4A, AAC, FLAC, AIFF, CAF, OGG, Opus | MP3, WAV, M4A, FLAC, AIFF, OGG |
| MOV, MP4, M4V, WebM | MP4, MOV, GIF, M4A, MP3, WebM |
| PDF | One PNG or JPG per page |

Pictures also get two tools, which run on your Mac:

- **Remove BG** saves the subject as a transparent PNG.
- **Copy Text** puts the text in the picture on the clipboard and saves it as a text file.

- MP3, OGG and WebM need ffmpeg (`brew install ffmpeg`). Without it they are greyed out.
- GIFs are 480 pixels wide at 12 frames per second, from videos up to 60 seconds.
- Results you do not save or keep in the Tray are deleted after 24 hours.

### Download from a link

Paste or type a link in the Convert area, drop one on the Convert column, or click "Use copied link". Choose any of MP4, MP3, Subtitles and Thumbnail, then Download. The results behave like converted files.

- Needs [yt-dlp](https://github.com/yt-dlp/yt-dlp) and ffmpeg, which you install yourself: `brew install yt-dlp ffmpeg`. If mynotch cannot find them, choose them in Settings > Tray.
- Single videos only. Playlists, live streams, and videos that need a login (private or age-restricted) are not supported.
- If downloads start failing, update yt-dlp: `brew upgrade yt-dlp`.
- Only save content you have the right to save. Many sites, YouTube included, forbid downloading in their terms, and you are responsible for what you download.

## Coding agents

1. Open Settings → Agents and click Install next to each agent you use. This adds hooks to that agent's settings file and saves a backup beside it. OpenCode gets a small plugin instead.
2. Start a new session of that agent.

| Agent | Status | Approval card | Installed in |
| --- | --- | --- | --- |
| Claude Code | yes | yes | `~/.claude/settings.json` |
| Codex, command line and ChatGPT app | yes | yes, for 60 seconds | `~/.codex/hooks.json` |
| Antigravity, app, IDE and `agy` | yes | no | `~/.gemini/config/hooks.json` |
| Gemini CLI | yes | no, but it shows when one is needed | `~/.gemini/settings.json` |
| OpenCode | yes | yes | `~/.config/opencode/plugins/mynotch.js` |

- Codex skips new hooks until you trust them: run `/hooks`, or open Settings > Hooks in the ChatGPT app. It shows its own prompt only after the card is answered or its 60 seconds are over.
- Antigravity and Gemini CLI do not let a hook answer a permission prompt.

When an agent asks for permission, a card appears on the display you are working on. Answer it with **Allow once** (⌃⌥Y) or **Deny** (⌃⌥D), or answer the agent's own prompt as usual. The Agents tab lists the sessions that are working or need you; idle ones are hidden. Click one to jump to where it runs:

- **Claude or ChatGPT app:** opens that conversation.
- **Antigravity app:** brings the app forward. It has no known link to a single conversation.
- **Terminal and iTerm2:** selects the tab. Other terminals and editors come forward.
- **Orca:** opens the workspace of the session.

If that place is gone, the agent's own app opens instead, or Terminal in the project folder.

The Agents tab shows how much of your Claude Code, Codex or Antigravity plan limits is used. Click an icon to switch between the ones you have. While the tab is open, mynotch asks the selected agent's own command line tool, at most every 5 minutes unless you refresh: `claude -p /usage`, `codex app-server` or `agy usage`. The Codex tool inside the ChatGPT app works too. It costs no tokens and mynotch never reads your sign-in token.

Other agents can connect through the [local protocol](docs/agent-protocol.md).
