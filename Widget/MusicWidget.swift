import AppKit
import OSLog
import SwiftUI
import WidgetKit

struct PlaybackEntry: TimelineEntry {
    let date: Date
    let track: NowPlaying?
}

struct PlaybackProvider: TimelineProvider {
    private let log = Logger(subsystem: "local.musicwidget.prototype.widget", category: "Snapshot")
    func placeholder(in context: Context) -> PlaybackEntry {
        PlaybackEntry(date: .now, track: NowPlaying(
            title: "Midnight Drive", artist: "The Satellites", playing: false,
            progress: TrackProgress(position: 68, duration: 209, sampledAt: .now)
        ))
    }

    func getSnapshot(in context: Context, completion: @escaping (PlaybackEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlaybackEntry>) -> Void) {
        completion(Timeline(entries: [currentEntry()], policy: .never))
    }

    private func currentEntry() -> PlaybackEntry {
        do {
            let track = try NowPlaying.load()
            let hasCover = track.artwork.flatMap(NSImage.init(data:)) != nil
            let hasTrack = track.hasTrack
            log.notice("Loaded playback snapshot (track: \(hasTrack), decoded cover: \(hasCover), seek: \(track.progress != nil), audio output: \(track.audioOutput != nil))")
            return PlaybackEntry(date: .now, track: track)
        } catch {
            let failure = error as NSError
            log.error("Reading playback snapshot failed (\(failure.domain, privacy: .public), \(failure.code))")
            return PlaybackEntry(date: .now, track: nil)
        }
    }
}

@main
struct MusicWidgetBundle: WidgetBundle {
    var body: some Widget { MusicWidget() }
}

struct MusicWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NowPlaying.widgetKind, provider: PlaybackProvider()) { entry in
            PlayerView(track: entry.track)
        }
        .configurationDisplayName("Wax")
        .description("See what’s playing and control playback.")
        .supportedFamilies([.systemMedium])
#if !MUSICWIDGET_COMPACT_LAYOUT
        .contentMarginsDisabled()
#endif
    }
}

struct PlayerView: View {
    let track: NowPlaying?

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
#if MUSICWIDGET_COMPACT_LAYOUT
        Group {
            if let track, track.hasTrack {
                VStack(spacing: 8) {
                    playerRow(track)
                    if let progress = track.progress {
                        seekBar(progress, playing: track.playing)
                    }
                }
            } else {
                idleLayout(track)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .containerBackground(.background, for: .widget)
#else
        let image = track?.artwork.flatMap(NSImage.init(data:))
        Group {
            if let track, track.hasTrack {
                recordLayout(track, image: image)
            } else {
                idleRecordLayout(track)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
        .containerBackground(for: .widget) { Self.field(for: image) }
#endif
    }

    // MARK: Record layout

    private func recordLayout(_ track: NowPlaying, image: NSImage?) -> some View {
        HStack(spacing: 14) {
            ZStack(alignment: .leading) {
                record
                    .padding(3)
                    // The record slides out of its sleeve while music plays.
                    .offset(x: track.playing ? 20 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.5), value: track.playing)
                sleeve(image)
            }
            .aspectRatio(1, contentMode: .fit)
            .padding(.trailing, 18)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                if let output = track.audioOutput {
                    Label(output, systemImage: "speaker.wave.2.fill")
                        .labelStyle(OutputLabelStyle())
                        .padding(.bottom, 4)
                }
                Text(track.title)
                    .font(.system(size: 21, weight: .bold).width(.condensed))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !track.artist.isEmpty {
                    Text(track.artist)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let progress = track.progress {
                    seekBar(progress, playing: track.playing, hitHeight: 14)
                    Spacer(minLength: 4)
                }
                transport(for: track, prominent: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func idleRecordLayout(_ track: NowPlaying?) -> some View {
        HStack(spacing: 18) {
            ZStack {
                record.accessibilityHidden(true)
                Link(destination: URL(string: "musicwidget-local://control/playSpotify")!) {
                    playButton(icon: "play.fill", size: 44, feedback: track?.buttonFeedback?[.playSpotify])
                }
                .accessibilityLabel("Play Spotify")
            }
            .aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 4) {
                Text(NowPlaying.idleTitle)
                    .font(.system(size: 21, weight: .bold).width(.condensed))
                Text("Press play to resume Spotify")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
            }
        }
    }

    private var record: some View {
        // Tinted widgets keep only opacity, so a solid black disc would turn into a white one.
        let fullColor = renderingMode == .fullColor
        return ZStack {
            Circle().fill(fullColor ? Color(white: 0.04) : .white.opacity(0.10))
            if fullColor {
                Circle().fill(AngularGradient(stops: [
                    .init(color: .white.opacity(0.02), location: 0), .init(color: .white.opacity(0.26), location: 0.10),
                    .init(color: .white.opacity(0.02), location: 0.22), .init(color: .white.opacity(0.02), location: 0.50),
                    .init(color: .white.opacity(0.20), location: 0.60), .init(color: .white.opacity(0.02), location: 0.72),
                    .init(color: .white.opacity(0.02), location: 1)
                ], center: .center, angle: .degrees(-70)))
            }
            ForEach(0..<9) { groove in
                Circle().inset(by: 3 + CGFloat(groove) * 4)
                    .stroke(fullColor ? .black.opacity(0.55) : .white.opacity(0.18), lineWidth: 0.75)
            }
            Circle().strokeBorder(.white.opacity(0.16), lineWidth: 0.5)
        }
    }

    private func sleeve(_ image: NSImage?) -> some View {
        Rectangle()
            .fill(.white.opacity(renderingMode == .fullColor ? 0 : 0.15))
            .background(renderingMode == .fullColor ? Color(hue: 0.98, saturation: 0.55, brightness: 0.42) : .clear)
            .overlay {
                if let image {
                    fullColorImage(image).scaledToFill()
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(renderingMode == .fullColor ? 0.45 : 0), radius: 6, x: 2, y: 3)
    }

    @ViewBuilder
    private func fullColorImage(_ image: NSImage) -> some View {
        if #available(macOS 15.0, *) {
            Image(nsImage: image).resizable().widgetAccentedRenderingMode(.fullColor)
        } else {
            Image(nsImage: image).resizable()
        }
    }

    private func playButton(icon: String, size: CGFloat, feedback: UUID?) -> some View {
        let glyph = PlaybackGlyph(icon: icon, size: size * 0.42, feedback: feedback)
        return Group {
            if renderingMode == .fullColor {
                Circle().overlay { glyph.foregroundStyle(.black) }
            } else {
                // Tinted widgets draw everything in one color, so cut the icon out of the disc.
                Circle().overlay { glyph.blendMode(.destinationOut) }.compositingGroup()
            }
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
    }

    static func field(for image: NSImage?) -> some View {
        let tone = image.flatMap(coverTone) ?? (hue: 0.98, saturation: 0.62)
        return LinearGradient(colors: [
            Color(hue: tone.hue, saturation: tone.saturation, brightness: 0.28),
            Color(hue: tone.hue, saturation: tone.saturation, brightness: 0.14)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The cover's main hue, favoring vivid pixels. Brightness is fixed by `field` so white text always reads.
    static func coverTone(_ image: NSImage) -> (hue: Double, saturation: Double)? {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let cover = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(cover, in: CGRect(x: 0, y: 0, width: side, height: side))
        var sum = SIMD3<Double>.zero
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let rgb = SIMD3(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) / 255
            let vividness = rgb.max() - rgb.min()
            sum += rgb * (vividness * vividness + 0.001)
        }
        guard sum.max() > 0 else { return (0, 0) }
        let color = NSColor(srgbRed: sum.x / sum.max(), green: sum.y / sum.max(), blue: sum.z / sum.max(), alpha: 1)
        return (color.hueComponent, min(0.72, color.saturationComponent))
    }

    // MARK: Compact layout

    private func idleLayout(_ track: NowPlaying?) -> some View {
        HStack(spacing: 14) {
            Text(NowPlaying.idleTitle)
                .font(.system(size: 24, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Link(destination: URL(string: "musicwidget-local://control/playSpotify")!) {
                PlaybackGlyph(icon: "play.fill", size: 13, feedback: track?.buttonFeedback?[.playSpotify])
                    .foregroundStyle(.background)
                    .frame(width: 28, height: 28)
                    .background(.primary, in: Circle())
            }
            .accessibilityLabel("Play Spotify")
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.primary)
    }

    private func playerRow(_ track: NowPlaying?) -> some View {
        HStack(spacing: 14) {
            cover(track?.artwork)
            VStack(alignment: .leading, spacing: 5) {
                Text(track?.title ?? "No track playing")
                    .font(.headline)
                    .lineLimit(1)
                Text(track?.artist ?? "Press play to resume")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                transport(for: track)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Shared controls

    private func transport(for track: NowPlaying?, prominent: Bool = false) -> some View {
        let playing = track?.playing == true
        let feedback = track?.buttonFeedback ?? [:]
        return HStack(alignment: .center, spacing: 0) {
            control(.previous, icon: "backward.end.fill", label: "Previous track",
                    prominent: prominent, feedback: feedback[.previous])
            control(.toggle, icon: playing ? "pause.fill" : "play.fill",
                    label: playing ? "Pause" : "Play", prominent: prominent, feedback: feedback[.toggle])
            control(.next, icon: "forward.end.fill", label: "Next track",
                    prominent: prominent, feedback: feedback[.next])
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func seekBar(_ progress: TrackProgress, playing: Bool, hitHeight: CGFloat = 18) -> some View {
        VStack(spacing: 1) {
            ZStack {
                playbackFill(progress, playing: playing)

                GeometryReader { bar in
                    HStack(spacing: 0) {
                        ForEach(Array(stride(from: 0, through: 100, by: 10)), id: \.self) { percent in
                            Link(destination: URL(string: "musicwidget-local://seek/\(percent)")!) {
                                Rectangle()
                                    .fill(.primary.opacity(0.01))
                                    // Half-width ends center every other area on its 10% mark.
                                    .frame(width: bar.size.width * (percent % 100 == 0 ? 0.05 : 0.1),
                                           height: hitHeight)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Seek to \(timestamp(progress.duration * Double(percent) / 100))")
                        }
                    }
                }
                .frame(height: hitHeight)
            }
            HStack {
                if playing {
                    Text(timerInterval: progress.interval, countsDown: false)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(timestamp(progress.position))
                    Spacer()
                }
                Text(timestamp(progress.duration))
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.primary.opacity(0.75))
        }
    }

    private func playbackFill(_ progress: TrackProgress, playing: Bool) -> some View {
        Group {
            if playing {
                ProgressView(timerInterval: progress.interval, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            } else {
                ProgressView(value: progress.position, total: progress.duration)
            }
        }
        .progressViewStyle(.linear)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func timestamp(_ seconds: TimeInterval) -> String {
        let wholeSeconds = Int(seconds.rounded(.down))
        if wholeSeconds >= 3600 {
            return String(format: "%d:%02d:%02d", wholeSeconds / 3600, wholeSeconds / 60 % 60, wholeSeconds % 60)
        }
        return String(format: "%d:%02d", wholeSeconds / 60, wholeSeconds % 60)
    }

    private func cover(_ data: Data?) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.08))
            if let data, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.secondary)
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }

    private func control(_ action: PlaybackAction, icon: String, label: String,
                         prominent: Bool, feedback: UUID?) -> some View {
        Link(destination: URL(string: "musicwidget-local://control/\(action.rawValue)")!) {
            if prominent && action == .toggle {
                playButton(icon: icon, size: 36, feedback: feedback)
            } else {
                PlaybackGlyph(icon: icon, size: prominent ? 17 : 13, feedback: feedback)
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: prominent ? 36 : 30, alignment: .center)
                    .background {
                        if action == .toggle {
                            Circle().fill(.primary.opacity(0.10)).frame(width: 28, height: 28)
                        }
                    }
                    .contentShape(Rectangle())
            }
        }
        .accessibilityLabel(label)
    }
}

private struct OutputLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 9, weight: .semibold))
            configuration.title.font(.system(size: 10, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(.white.opacity(0.72))
    }
}

private struct PlaybackGlyph: View {
    let icon: String
    let size: CGFloat
    let feedback: UUID?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size, weight: .semibold))
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            .id(feedback)
            .transition(reduceMotion ? .identity : .asymmetric(
                insertion: .scale(scale: 0.7).combined(with: .opacity),
                removal: .opacity
            ))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: feedback)
    }
}
