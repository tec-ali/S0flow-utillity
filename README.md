# S0flow-utillity
🛴 ScooterControl (SCOOTER_CTRL)
A SwiftUI and CoreBluetooth control app for iOS with a dark neon terminal aesthetic—built, packaged, and automatically versioned via GitHub Actions.

✨ Features
🎨 Neon Terminal UI & Custom App Icon: Dark theme with scanlines, glowing blue accents, a speedometer-style SpeedGauge, and an auto-generated 1024x1024 app icon (tools/make_icon.py).

📡 BLE Scanner & Connection Management: Scans for Bluetooth LE devices, displays RSSI signal strength (dBm), lets you toggle unnamed devices, and connects to your scooter.

🔧 Characteristic Selection: Automatically picks a writable characteristic (write / writeWithoutResponse), enables notify/indicate, and lets you switch manually if needed.

⚡ Live Speed Readout (km/h): Parses incoming D5 telemetry frames (CMD 1D, 2 bytes big-endian starting at byte index 5, divided by 10) as well as D7 frames in real time.

⚙️ Configurable Speed Source: Custom inputs for CMD, byte offset, byte count (1 or 2), and divisor, persisted via UserDefaults.

🎚️ Speed Limit Slider (8–30 km/h): Smooth swipe slider with haptic feedback (UISelectionFeedbackGenerator) that sends the calculated D7 07 A9 ... frame with checksum on release.

⏱️ 10-Second Idle Auto-Reset: Automatically resets the speed limit back to 22 km/h during an active ride after 10 seconds without movement.

🛡️ Cop Detection Ride & Background Mode: Pressing Start Cop Detection Ride activates movement tracking (BLE speed + GPS/location via CoreLocation) and background execution (bluetooth-central, location, and background task)—staying in standby until started.

🕹️ Ride & Device Controls: Quick buttons for Power mode (Eco, Normal, Sport, Mode 4–Mode -), Bluetooth on/off, and Lock/Unlock.

🧪 Custom Hex & Live Log: Sends custom hex payloads and logs TX, RX, and status events (with a Clear button).

🚀 Automated GitHub Actions Build & Release: Generates the Xcode project with xcodegen, bumps CFBundleShortVersionString and CFBundleVersion from github.run_number (1.0.<Run-Number>), builds an unsigned .ipa, and uploads it as both an artifact and a GitHub Release.
