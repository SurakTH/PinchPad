<p align="center">
  <img src="Resources/PinchPad.svg" width="128" height="128" alt="PinchPad Logo" />
</p>

# PinchPad

A classic Launchpad-style full-screen app launcher for **macOS 26 (Tahoe)** and **macOS 27**, built with **Pure AppKit**, native **Liquid Glass (`NSGlassEffectView`)**, blurred Desktop wallpaper backdrop, and an **ultra-lean Warm-Idle architecture** ideal for 8 GB RAM Macs.

## Features

- **Authentic Apple Launchpad Look & Feel**:
  - Softly blurred real Desktop wallpaper backdrop (`CoreImage` + dark adaptive scrim) with dark translucent glass controls.
  - Adapts automatically to **all Dock sizes & positions** (Bottom, Left, Right, Auto-Hide) and **MacBook Notches**, while auto-hiding the top Menu Bar during overlay display.
  - Large **104–112 pt** icons (adjustable `85%–120%` in Settings) with crisp **256×256 Retina** disk-cached thumbnails, subtle centered Liquid Glass Search capsule, and clean floating page dots.
  - Uses Apple's native `NSGlassEffectView` (`effectIsInteractive` on macOS 27) for search and folder modals.
- **Real-Time macOS 15 Pinch & Spread Animation**: Pinch in with 4 fingers to smoothly zoom and fade PinchPad in 1:1 with your fingers. Choose in Settings whether to close by spreading 4 fingers or pinching 4 fingers again (to avoid triggering macOS's built-in Show Desktop gesture).
- **Remembers Your Last Page**: Automatically reopens to the exact page you were viewing before closing.
- **Ultra-Low Memory Footprint (8 GB RAM Friendly)**: Keeps only lightweight app metadata in memory while idle (~20 MB). The overlay window, GPU layers, and icon thumbnails are allocated on demand and freed immediately upon closing.
- **Dock & Menu Bar Integration**: Click the pinned Dock icon or Menu Bar icon to toggle PinchPad directly over the active Desktop or Full-Screen app Space, inspect live `phys_footprint` memory usage, toggle Launch at Login, or open Settings.
- **Full Grid & Folder Management**:
  - Configurable grid (default `7×5`) with smooth 2-finger horizontal swipe pagination.
  - Type-anywhere instant fuzzy search (searches apps both inside and outside folders).
  - Drag & drop with live icon shifting, screen-edge page turning (including creating new pages), center-zone folder creation, inline folder renaming, scrollable large folders, and dragging apps out of folders.
  - Built-in **Sort & Organize** tools in Settings (`Name A → Z`, `Name Z → A`, `Apple Apps First`, `Recently Installed / Updated`, and `Auto-Organize into Folders`).
  - Discovers apps across `/Applications`, `/System/Applications`, `/System/Applications/Utilities` (grouped into `"Other"` on first launch), `~/Applications`, `~/Library/Containers/*/Applications`, and user-defined Additional App Folders.
- **Multi-Monitor Aware**: Automatically opens on the screen where your mouse cursor is located, with per-display wallpaper caching.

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

PinchPad runs **100% offline** with zero telemetry, analytics, or network requests.

| Permission / System Item | Requested? | Why / Notes |
| :--- | :--- | :--- |
| **Input Monitoring** | Optional (for 4-finger pinch) | Needed only for reading trackpad multi-touch pinch/spread frames. Dock & Menu Bar triggers work without it. |
| **Login Item (`LaunchAgent`)** | Optional (toggleable) | Creates `~/Library/LaunchAgents/com.local.pinchpad.plist` when **Launch at Login** is enabled. |
| **Screen Recording** | **Never** | Reads your wallpaper image file directly via `NSWorkspace.desktopImageURL` instead of capturing the screen. |
| **Network / Camera / Mic / Full Disk Access** | **Never** | Not used anywhere in the codebase. |

### Trackpad Gesture Tips

macOS does not allow third-party apps to block its built-in **Show Desktop** or **Apps** trackpad gestures. Open **PinchPad Settings** → **Open Trackpad Settings…** → **More Gestures** to disable them if desired, or set **Close Gesture** in PinchPad Settings to **Pinch 4 fingers again to close**.

## License

MIT License — see [LICENSE](LICENSE).

## Disclaimer

PinchPad is an independent open-source project and is not affiliated with, endorsed by, or sponsored by Apple Inc.
