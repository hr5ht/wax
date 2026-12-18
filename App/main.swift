import AppKit
import OSLog
import WidgetKit
import ImageIO
import Carbon
import CoreAudio
import ServiceManagement

enum Player: String, CaseIterable, Identifiable {
    case music, spotify

    var id: Self { self }

    var name: String {
        switch self {
        case .music: "Apple Music"
        case .spotify: "Spotify"
        }
    }

    var bundleID: String {
        switch self {
        case .music: "com.apple.Music"
        case .spotify: "com.spotify.client"
        }
    }

    var stateChange: Notification.Name {
        switch self {
        case .music: Notification.Name("com.apple.Music.playerInfo")
        case .spotify: Notification.Name("com.spotify.client.PlaybackStateChanged")
        }
    }
}

private struct Track {
    let player: Player
    let id: String
    let album: String
    let artworkURL: URL?
    let view: NowPlaying
}

private struct ArtworkSearch: Decodable {
    struct Song: Decodable {
        let trackName: String
        let artistName: String
        let collectionName: String?
        let artworkUrl100: URL?
    }

    let results: [Song]
}

@MainActor
final class Playback {
    private let log = Logger(subsystem: "local.musicwidget.prototype", category: "Playback")
    private var lastPlayer = UserDefaults.standard.string(forKey: "lastPlayer").flatMap(Player.init(rawValue:))
    private var artworkKey: String?
    private var artwork: Data?
    private var artworkRequest: Task<Void, Never>?
    private var published: NowPlaying?
    private var publishedPlayer: Player?
    private var hasWrittenSnapshot = false
    private var requestedAccess: Set<Player> = []
    private var startingSpotify = false
    private var buttonFeedback: [PlaybackAction: UUID]?

    func refresh(force: Bool = false) {
        let output = currentAudioOutput()
        guard let selected = activeTrack() else {
            updateArtwork(for: nil)
            publish(NowPlaying(title: NowPlaying.idleTitle, artist: "",
                               playing: false, audioOutput: output, trackAvailable: false,
                               buttonFeedback: buttonFeedback))
            return
        }
        remember(selected.player)
        var snapshot = selected.view
        updateArtwork(for: selected)
        snapshot.artwork = artwork
        snapshot.audioOutput = output
        snapshot.buttonFeedback = buttonFeedback
        publish(snapshot, player: selected.player, force: force)
    }

    private func currentAudioOutput() -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var output = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &output) == noErr,
              output != kAudioObjectUnknown else { return nil }

        address.mSelector = kAudioObjectPropertyName
        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout.size(ofValue: name))
        guard AudioObjectGetPropertyData(output, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    func control(_ action: PlaybackAction) {
        if action == .playSpotify {
            Task { await playSpotify() }
            return
        }
        let running = Player.allCases.filter(isRunning)
        let fallback = running.first ?? lastPlayer ?? .music
        let player = running.count == 1 ? fallback : activeTrack()?.player ?? fallback
        guard running.contains(player) || action == .toggle else { return }

        let command: String
        switch action {
        case .toggle:
            command = """
            set initialState to player state as text
            if initialState is "playing" then
                pause
            else
                play
            end if
            set finalState to player state as text
            try
                return {initialState, finalState, player position}
            on error
                return {initialState, finalState}
            end try
            """
        case .previous: command = "previous track"
        case .next: command = "next track"
        case .playSpotify: return
        }

        do {
            let result = try script(command, for: player)
            remember(player)
            recordFeedback(for: action)
            if action == .toggle,
               let before = result.atIndex(1)?.stringValue,
               let after = result.atIndex(2)?.stringValue {
                log.notice("Play/pause for \(player.name, privacy: .public): \(before, privacy: .public) → \(after, privacy: .public)")
                if publishedPlayer == player, var snapshot = published, snapshot.hasTrack {
                    let now = Date.now
                    if let progress = snapshot.progress {
                        let position = result.atIndex(3)?.doubleValue
                            ?? progress.estimatedPosition(at: now, playing: snapshot.playing)
                        snapshot.progress = TrackProgress(position: min(progress.duration, max(0, position)),
                                                          duration: progress.duration, sampledAt: now)
                    }
                    // Players still report the old state right after the command; the next refresh confirms.
                    snapshot.playing = before != "playing"
                    snapshot.buttonFeedback = buttonFeedback
                    publish(snapshot, player: player)
                    return
                }
            }
            refresh()
        } catch {
            report(error, for: player)
        }
    }

    private func playSpotify() async {
        guard !startingSpotify else { return }
        startingSpotify = true
        defer { startingSpotify = false }
        let player = Player.spotify

        do {
            if !isRunning(player) {
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID) else {
                    log.error("Spotify is unavailable on this Mac.")
                    return
                }
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = false
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            }
            _ = try script("play", for: player)
            remember(player)
            recordFeedback(for: .playSpotify)
            refresh(force: true)
        } catch {
            report(error, for: player)
        }
    }

    func seek(percent: Int) {
        guard (0...100).contains(percent), let player = activeTrack()?.player else { return }
        let scale = player == .spotify ? 1000 : 1
        let command = """
        set trackLength to (duration of current track) / \(scale)
        set initialPosition to player position
        if trackLength > 0 then
            set targetPosition to trackLength * \(percent) / 100
            if targetPosition ≥ trackLength then set targetPosition to trackLength - 0.25
            if targetPosition < 0 then set targetPosition to 0
            set player position to targetPosition
        end if
        return {initialPosition, player position}
        """
        do {
            let result = try script(command, for: player)
            let before = result.atIndex(1)?.doubleValue ?? 0
            let after = result.atIndex(2)?.doubleValue ?? 0
            log.notice("Seek for \(player.name, privacy: .public): \(before) → \(after) seconds")
            remember(player)
            refresh(force: true)
        } catch {
            report(error, for: player)
        }
    }

    private func recordFeedback(for action: PlaybackAction) {
        var updated = buttonFeedback ?? [:]
        updated[action] = UUID()
        buttonFeedback = updated
    }

    func pause(_ player: Player) {
        guard isRunning(player) else { return }
        do {
            _ = try script("pause", for: player)
            remember(player)
            refresh()
        } catch {
            report(error, for: player)
        }
    }

    private func remember(_ player: Player) {
        guard lastPlayer != player else { return }
        lastPlayer = player
        UserDefaults.standard.set(player.rawValue, forKey: "lastPlayer")
    }

    private func isRunning(_ player: Player) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: player.bundleID).isEmpty
    }

    private func activeTrack() -> Track? {
        let tracks = readTracks()
        let playing = tracks.filter { $0.view.playing }
        let candidates = playing.isEmpty ? tracks : playing
        return candidates.first { $0.player == lastPlayer } ?? candidates.first
    }

    private func readTracks() -> [Track] {
        Player.allCases.compactMap { player in
            guard isRunning(player) else { return nil }
            let target = NSAppleEventDescriptor(bundleIdentifier: player.bundleID)
            let permission = AEDeterminePermissionToAutomateTarget(
                target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), false
            )
            // Let the first read request the standard macOS prompt once per session.
            guard permission == noErr ||
                  (permission == errAEEventWouldRequireUserConsent && requestedAccess.insert(player).inserted)
            else { return nil }

            let identifier = player == .spotify ? "id" : "persistent ID"
            let artworkProperty = player == .spotify ? "artwork url of currentItem" : "missing value"
            let durationScale = player == .spotify ? 1000 : 1
            let command = """
            set playbackState to (player state as text)
            try
                set currentItem to current track
                set trackName to name of currentItem
                set trackArtist to artist of currentItem
                set trackIdentifier to \(identifier) of currentItem
                set trackAlbum to ""
                set coverURL to missing value
                set trackLength to 0
                set elapsedPosition to 0
                try
                    set trackAlbum to album of currentItem
                end try
                try
                    set coverURL to \(artworkProperty)
                end try
                try
                    set trackLength to (duration of currentItem) / \(durationScale)
                    set elapsedPosition to player position
                end try
                return {playbackState, trackName, trackArtist, trackIdentifier, coverURL, trackAlbum, trackLength, elapsedPosition}
            on error
                return {playbackState}
            end try
            """
            let result: NSAppleEventDescriptor
            do {
                result = try script(command, for: player)
            } catch {
                report(error, for: player)
                return nil
            }
            let playing = result.atIndex(1)?.stringValue == "playing"
            let name = result.numberOfItems > 1 ? result.atIndex(2)?.stringValue : nil
            guard playing || name != nil else { return nil }
            let title = name ?? "Now playing"
            let artist = result.atIndex(3)?.stringValue ?? ""
            let id = result.atIndex(4)?.stringValue ?? title
            let artworkText = result.atIndex(5)?.stringValue
            let url = artworkText.flatMap { URL(string: $0) }
            let duration = result.atIndex(7)?.doubleValue ?? 0
            let position = result.atIndex(8)?.doubleValue ?? 0
            let progress = duration.isFinite && duration > 0 && position.isFinite
                ? TrackProgress(position: min(duration, max(0, position)), duration: duration, sampledAt: .now)
                : nil
            return Track(player: player, id: id, album: result.atIndex(6)?.stringValue ?? "", artworkURL: url,
                         view: NowPlaying(title: title, artist: artist, playing: playing,
                                          progress: progress, trackAvailable: true))
        }
    }

    private func updateArtwork(for track: Track?) {
        let key = track.map { "\($0.player.rawValue):\($0.id)" }
        guard artworkKey != key else { return }
        artworkRequest?.cancel()
        artworkKey = key
        artwork = nil
        guard let track else { return }
        if track.player == .music {
            for property in ["raw data", "data"] {
                if let data = try? script("get \(property) of artwork 1 of current track", for: .music).data,
                   let image = Self.thumbnail(data) {
                    artwork = image
                    return
                }
            }
        }
        artworkRequest = Task { [weak self] in
            var coverURL = track.artworkURL
            if coverURL == nil && track.player == .music {
                // The catalog lists 100 px covers; the same path serves larger ones.
                coverURL = await Self.catalogArtwork(for: track).flatMap {
                    URL(string: $0.absoluteString.replacingOccurrences(of: "100x100", with: "300x300"))
                }
            }
            guard let url = coverURL, url.scheme == "https",
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  !Task.isCancelled, let self, self.artworkKey == key else { return }
            self.artwork = Self.thumbnail(data)
            self.refresh()
        }
    }

    private static func catalogArtwork(for track: Track) async -> URL? {
        guard !track.view.artist.isEmpty else { return nil }
        var search = URLComponents(string: "https://itunes.apple.com/search")!
        search.queryItems = [
            URLQueryItem(name: "term", value: "\(track.view.title) \(track.view.artist)"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "15")
        ]
        guard let url = search.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(ArtworkSearch.self, from: data) else { return nil }
        let matches = response.results.filter {
            $0.trackName.localizedCaseInsensitiveCompare(track.view.title) == .orderedSame &&
            $0.artistName.localizedCaseInsensitiveCompare(track.view.artist) == .orderedSame
        }
        if track.album.isEmpty { return matches.first?.artworkUrl100 }
        return matches.first {
            $0.collectionName?.localizedCaseInsensitiveCompare(track.album) == .orderedSame
        }?.artworkUrl100
    }

    private static func thumbnail(_ data: Data) -> Data? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 256
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }

    private func publish(_ snapshot: NowPlaying, player: Player? = nil, force: Bool = false) {
        if !force, hasWrittenSnapshot, player == publishedPlayer, let previous = published {
            var comparable = snapshot
            comparable.progress = previous.progress
            if comparable == previous {
                switch (snapshot.progress, previous.progress) {
                case (nil, nil): return
                case let (current?, earlier?) where current.duration == earlier.duration:
                    let estimated = earlier.estimatedPosition(at: current.sampledAt, playing: previous.playing)
                    if abs(current.position - estimated) < 2.5 { return }
                default: break
                }
            }
        }
        do {
            let url = NowPlaying.snapshotURL
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
            hasWrittenSnapshot = true
            published = snapshot
            publishedPlayer = player
            WidgetCenter.shared.reloadTimelines(ofKind: NowPlaying.widgetKind)
        } catch {
            log.error("Could not save widget snapshot: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func script(_ command: String, for player: Player) throws -> NSAppleEventDescriptor {
        let source = """
        with timeout of 3 seconds
            tell application id "\(player.bundleID)"
                \(command)
            end tell
        end timeout
        """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            throw NSError(domain: "MusicWidgetAppleScript", code: code)
        }
        return result ?? NSAppleEventDescriptor.null()
    }

    private func report(_ error: Error, for player: Player) {
        let code = (error as NSError).code
        let message = code == -1743 || code == -1744
            ? "Allow access in System Settings → Privacy & Security → Automation."
            : "The player couldn’t respond (error \(code))."
        log.error("\(player.name, privacy: .public): \(message, privacy: .public)")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let playback = Playback()
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        playback.refresh()
        openAtLogin()
        for player in Player.allCases {
            // Background apps only get these on time with .deliverImmediately.
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(playerChanged), name: player.stateChange,
                object: nil, suspensionBehavior: .deliverImmediately)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.playback.refresh() }
        }
    }

    /// Registers once, so turning Wax off in System Settings → Login Items sticks.
    private func openAtLogin() {
        guard Bundle.main.bundlePath.hasPrefix("/Applications/"),
              !UserDefaults.standard.bool(forKey: "registeredAtLogin") else { return }
        let log = Logger(subsystem: "local.musicwidget.prototype", category: "Login")
        do {
            try SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "registeredAtLogin")
            log.notice("Open at login registered (status \(SMAppService.mainApp.status.rawValue))")
        } catch {
            log.error("Could not register open at login: \(error.localizedDescription, privacy: .public)")
        }
    }

    @objc private func playerChanged(_ notification: Notification) {
        // Players also send "Stopped" while quitting, when a script could relaunch them; the timer covers it.
        guard notification.userInfo?["Player State"] as? String != "Stopped" else { return }
        playback.refresh()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard url.scheme == "musicwidget-local" else { continue }
            let value = String(url.path.dropFirst())
            if url.host == "control", let action = PlaybackAction(rawValue: value) {
                playback.control(action)
            } else if url.host == "seek", let percent = Int(value) {
                playback.seek(percent: percent)
            } else if url.host == "pause", let player = Player(rawValue: value) {
                // WidgetKit can retain links from an older rendered timeline.
                playback.pause(player)
            }
        }
    }
}

@main
struct MusicWidgetApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
