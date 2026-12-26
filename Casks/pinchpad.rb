cask "pinchpad" do
  version "1.0.1"
  sha256 "d506008942fe4d4f58087e06c4b498be9094432c22174e4ec8fc6f6b4998fca6"

  url "https://github.com/SurakTH/PinchPad/releases/download/v#{version}/PinchPad-#{version}-arm64.dmg"
  name "PinchPad"
  desc "Classic Launchpad-style full-screen app launcher for macOS 26/27"
  homepage "https://github.com/SurakTH/PinchPad"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "PinchPad.app"

  uninstall quit:      "com.local.pinchpad",
            launchctl: "com.local.pinchpad"

  zap trash: [
    "~/Library/Application Support/PinchPad",
    "~/Library/Caches/com.local.pinchpad",
    "~/Library/LaunchAgents/com.local.pinchpad.plist",
  ]

  caveats <<~EOS
    PinchPad is open-source and ad-hoc signed (not notarized with an Apple Developer ID).
    If macOS shows a Gatekeeper notice on first launch, you can allow it in:
      System Settings -> Privacy & Security -> Open Anyway

    To enable the 4-finger trackpad pinch gesture, grant Input Monitoring permission in:
      System Settings -> Privacy & Security -> Input Monitoring
  EOS
end
