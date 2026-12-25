# LaunchGrid

A classic Launchpad-style full-screen app launcher for **macOS 26 (Tahoe)** and **macOS 27**, built with **Pure AppKit**, native **Liquid Glass (`NSGlassEffectView`)**, and an **ultra-lean Warm-Idle architecture** (~15–25 MB idle memory footprint, ideal for 8 GB RAM Macs).

## Features

- **Native macOS 26/27 Liquid Glass UI**: Uses Apple's `NSGlassEffectView` (with interactive glass highlights on macOS 27), `NSGlassEffectContainerView`, `NSVisualEffectView` hardware backdrop blur, SF Symbols, San Francisco typography, and `CASpringAnimation` physics.
- **Ultra-Low Memory Footprint (8 GB RAM Friendly)**: Keeps only lightweight app metadata in memory while idle (~15–25 MB). The overlay window, GPU layers, and 128×128 disk-cached icon thumbnails are allocated on demand and deallocated immediately upon closing.
- **4-Finger Trackpad Pinch & Spread**: Pinch in with 4 fingers to open LaunchGrid; spread 4 fingers, press `Esc`, or click empty space to close.
- **Dock & Menu Bar Integration**: Click the Dock icon to toggle LaunchGrid, or use the Menu Bar icon to inspect live `phys_footprint` memory usage, toggle Launch at Login, or open Settings.
- **Full Grid & Folder Management**:
  - Configurable grid (default `7×5`) with smooth 2-finger horizontal swipe pagination and clickable page dots.
  - Type-anywhere instant fuzzy search (searches apps both inside and outside folders).
  - Drag & drop to reorder tiles, drag to screen edges to move across pages, drop an app onto another to create folders, rename folders inline, and drag apps out of folders.
  - Auto-groups `/System/Applications/Utilities` into an `"Other"` folder on first launch.
  - Optional support for **PlayCover** iOS apps with proper display name resolution.
- **Multi-Monitor Aware**: Automatically opens on the screen where your mouse cursor is located.

## Requirements

- macOS 26.0 (Tahoe) or macOS 27.x (also compiles on macOS 14+ with `NSVisualEffectView` fallback)
- Xcode Command Line Tools (`swift` 5.10+)

## Build & Package from Source

```bash
git clone https://github.com/SurakTH/LaunchGrid.git
cd LaunchGrid
./scripts/build-app.sh
```

This builds `dist/LaunchGrid.app` (ad-hoc signed). Copy it to `/Applications/` to install:

```bash
cp -R dist/LaunchGrid.app /Applications/
open /Applications/LaunchGrid.app
```

To create a distributable `.dmg` installer:

```bash
./scripts/package-dmg.sh
```

## Permissions for 4-Finger Trackpad Gesture

macOS restricts low-level multitouch event monitoring for third-party apps. If the 4-finger pinch gesture does not trigger on first launch:

1. Open **System Settings → Privacy & Security**.
2. Grant access to **LaunchGrid** under **Input Monitoring** (and **Accessibility** / **System & App Protection Override** on macOS 27.3+ if prompted).
3. Relaunch `LaunchGrid.app`.

Even without gesture permissions, clicking the **Dock icon** or **Menu Bar** works immediately.

## License

MIT License — see [LICENSE](LICENSE).

## Disclaimer

LaunchGrid is an independent open-source project and is not affiliated with, endorsed by, or sponsored by Apple Inc.
