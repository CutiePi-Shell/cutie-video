# Cutie Video Player

An **MX Player-inspired** gesture video player built natively with **Qt6 Multimedia** and **Cutie Shell** (`Cutie` QML components & `Atmosphere` theming).

## Features

- **MX-Style Library & Folder Browser**
  - Auto-scans `~/Videos`, `~/Downloads`, `~/DCIM`, `~/Camera`, plus custom user folders (`+Dir`).
  - **Folders**, **All Videos**, and **Recent** views with live search (`CutieSearchBox`) and sorting (Date, Name, Size, Duration).
  - **Continue Watching** banner, `NEW` badges on unwatched videos, watch progress bars, and idle-only async thumbnail/duration probing (automatically pauses during playback so hardware decoders stay free).
  - **Network Stream** playback (`HTTP`, `HTTPS`, `HLS .m3u8`, `RTSP`) with recent stream history.
  - Supports opening video files or URLs directly from the command line or file manager (`cutie-video movie.mp4`).

- **MX Gesture-Driven Player**
  - **Left-side vertical swipe**: Screen brightness (smooth software overlay + optional Linux `/sys/class/backlight` sysfs).
  - **Right-side vertical swipe**: Audio volume.
  - **Horizontal swipe**: Scrub/seek with center timestamp & delta (`[+00:35]`) HUD.
  - **Double-tap**: Left (`-10s`), Center (`Play / Pause`), Right (`+10s`).
  - **Pinch-to-Zoom & Pan**: `50%` – `300%` zoom with drag panning.
  - **Long-press hold**: Temporary `2.0x` playback speed boost while held.
  - **Screen Lock (Kids / Pocket Lock)**: Disables all gestures and hides bars until unlocked.

- **Playback & Subtitle Controls**
  - **Aspect Ratio Cycle**: `Fit`, `Crop`, `Stretch`, `100% Original`, plus `0° / 90° / 180° / 270°` rotation.
  - **Playback Speed**: `0.25x` – `3.0x` presets plus fine `±0.05x` stepping.
  - **Subtitles (`CC`)**: Auto-detects sidecar `.srt`, `.vtt`, `.ass`, `.ssa` files, manual file picker, embedded track switching, live sync offset (`±0.1s / ±0.5s`), and font scaling.
  - **Audio Tracks**: Switch embedded audio tracks and mute/volume controls.
  - **Extras**: A–B Repeat loop, Repeat Off / One / All, Sleep Timer (`15m`, `30m`, `60m`, `End of Video`), frame Snapshot capture (`~/Pictures/CutieVideo/`), and full keyboard shortcuts (`Space`, arrows, `M`, `F`, `L`, `Esc`).

## Project Layout

- `src/videolibrary.h/.cpp` — `Cutie.Video` singleton (`VideoLibrary`) and `image://videothumb/` provider for folder/video scanning, resume position persistence, snapshots, and idle thumbnail probing.
- `src/subtitlemanager.h/.cpp` — `Cutie.Video` singleton (`SubtitleManager`) for sidecar auto-discovery, `.srt`/`.vtt`/`.ass`/`.ssa` parsing, and sync delay.
- `src/qml/main.qml`, `FolderVideosPage.qml`, `VideoRow.qml`, `Card.qml`, `NetworkStreamSheet.qml`, `MediaInfoSheet.qml` — Cutie-styled MX library interface.
- `src/qml/PlayerPage.qml` — Full gesture-driven MX playback screen.

## Build

```bash
cmake -B build
cmake --build build
./build/cutie-video
```
