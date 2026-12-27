<p align="center">
  <img src="Resources/PinchPad.svg" width="128" height="128" alt="PinchPad Logo" />
</p>

# PinchPad

A classic Launchpad-style full-screen app launcher for **macOS 26 (Tahoe)** and **macOS 27**, built with **Pure AppKit**, native **Liquid Glass (`NSGlassEffectView`)**, `Accelerate` (`vImage`) blurred Desktop wallpaper backdrop, and an **ultra-lean 60-second Warm Pool** architecture ideal for 8 GB RAM Apple Silicon Macs.

## Screenshots

| Desktop Overlay (with Dock & Menu Bar) | Full-Screen Space Overlay |
| :---: | :---: |
| ![PinchPad Desktop Overlay](docs/img/1.png) | ![PinchPad Full-Screen Space Overlay](docs/img/2.png) |

<p align="center">
  <img src="docs/img/3.png" width="760" alt="PinchPad Settings and Menu Bar" />
</p>

## Features

- **Authentic Apple Launchpad Look & Feel**:
  - Softly blurred real Desktop wallpaper backdrop using **`Accelerate` (`vImage`)** tent blur + color matrix prewarmed off the main thread (zero `CoreImage` / Metal RAM overhead).
  - Adapts automatically to **all Dock sizes & positions** (Bottom, Left, Right, Auto-Hide), **Menu Bar height**, and **MacBook Notches**, with an optional **Hide Menu Bar & Dock (Full-Screen Cover)** mode in Settings.
  - Large **104–112 pt** icons (adjustable `85%–120%` in Settings) with crisp **224×224 Retina** `CGImage` thumbnails, FNV-1a cache keys, GPU layer rasterization during zoom, direct frame layout, lazy page building, and Apple continuous squircle folder icons.
  - Native **`NSGlassEffectView`** (`effectIsInteractive` on macOS 27) for the centered Search capsule and scrollable folder modals.
- **Real-Time macOS 15 Pinch & Spread Animation**:
  - Pinch in with 4 fingers to smoothly zoom and fade PinchPad in 1:1 from the exact center of the screen, or click the Dock / Menu Bar icon for a symmetric spring zoom.
  - Includes **Centroid Guard** (ignores 4-finger Space / Mission Control swipes), 2 ns fast-path exit for 1–3 finger touches, automatic Trackpad pause on system Sleep (0% Dark Wake), multi-trackpad device isolation, and atomic idle filtering (0% CPU & 0 idle wakeups/s when closed).
  - Choose in Settings whether to close by spreading 4 fingers or pinching 4 fingers again (to avoid triggering macOS's built-in Show Desktop gesture).
- **Full-Screen Space Native (`LSUIElement`)**:
  - Clicking the pinned Dock icon or Menu Bar icon opens PinchPad directly over the active Desktop **or Full-Screen app Space** without jumping back to Desktop.
  - Stays out of `⌘ + Tab` and auto-dismisses cleanly when switching apps or swiping Spaces.
- **Low Memory Footprint & Zero Idle CPU (~15 MB Startup / ~25–35 MB Idle After Use, `0.0%` CPU, `< 1 ms` Re-Open)**:
  - Uses a **60-second Warm Pool** + **On-Demand Neighbor Page Population** + `malloc_zone_pressure_relief`: keeps the overlay window warm for 60 seconds after closing for instant `< 1 ms` re-opens, then tears down the window surface and reclaims freed heap pages while keeping current-page Retina icons warm for 0 ms frame-0 display.
  - Zero-layout 120Hz 2-finger page swiping, pre-baked attributed text shadows, and zero-leak `Info.plist` scanning on a background queue (no permanent `CFBundle` cache retention).
- **Full Grid, Folder, Mouse & Keyboard Management**:
  - Configurable grid (default `7×5`) with smooth 2-finger horizontal swipe pagination, **Mouse Wheel Vertical Scroll** page-switching (works with standard mice & smooth-scroll tools, configurable in Settings), and **Remembers Your Last Page**.
  - Optional **Global Keyboard Shortcut** (off by default; record any custom combo or Function key like `F4` or `⌥+Space` in Settings — powered by Carbon HotKey with 0% CPU and no extra permissions).
  - Type-anywhere instant fuzzy search (searches apps both inside and outside folders) with configurable **Search `←` / `→` Arrow Keys** (navigate apps directly or move text cursor; `⌥+←/→` always edits text).
  - Anti-dodge drag & drop with ghost-icon overlap folder creation, reorder dwell, screen-edge page turning (including creating new pages), inline folder renaming, scrollable large folders, and dragging apps out of folders.
  - Arrow-key navigation that automatically clears the selection pill when you move the mouse.
  - Built-in **Sort & Organize** tools in Settings (`Name A → Z`, `Name Z → A`, `Apple Apps First`, `Recently Installed / Updated`, and `Auto-Organize into Folders`), plus manual **Check for Updates…** in the Menu Bar.
  - Discovers apps across `/Applications`, `/Applications/Utilities`, `/System/Applications`, `/System/Applications/Utilities` (grouped into `"Other"` on first launch), `~/Applications`, `~/Library/Containers/*/Applications`, and user-defined Additional App Folders.
- **Multi-Monitor Aware**: Automatically opens on the screen where your mouse cursor is located, with per-display wallpaper caching.

## Installation

### Homebrew (Apple Silicon)

```bash
brew tap SurakTH/pinchpad https://github.com/SurakTH/PinchPad
brew trust --cask SurakTH/pinchpad/pinchpad  # Required on Homebrew 7+
brew install --cask SurakTH/pinchpad/pinchpad
```

### Direct Download (`.dmg`)

Download `PinchPad-1.1.1-arm64.dmg` (and verify with `SHA256SUMS.txt`) from [GitHub Releases](https://github.com/SurakTH/PinchPad/releases/latest), then drag `PinchPad.app` to `/Applications`.

> **First-Launch Trust (Gatekeeper):** Because PinchPad is open-source and ad-hoc signed without a paid Apple Developer ID certificate, macOS may show a Gatekeeper notice on first launch. You can allow it natively in **System Settings → Privacy & Security → Open Anyway**, or build from source below.

## Requirements

- macOS 26.0 (Tahoe) or macOS 27.x (also compiles on macOS 14+ with `NSVisualEffectView` fallback)
- Xcode Command Line Tools (`swift` 5.10+)

## Build & Package from Source

```bash
git clone https://github.com/SurakTH/PinchPad.git
cd PinchPad
./scripts/build-app.sh
```

This builds `dist/PinchPad.app` (ad-hoc signed). Copy it to `/Applications/` to install:

```bash
cp -R dist/PinchPad.app /Applications/
open /Applications/PinchPad.app
```

To create a distributable `.dmg` installer:

```bash
./scripts/package-dmg.sh
```

## Privacy & Permissions

PinchPad runs **100% offline by default** with zero telemetry, analytics, or background network requests.

| Permission / System Item | Requested? | Why / Notes |
| :--- | :--- | :--- |
| **Input Monitoring** | Optional (for 4-finger pinch) | Needed only for reading trackpad multi-touch pinch/spread frames. Dock, Menu Bar, and Global Keyboard Shortcut triggers work without it. |
| **Login Item (`LaunchAgent`)** | Optional (toggleable) | Creates `~/Library/LaunchAgents/com.local.pinchpad.plist` when **Launch at Login** is enabled. |
| **Manual Update Check** | Opt-in only (Menu Bar click) | Clicking **Check for Updates…** queries GitHub Releases API once via an ephemeral session; PinchPad never checks automatically in the background. |
| **Screen Recording** | **Never** | Reads your wallpaper image file directly via `NSWorkspace.desktopImageURL` instead of capturing the screen. |
| **Camera / Mic / Full Disk Access / Accessibility** | **Never** | Not used anywhere in the codebase. |

### Trackpad Gesture Tips

macOS does not allow third-party apps to block its built-in **Show Desktop** or **Apps** trackpad gestures. Open **PinchPad Settings** → **Open Trackpad Settings…** → **More Gestures** to disable them if desired, or set **Close Gesture** in PinchPad Settings to **Pinch 4 fingers again to close**.

## License

MIT License — see [LICENSE](LICENSE).

## Disclaimer

PinchPad is an independent open-source project and is not affiliated with, endorsed by, or sponsored by Apple Inc.
