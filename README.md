# Wax

A macOS widget that shows and controls what's playing in Apple Music and Spotify.

The album cover sits in front of a vinyl record that slides out while music plays and
tucks back in when you pause. The background takes its color from each cover.

- Previous, play/pause and next
- Click the progress bar to jump to the nearest 10% of the track
- Shows the title, artist and current audio output
- Follows whichever player is playing
- Opens at login and runs without a window

## Requirements

- macOS 14 or later
- Apple Music or Spotify desktop app
- Xcode Command Line Tools (`xcode-select --install`)

## Install

```sh
./install.sh
```

This builds Wax, moves it to Applications and opens it. Then:

1. Start a track, and allow Automation access if macOS asks.
2. Open **Notification Center → Edit Widgets** and add **Wax**.

Use `./install.sh --compact` for a smaller layout that follows the system's light or dark
appearance. To build without installing, run `./build.sh`; the app goes to `build/Wax.app`.

## Good to know

- If nothing is playing, the play button on the record opens Spotify and resumes its queue.
- If both players are playing, Wax stays with the one you used last.
- macOS decides when widgets redraw, so the display can lag slightly behind the music.
- To stop Wax opening at login, go to **System Settings → General → Login Items**.

## Privacy

Wax has no account, analytics or server. It downloads Spotify covers from the address
Spotify provides. If Apple Music doesn't supply a cover, Wax sends the title and artist to
Apple's iTunes Search to find one.

## Project layout

| Path | Purpose |
| --- | --- |
| `App/` | Background app that reads and controls the players |
| `Widget/` | The widget |
| `Shared/` | Data passed from the app to the widget |
| `App/icon.swift` | Draws the icon; run `swift App/icon.swift` after editing it |
