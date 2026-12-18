import Foundation
import Darwin

enum PlaybackAction: String, Codable {
    case previous, toggle, next, playSpotify
}

struct NowPlaying: Codable, Equatable {
    let title: String
    let artist: String
    var playing: Bool
    var artwork: Data? = nil
    var progress: TrackProgress? = nil
    var audioOutput: String? = nil
    var trackAvailable: Bool? = nil
    var buttonFeedback: [PlaybackAction: UUID]? = nil

    var hasTrack: Bool { trackAvailable ?? (title != Self.idleTitle) }

    static let widgetKind = "MusicWidget"
    static let idleTitle = "No track playing"

    static let snapshotURL: URL = {
        // Foundation's home-directory helpers can return the widget's sandbox home.
        var entry = passwd()
        var result: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: 16_384)
        let home = buffer.withUnsafeMutableBufferPointer { buffer -> String? in
            guard getpwuid_r(getuid(), &entry, buffer.baseAddress, buffer.count, &result) == 0,
                  let path = result?.pointee.pw_dir else { return nil }
            return String(cString: path)
        }
        return URL(fileURLWithPath: home ?? NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Library/Application Support/local.musicwidget.prototype/now-playing.json")
    }()

    static func load() throws -> Self {
        let data = try Data(contentsOf: snapshotURL)
        return try JSONDecoder().decode(Self.self, from: data)
    }
}

struct TrackProgress: Codable, Equatable {
    let position: TimeInterval
    let duration: TimeInterval
    let sampledAt: Date

    var interval: ClosedRange<Date> {
        let start = sampledAt.addingTimeInterval(-position)
        return start...start.addingTimeInterval(duration)
    }

    func estimatedPosition(at date: Date, playing: Bool) -> TimeInterval {
        let elapsed = playing ? max(0, date.timeIntervalSince(sampledAt)) : 0
        return min(duration, position + elapsed)
    }
}
