import SwiftUI

struct PlayerWidget: View {
    let music: MusicStore

    var body: some View {
        if let track = music.track {
            VStack(spacing: 6) {
                header(track)
                Scrubber(track: track) { music.send(.seek($0)) }
                    .id(track.identity)
                controls(track)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "music.note")
                    .font(.system(size: 30))
                    .accessibilityHidden(true)
                Text(music.universalUnavailable ? "Allow players in Settings" : "Nothing playing")
                    .font(.system(size: 12))
                    .lineLimit(1)
            }
            .foregroundStyle(Color(white: 0.56))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func header(_ track: Track) -> some View {
        HStack(spacing: 10) {
            Artwork(image: music.artwork, size: 52, cornerRadius: 8)
                .overlay(alignment: .bottomTrailing) {
                    if let siteIcon = music.siteIcon {
                        Image(nsImage: siteIcon)
                            .resizable()
                            .frame(width: 18, height: 18)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .offset(x: 4, y: 4)
                    } else if let bundleID = track.bundleID, InstalledAppIcon.image(bundleID: bundleID) != nil {
                        ProductIcon(bundleID: bundleID, size: 18)
                            .offset(x: 4, y: 4)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 12, weight: .semibold))
                Text(track.artist)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if !music.lyrics.isEmpty {
                    LyricText(track: track, lines: music.lyrics)
                        .font(.system(size: 11))
                        .foregroundStyle(.tint)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func controls(_ track: Track) -> some View {
        HStack(spacing: 14) {
            control("backward.fill", "Previous track", .previous)
            control(track.isPlaying ? "pause.fill" : "play.fill", track.isPlaying ? "Pause" : "Play", .togglePlayPause)
                .font(.system(size: 18))
            control("forward.fill", "Next track", .next)
        }
        .font(.system(size: 13))
        .buttonStyle(.plain)
    }

    private func control(_ symbol: String, _ label: String, _ command: PlayerCommand) -> some View {
        Button {
            music.send(command)
        } label: {
            Image(systemName: symbol)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 24)
                .contentShape(Rectangle())
        }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.1))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .accessibilityHidden(true)
    }
}

struct LyricText: View {
    let track: Track
    let lines: [LyricLine]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            if let text = LRC.text(at: track.position(at: context.date), in: lines) {
                Text(text)
            } else {
                Image(systemName: "music.note")
                    .accessibilityLabel("Instrumental")
            }
        }
    }
}

private struct Scrubber: View {
    let track: Track
    let seek: (TimeInterval) -> Void

    @State private var dragged: TimeInterval?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let position = dragged ?? track.position(at: context.date)
            HStack(spacing: 6) {
                Text(Track.timeText(position))
                bar(position)
                Text(track.duration > 0 ? Track.timeText(track.duration) : "--:--")
            }
            .font(.system(size: 9).monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .frame(height: 14)
    }

    private func bar(_ position: TimeInterval) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule()
                    .fill(.white)
                    .frame(width: track.duration > 0 ? proxy.size.width * min(1, position / track.duration) : 0)
            }
            .frame(height: 4)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { dragged = time(at: $0.location.x, width: proxy.size.width) }
                    .onEnded {
                        seek(time(at: $0.location.x, width: proxy.size.width))
                        // Held briefly so the bar does not jump back before the player reports the new position.
                        Task {
                            try? await Task.sleep(for: .seconds(0.8))
                            dragged = nil
                        }
                    },
                isEnabled: track.duration > 0
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue(Track.timeText(position))
        .accessibilityAdjustableAction { direction in
            seek(position + (direction == .increment ? 10 : -10))
        }
    }

    private func time(at x: CGFloat, width: CGFloat) -> TimeInterval {
        width > 0 ? track.duration * min(1, max(0, x / width)) : 0
    }
}

struct ClosedMusicView: View {
    let music: MusicStore
    let notchWidth: CGFloat?
    let barHeight: CGFloat
    let showsLyrics: Bool
    let followsAudio: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Artwork(image: music.artwork, size: min(barHeight - 8, 22), cornerRadius: 5)
                    .frame(width: NotchGeometry.wingWidth)
                if let notchWidth {
                    Color.clear.frame(width: notchWidth)
                } else {
                    Text(music.track?.title ?? "")
                        .frame(maxWidth: .infinity)
                }
                Waveform(audio: music.audio, isPlaying: music.track?.isPlaying == true, followsAudio: followsAudio)
                    .frame(width: NotchGeometry.wingWidth)
            }
            .frame(height: barHeight)
            if showsLyrics, let track = music.track {
                RollingLyrics(track: track, lines: music.lyrics)
                    .id(track.identity)
                    .frame(height: NotchGeometry.lyricsHeight, alignment: .top)
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playing \(music.track?.title ?? "") by \(music.track?.artist ?? "")")
    }
}

private struct Waveform: View {
    let audio: AudioLevelMonitor
    let isPlaying: Bool
    let followsAudio: Bool

    var body: some View {
        Group {
            if followsAudio, audio.isReceivingAudio {
                HStack(spacing: 2) {
                    ForEach(audio.levels.indices, id: \.self) { band in
                        Capsule()
                            .frame(width: 2.5, height: 3 + 13 * CGFloat(audio.levels[band]))
                    }
                }
                .animation(.linear(duration: 0.06), value: audio.levels)
            } else {
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative, isActive: isPlaying)
            }
        }
        .task(id: followsAudio && isPlaying) {
            if followsAudio, isPlaying {
                await audio.follow()
            }
        }
    }
}

private struct RollingLyrics: View {
    let track: Track
    let lines: [LyricLine]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            let rows = LRC.window(at: track.position(at: context.date), in: lines)
            ZStack {
                ForEach(rows) { row in
                    line(row)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: NotchGeometry.lyricRowHeight * 3)
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.8), value: rows)
        }
    }

    private func line(_ row: LyricRow) -> some View {
        let isCurrent = row.slot == 0
        let travel = reduceMotion ? 0 : NotchGeometry.lyricRowHeight
        return Group {
            if let text = row.text {
                Text(text)
            } else {
                Image(systemName: "music.note")
                    .accessibilityLabel("Instrumental")
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .minimumScaleFactor(0.85)
        .padding(.horizontal, 16)
        .frame(height: NotchGeometry.lyricRowHeight)
        .scaleEffect(isCurrent ? 1 : 0.84)
        .opacity(isCurrent ? 1 : 0.35)
        .blur(radius: isCurrent ? 0 : 0.5)
        .offset(y: CGFloat(row.slot) * NotchGeometry.lyricRowHeight)
        .transition(.asymmetric(
            insertion: .offset(y: travel).combined(with: .opacity),
            removal: .offset(y: -travel).combined(with: .opacity)
        ))
    }
}
