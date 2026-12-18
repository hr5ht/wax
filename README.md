# Wax

A macOS widget that shows and controls what's playing in Apple Music and Spotify.

The album cover sits in front of a vinyl record that slides out while music plays and
tucks back in when you pause. The background takes its color from each cover.

- Previous, play/pause and next
- Click the progress bar to jump to the nearest 10% of the track
- Shows the title, artist and current audio output
- Follows whichever player is playing
- Opens at login and runs without a window

## Install

1. Download **[Wax.dmg](https://github.com/hr5ht/wax/releases/latest/download/Wax.dmg)**.
2. Open it and drag **Wax** to **Applications**.
3. Open Wax. macOS blocks it the first time because it isn't notarized by Apple. Go to
   **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
4. Start a track, and allow Automation access when macOS asks.
5. Open **Notification Center → Edit Widgets** and add **Wax**.

Wax needs macOS 14 or later and the Apple Music or Spotify desktop app. It works on Apple
silicon and Intel Macs.

## Good to know

- If nothing is playing, the play button on the record opens Spotify and resumes its queue.
- If both players are playing, Wax stays with the one you used last.
- macOS decides when widgets redraw, so the display can lag slightly behind the music.
- To stop Wax opening at login, go to **System Settings → General → Login Items**.

## Privacy

Wax has no account, analytics or server. It downloads Spotify covers from the address
Spotify provides. If Apple Music doesn't supply a cover, Wax sends the title and artist to
Apple's iTunes Search to find one.

## Build from source

You only need this to change the code. Install the Xcode Command Line Tools
(`xcode-select --install`), then run one of these:

- `./install.sh` builds Wax, moves it to Applications and opens it.
- `./build.sh` only builds `build/Wax.app`.
- `./release.sh` builds `build/Wax.dmg` for Apple silicon and Intel Macs.

Add `--compact` to the first two for a smaller layout that follows the system's light or
dark appearance.

## Project layout

| Path | Purpose |
| --- | --- |
| `App/` | Background app that reads and controls the players |
| `Widget/` | The widget |
| `Shared/` | Data passed from the app to the widget |
| `App/icon.swift` | Draws the icon; run `swift App/icon.swift` after editing it |

## License

[MIT](LICENSE)
