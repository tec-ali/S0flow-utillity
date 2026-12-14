# S0flow-utillity
⚡ ScooterControl is a native iOS app (Swift) for connecting to, monitoring, and controlling e-scooters via Bluetooth Low Energy. It provides live telemetry, speed-limit controls, automated stop-detection via Cop Mode, customizable appearance themes, and bilingual support.

✨ Features
🏠 Dashboard: Live overview of your scooter's status, speed, and key controls.

🔵 Bluetooth LE Connection: Scan for nearby devices, connect quickly, and manage Bluetooth permissions cleanly.

🛴 E-Scooter Models: All SoFlow models (SO1, SO1 Pro, SO2, SO2 Air, SO2 Zero, SO3, SO3 Pro, SO4, SO4 Pro, SO4 Pro Gen 2, SO6, SO ONE, SO ONE+) plus "Other e-scooter", each with its own km/h range.

💾 Remembered Scooters: After connecting you pick your model once. The app remembers that Bluetooth device and shows the model name in the search list next time, with a "My e-scooters" list for one-tap connect.

🔢 km/h Codes: Ready-made speed-limit frames (with checksum) for every km/h of each model — tap to copy, or send to the connected scooter.

🔋 Battery & Power: Live voltage (V), current (A) and power (W = V × A), configurable data source, plus demo data for testing without a scooter.

🚨 Cop Mode: Automatically resets the speed limit when you come to a stop — optionally even in the background.
📍 Parking: Mark a place on the map (or search it); the scooter locks automatically after a set time there and unlocks again after a set time once it is found.

🎛️ Ride Modes & Scooter Controls: Switch modes, adjust speed limits, and control core scooter settings.

🧭 Speed Source: Choose and configure the speed source (such as scooter telemetry or GPS/motion data).

📡 Live Frames & Hex Commands: Inspect incoming BLE frames and send raw hex commands directly.

📋 Log: Track connection events, status changes, and sent commands for debugging.

🎨 Design & Themes: Customize accent colors and switch between light and dark appearance.

🌍 Bilingual (EN / DE): Toggle between English and German.

🚀 Onboarding & Credits: Guided first-run setup, website link (tecali.de), and credits by tec-Ali.

💡 Short Description
⚡ Native iOS Swift app to connect, monitor, and control e-scooters via Bluetooth LE with Cop Mode, live frames, hex commands, themes, and EN/DE support.
