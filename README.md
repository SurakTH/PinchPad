# LaunchGrid

A classic Launchpad-style full-screen app launcher for **macOS 26 (Tahoe)** and **macOS 27**, built with **Pure AppKit**, native **Liquid Glass (`NSGlassEffectView`)**, blurred Desktop wallpaper backdrop, and an **ultra-lean Warm-Idle architecture** ideal for 8 GB RAM Macs.

## Features

- **Authentic Apple Launchpad Look & Feel**:
  - Softly blurred real Desktop wallpaper backdrop (`CoreImage` + dark adaptive scrim) with dark translucent glass controls.
  - Preserves the **macOS Dock** at the bottom on Desktop Spaces, and automatically shows a **Liquid Glass Mirror Dock** (pinned + running apps) when opened over a **Full-Screen app Space**.
  - Large **104–112 pt** icons (adjustable `85%–120%` in Settings) with crisp **256×256 Retina** disk-cached thumbnails, subtle understated centered Search bar, and clean floating page dots.
  - Uses Apple's native `NSGlassEffectView` (`effectIsInteractive` on macOS 27) and `NSGlassEffectContainerView` for folder tiles, modals, and Mirror Dock.
- **Real-Time macOS 15 Pinch & Spread Animation**: Pinch in with 4 fingers to smoothly zoom and fade LaunchGrid in 1:1 with your fingers; spread 4 fingers, press `Esc`, or click empty space to close.
- **Ultra-Low Memory Footprint (8 GB RAM Friendly)**: Keeps only lightweight app metadata in memory while idle (~19 MB). The overlay window, blurred wallpaper texture, GPU layers, and icon thumbnails are allocated on demand and freed immediately upon closing.
- **Dock & Menu Bar Integration**: Click the Dock icon to toggle LaunchGrid, or use the Menu Bar icon to inspect live `phys_footprint` memory usage, toggle Launch at Login, or open Settings.
- **Full Grid & Folder Management**:
  - Configurable grid (default `7×5`) with smooth 2-finger horizontal swipe pagination.
  - Type-anywhere instant fuzzy search (searches apps both inside and outside folders).
  - Drag & drop with live icon shifting, screen-edge page turning (including creating new pages), 0.32s hover dwell to create/add to folders, inline folder renaming, and dragging apps out of folders.
  - Built-in **Sort & Organize** tools in Settings (`Name A → Z`, `Name Z → A`, `Apple Apps First`, `Recently Installed / Updated`, and `Auto-Organize into Folders`).
  - Discovers apps across `/Applications`, `/System/Applications`, `/System/Applications/Utilities` (grouped into `"Other"` on first launch), `~/Applications`, `~/Library/Containers/*/Applications`, and user-defined Additional App Folders.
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

## Permissions & Avoiding Double-Trigger on 4-Finger Pinch

1. If macOS restricts multitouch event monitoring on first launch, open **System Settings → Privacy & Security**, grant access to **LaunchGrid** under **Input Monitoring** (and **Accessibility** if prompted), then relaunch `LaunchGrid.app`.
2. To prevent macOS's built-in `Apps.app` gesture from opening simultaneously with LaunchGrid, open **LaunchGrid Settings** from the Menu Bar and click **Open Trackpad Settings…** → **More Gestures**, then disable the Launchpad / Apps pinch gesture.

## License

MIT License — see [LICENSE](LICENSE).

## Disclaimer

LaunchGrid is an independent open-source project and is not affiliated with, endorsed by, or sponsored by Apple Inc.
