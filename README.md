# Winamp23

> A native macOS Winamp client — because I miss it.

**Winamp23** is a from-scratch, native macOS music player that recreates the look and
feel of the classic **Winamp 2.9**. It started back in **2023** as a labour of
nostalgia: take the parts of classic Winamp I loved, borrow the hard-won skin-rendering
knowledge from the incredible [**webamp**](https://github.com/captbaritone/webamp)
project, and refactor it all into a real, pixel-perfect **SwiftUI + AppKit** app that
runs natively on the Mac.

It loads real Winamp 2.x `.wsz` skins, plays your music, and brings back the whole
draggable, snapping, shade-able three-window experience — the main player, the
equalizer, and the playlist editor.

<p align="center">
  <img src="docs/screenshots/full.png" alt="Winamp23 — main player, equalizer, and playlist docked together" width="300">
</p>

## Screenshots

| Main player | Equalizer | Playlist |
| :---: | :---: | :---: |
| ![Winamp23 main window](docs/screenshots/main.png) | ![Winamp23 equalizer](docs/screenshots/equalizer.png) | ![Winamp23 playlist](docs/screenshots/playlist.png) |

<p align="center">
  <img src="docs/screenshots/fun.png" alt="Winamp23 running on the desktop" width="420"><br>
  <em>…right where it belongs.</em>
</p>

## Features

- 🎨 **Real `.wsz` skins** — classic Winamp 2.x skins rendered pixel-perfect with
  nearest-neighbor scaling; load your own or reset to the bundled base skin.
- 🔊 **Native playback** — `AVAudioEngine` + `AVAudioPlayerNode` with volume, balance,
  and accurate seeking.
- 📊 **Spectrum visualizer** — live `vDSP` FFT analyzer drawn in the skin's colors.
- 🎚️ **10-band equalizer** — a real `AVAudioUnitEQ` with preamp, auto-preamp, built-in
  presets, and Winamp `.eqf` preset load/save.
- 📜 **Playlist editor** — add files/folders, select/crop/sort, M3U save & load, with
  shuffle and repeat.
- 🧲 **Window magnetism** — the EQ and playlist snap to the main window and move with
  it as a docked group (via AppKit child windows).
- 🪟 **Shade modes** — collapse any of the three windows to its thin titlebar strip.
- 🔍 **Double size** — the classic 2× mode, crisp at every pixel.

## Requirements

- macOS 14 or later
- Xcode 16 or later

## Building

```bash
git clone https://github.com/lvl23apps/winamp23.git
cd winamp23
open Winamp23.xcodeproj
```

Then build & run the **Winamp23** scheme (⌘R).

## Usage

- **Open music** — click eject, right-click → *Open File…*, or drag audio onto the player.
- **Load a skin** — drag a `.wsz` onto the player, or right-click → *Load Skin…*.
- **EQ / Playlist** — toggle with the **EQ** and **PL** buttons on the main window.
- **Move the stack** — drag the main window's title bar; docked windows follow.

## Credits & inspiration

- **Winamp** by Nullsoft — the original that this lovingly imitates.
- [**webamp**](https://github.com/captbaritone/webamp) by Jordan Eldredge
  (captbaritone) — the browser-based Winamp clone whose sprite coordinates, skin
  format knowledge, and layout data made this port possible.
- The bundled classic **base skin** ships from the webamp project.

Winamp23 is an independent, non-commercial fan project and is not affiliated with or
endorsed by Nullsoft or the Winamp trademark holders.

## License

Released under the [MIT License](LICENSE).
