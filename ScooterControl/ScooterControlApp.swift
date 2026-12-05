import SwiftUI
import CoreBluetooth
import CoreLocation
import UIKit
import Combine

// MARK: - Theme (taken from style.css)

enum Theme {
    static let primary = Color(red: 0, green: 136.0 / 255.0, blue: 1)
    static let glow = Color(red: 0, green: 136.0 / 255.0, blue: 1).opacity(0.35)
    static let glowStrong = Color(red: 0, green: 136.0 / 255.0, blue: 1).opacity(0.75)
    static let text = Color(red: 176.0 / 255.0, green: 212.0 / 255.0, blue: 1)
    static let bg = Color(red: 3.0 / 255.0, green: 6.0 / 255.0, blue: 12.0 / 255.0)
    static let card = Color(red: 5.0 / 255.0, green: 11.0 / 255.0, blue: 20.0 / 255.0)
}

func mono(_ size: CGFloat, bold: Bool = false) -> Font {
    Font.custom(bold ? "CourierNewPS-BoldMT" : "CourierNewPSMT", size: size)
}

struct TerminalBackground: View {
    var body: some View {
        ZStack {
            Theme.bg
            RadialGradient(gradient: Gradient(colors: [Theme.glow, Color.clear]),
                           center: .top, startRadius: 0, endRadius: 420)
            Canvas { ctx, size in
                var y: CGFloat = 0
                while y < size.height {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                             with: .color(Color.white.opacity(0.015)))
                    y += 4
                }
            }
        }
        .ignoresSafeArea()
    }
}

extension View {
    func card() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
            .cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.glow, lineWidth: 1))
            .shadow(color: Theme.glow, radius: 10)
    }

    func neonField() -> some View {
        self
            .font(mono(13))
            .foregroundColor(Theme.text)
            .padding(10)
            .background(Theme.bg)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.glow, lineWidth: 1))
    }
}

struct NeonButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(mono(13, bold: true))
            .foregroundColor(configuration.isPressed ? Color.black : Theme.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(configuration.isPressed ? Theme.primary : Theme.card)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Theme.primary, lineWidth: 1))
            .shadow(color: configuration.isPressed ? Theme.primary : Theme.glow,
                    radius: configuration.isPressed ? 14 : 6)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("> " + text.uppercased())
                .font(mono(15, bold: true))
                .foregroundColor(Theme.primary)
                .shadow(color: Theme.glowStrong, radius: 6)
            Rectangle().fill(Theme.glow).frame(height: 1)
        }
    }
}

// MARK: - Commands

struct Cmd: Identifiable {
    let id = UUID()
    let name: String
    let hex: String
}

enum Commands {
    static let bluetooth: [Cmd] = [
        Cmd(name: "Bluetooth on", hex: "D706A60001AD"),
        Cmd(name: "Bluetooth off", hex: "D706A60002AE")
    ]

    static let modes: [Cmd] = [
        Cmd(name: "Eco", hex: "D706A30000A9"),
        Cmd(name: "Normal", hex: "D706A30001AA"),
        Cmd(name: "Sport", hex: "D706A30002AB"),
        Cmd(name: "Mode 4", hex: "D706A30003AC"),
        Cmd(name: "Mode 5", hex: "D706A30004AD"),
        Cmd(name: "Mode 6", hex: "D706A30005AE"),
        Cmd(name: "Mode 7", hex: "D706A30006AF"),
        Cmd(name: "Mode 8", hex: "D706A30007B0"),
        Cmd(name: "Mode 9", hex: "D706A30008B1"),
        Cmd(name: "Mode -", hex: "D706A30009B2")
    ]

    static let lock: [Cmd] = [
        Cmd(name: "Lock", hex: "D707A0000101A9"),
        Cmd(name: "Unlock", hex: "D707A0000301AB")
    ]
}

// Speed limit frame: D7 07 A9 00 <hi> <lo> <checksum>, value = km/h * 10,
// checksum = (07 + A9 + 00 + hi + lo) & FF.
func speedLimitHex(_ kmh: Int) -> String {
    let v = kmh * 10
    let hi = (v >> 8) & 0xFF
    let lo = v & 0xFF
    let sum = (0x07 + 0xA9 + hi + lo) & 0xFF
    return String(format: "D707A900%02X%02X%02X", hi, lo, sum)
}

func hexToData(_ hex: String) -> Data? {
    let clean = hex.filter { $0.isHexDigit }
    guard !clean.isEmpty, clean.count % 2 == 0 else { return nil }
    var data = Data()
    var index = clean.startIndex
    while index < clean.endIndex {
        let next = clean.index(index, offsetBy: 2)
        guard let byte = UInt8(String(clean[index..<next]), radix: 16) else { return nil }
        data.append(byte)
        index = next
    }
    return data
}

func dataToHex(_ data: Data) -> String {
    data.map { String(format: "%02X", $0) }.joined()
}

func spaced(_ hex: String) -> String {
    var out = ""
    var count = 0
    for ch in hex {
        if count > 0 && count % 2 == 0 { out.append(" ") }
        out.append(ch)
        count += 1
    }
    return out
}

// MARK: - Bluetooth & Location Ride Controller

struct FrameInfo {
    var hex: String
    var count: Int
    var valid: Bool
}

final class BLEManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate, CLLocationManagerDelegate {
    @Published var devices: [CBPeripheral] = []
    @Published var names: [UUID: String] = [:]
    @Published var rssis: [UUID: Int] = [:]
    @Published var isScanning = false
    @Published var connected: CBPeripheral?
    @Published var characteristics: [CBCharacteristic] = []
    @Published var selected: CBCharacteristic?
    @Published var log: [String] = []
    @Published var stateText = "Bluetooth starting..."

    // Live data & Cop Detection Ride state
    @Published var frames: [UInt8: FrameInfo] = [:]
    @Published var speedKmh: Double?
    @Published var rideActive = false
    @Published var isMoving = false
    @Published var locationStatusText = "Standby (drücke Start Cop Detection Ride)"
    @Published var lastLocationText = "Kein Standort aktiv"

    // Auto-reset speed limit to 22 km/h after 10s without movement during active ride
    private let idleResetLimit = 22
    private let idleTimeout: TimeInterval = 10
    private var idleSince: Date?
    private var lastAppliedLimit: Int?
    private var idleTimer: Timer?
    private var lastMovementAt: Date?
    private var previousLocation: CLLocation?

    // Where the speed sits in the scooter's D5 status frame:
    // D5 15 1D 0A 45 <speedHi> <speedLo> ... -> offset 5, 2 bytes, divisor 10
    @Published var speedCmd: String = UserDefaults.standard.string(forKey: "speedCmd_v2") ?? "1D" {
        didSet { UserDefaults.standard.set(speedCmd, forKey: "speedCmd_v2") }
    }
    @Published var speedOffset: String = UserDefaults.standard.string(forKey: "speedOffset_v2") ?? "5" {
        didSet { UserDefaults.standard.set(speedOffset, forKey: "speedOffset_v2") }
    }
    @Published var speedBytes: String = UserDefaults.standard.string(forKey: "speedBytes_v2") ?? "2" {
        didSet { UserDefaults.standard.set(speedBytes, forKey: "speedBytes_v2") }
    }
    @Published var speedDiv: String = UserDefaults.standard.string(forKey: "speedDiv_v2") ?? "10" {
        didSet { UserDefaults.standard.set(speedDiv, forKey: "speedDiv_v2") }
    }

    private var central: CBCentralManager!
    private var locationManager: CLLocationManager!
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private var wantConnected = false
    private var rxBuffer: [UInt8] = []

    var isReady: Bool { connected != nil && selected != nil }

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
        locationManager = CLLocationManager()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.pausesLocationUpdatesAutomatically = false
        startIdleWatchdog()
    }

    func requestLocationPermissions() {
        locationManager.requestWhenInUseAuthorization()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.locationManager.requestAlwaysAuthorization()
        }
    }

    func startCopDetectionRide() {
        rideActive = true
        idleSince = Date()
        previousLocation = nil
        locationStatusText = "Aktiv (Vordergrund & Hintergrund)"
        addLog("Cop Detection Ride gestartet -> Hintergrund-Tracking aktiv")

        beginBackgroundKeepAlive()
        requestLocationPermissions()
        if CLLocationManager.locationServicesEnabled() {
            locationManager.allowsBackgroundLocationUpdates = true
            locationManager.pausesLocationUpdatesAutomatically = false
            locationManager.startUpdatingLocation()
        }
        evaluateMovement()
    }

    func stopCopDetectionRide() {
        rideActive = false
        isMoving = false
        idleSince = nil
        previousLocation = nil
        locationStatusText = "Gestoppt (Standby)"
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        endBackgroundKeepAlive()
        addLog("Cop Detection Ride gestoppt -> Hintergrund-Tracking aus")
    }

    private func beginBackgroundKeepAlive() {
        guard bgTask == .invalid else { return }
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "ScooterCopDetection") { [weak self] in
            self?.endBackgroundKeepAlive()
        }
    }

    private func endBackgroundKeepAlive() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    private func startIdleWatchdog() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.checkIdleReset()
        }
    }

    private func markMovingNow() {
        lastMovementAt = Date()
        isMoving = true
        idleSince = nil
    }

    private func evaluateMovement() {
        guard rideActive else {
            isMoving = false
            idleSince = nil
            return
        }
        let bleSpeed = speedKmh ?? 0.0
        let gpsMoving: Bool
        if let lastMove = lastMovementAt {
            gpsMoving = Date().timeIntervalSince(lastMove) < 2.0
        } else {
            gpsMoving = false
        }

        let movingNow = bleSpeed >= 0.5 || gpsMoving
        if movingNow {
            isMoving = true
            idleSince = nil
        } else {
            isMoving = false
            if idleSince == nil {
                idleSince = Date()
            }
        }
    }

    private func checkIdleReset() {
        guard rideActive else {
            isMoving = false
            idleSince = nil
            return
        }
        evaluateMovement()
        guard isReady, let since = idleSince else { return }
        if Date().timeIntervalSince(since) >= idleTimeout {
            if lastAppliedLimit != idleResetLimit {
                send(speedLimitHex(idleResetLimit), label: "auto-reset \(idleResetLimit) km/h")
                lastAppliedLimit = idleResetLimit
                NotificationCenter.default.post(name: .init("AutoResetLimit"), object: idleResetLimit)
            }
            idleSince = Date()
        }
    }

    func noteManualLimit(_ kmh: Int) {
        lastAppliedLimit = kmh
        if !isMoving {
            idleSince = Date()
        }
    }

    private func addLog(_ text: String) {
        log.insert(text, at: 0)
        if log.count > 200 { log.removeLast() }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways:
            locationStatusText = rideActive ? "Aktiv (Always / Hintergrund)" : "Bereit (Always)"
            if rideActive {
                manager.allowsBackgroundLocationUpdates = true
                manager.startUpdatingLocation()
            }
        case .authorizedWhenInUse:
            locationStatusText = rideActive ? "Aktiv (Nur WhenInUse -> Always prüfen)" : "Bereit (WhenInUse)"
            if rideActive {
                manager.startUpdatingLocation()
            }
        case .denied, .restricted:
            locationStatusText = "Standort verweigert"
        default:
            locationStatusText = rideActive ? "Warte auf Standortfreigabe..." : "Standby"
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard rideActive, let loc = locations.last else { return }
        lastLocationText = String(format: "%.5f, %.5f", loc.coordinate.latitude, loc.coordinate.longitude)

        var movedByGps = false
        if loc.speed > 0.4 { // > ~1.4 km/h
            movedByGps = true
        }
        if let prev = previousLocation {
            let dist = loc.distance(from: prev)
            let dt = max(loc.timestamp.timeIntervalSince(prev.timestamp), 0.1)
            if dist / dt > 0.4 || dist > 1.5 {
                movedByGps = true
            }
        }
        previousLocation = loc

        if movedByGps {
            markMovingNow()
        }
        evaluateMovement()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        addLog("Location error: \(error.localizedDescription)")
    }

    // MARK: - Scanning and connecting

    func startScan() {
        guard central.state == .poweredOn else { return }
        devices.removeAll()
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        isScanning = true
    }

    func stopScan() {
        central.stopScan()
        isScanning = false
    }

    func connect(_ peripheral: CBPeripheral) {
        stopScan()
        wantConnected = true
        characteristics = []
        selected = nil
        frames = [:]
        speedKmh = nil
        idleSince = rideActive ? Date() : nil
        lastAppliedLimit = nil
        rxBuffer = []
        peripheral.delegate = self
        central.connect(peripheral)
        addLog("Connecting to \(names[peripheral.identifier] ?? "device")...")
    }

    func disconnect() {
        wantConnected = false
        idleSince = nil
        if let p = connected {
            central.cancelPeripheralConnection(p)
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: stateText = "Bluetooth ready"
        case .poweredOff: stateText = "Bluetooth is off"
        case .unauthorized: stateText = "Bluetooth permission denied"
        case .unsupported: stateText = "Bluetooth not supported"
        default: stateText = "Bluetooth not available"
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        if !devices.contains(where: { $0.identifier == peripheral.identifier }) {
            devices.append(peripheral)
        }
        if let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) {
            names[peripheral.identifier] = name
        }
        rssis[peripheral.identifier] = RSSI.intValue
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connected = peripheral
        addLog("Connected")
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        addLog("Connection failed: \(error?.localizedDescription ?? "unknown")")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        addLog("Disconnected")
        connected = nil
        characteristics = []
        selected = nil
        speedKmh = nil
        if wantConnected {
            central.connect(peripheral)
        }
    }

    // MARK: Services and characteristics

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            if !characteristics.contains(where: { $0 == c }) {
                characteristics.append(c)
            }
            if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: c)
            }
            if selected == nil && (c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse)) {
                selected = c
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let value = characteristic.value {
            handleIncoming(value)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error = error {
            addLog("Write error: \(error.localizedDescription)")
        }
    }

    // MARK: Receiving

    private func handleIncoming(_ data: Data) {
        addLog("RX " + dataToHex(data))
        rxBuffer.append(contentsOf: data)
        if rxBuffer.count > 1024 { rxBuffer.removeAll() }

        while rxBuffer.count >= 2 {
            guard let start = rxBuffer.firstIndex(where: { $0 == 0xD5 || $0 == 0xD7 }) else {
                rxBuffer.removeAll()
                return
            }
            if start > 0 { rxBuffer.removeFirst(start) }
            if rxBuffer.count < 2 { return }

            let header = rxBuffer[0]
            let len = header == 0xD5 ? 21 : Int(rxBuffer[1])
            if len < 4 || len > 64 {
                rxBuffer.removeFirst()
                continue
            }
            if rxBuffer.count < len { return }
            let frame = Array(rxBuffer[0..<len])
            rxBuffer.removeFirst(len)
            handleFrame(frame)
        }
    }

    private func handleFrame(_ frame: [UInt8]) {
        guard frame.count >= 7 else { return }
        let cmd = frame[2]
        let count = (frames[cmd]?.count ?? 0) + 1
        frames[cmd] = FrameInfo(hex: dataToHex(Data(frame)), count: count, valid: true)
        applySpeed(cmd: cmd, frame: frame)
    }

    private func applySpeed(cmd: UInt8, frame: [UInt8]) {
        let off = Int(speedOffset.trimmingCharacters(in: .whitespaces)) ?? 5
        let n = Int(speedBytes.trimmingCharacters(in: .whitespaces)) ?? 2
        let div = Double(speedDiv.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) ?? 10.0
        guard (n == 1 || n == 2), div != 0, off >= 0, frame.count >= off + n else { return }

        let trimmedCmd = speedCmd.trimmingCharacters(in: .whitespaces)
        if !trimmedCmd.isEmpty, let wantCmd = UInt8(trimmedCmd, radix: 16), wantCmd != cmd, frame[0] != 0xD5 {
            return
        }

        var raw = 0
        for i in 0..<n {
            raw = (raw << 8) | Int(frame[off + i])
        }
        let calculated = Double(raw) / div
        speedKmh = calculated
        if calculated >= 0.5 && rideActive {
            markMovingNow()
        }
        evaluateMovement()
    }

    // MARK: Sending

    func send(_ hex: String, label: String? = nil) {
        guard let peripheral = connected, let characteristic = selected else {
            addLog("Not connected or no characteristic selected")
            return
        }
        guard let data = hexToData(hex) else {
            addLog("Invalid hex: \(hex)")
            return
        }
        let type: CBCharacteristicWriteType = characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(data, for: characteristic, type: type)
        addLog("TX \(dataToHex(data))" + (label != nil ? " (\(label!))" : ""))
    }

    func propertiesText(_ c: CBCharacteristic) -> String {
        var parts: [String] = []
        if c.properties.contains(.write) { parts.append("write") }
        if c.properties.contains(.writeWithoutResponse) { parts.append("write-no-resp") }
        if c.properties.contains(.notify) { parts.append("notify") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Speed gauge and slider

struct SpeedGauge: View {
    let speed: Double?

    var body: some View {
        let fraction = CGFloat(min(max((speed ?? 0) / 35.0, 0), 1))
        ZStack {
            Circle()
                .trim(from: 0.1, to: 0.9)
                .stroke(Theme.glow, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(90))
            Circle()
                .trim(from: 0.1, to: 0.1 + 0.8 * fraction)
                .stroke(Theme.primary, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(90))
                .shadow(color: Theme.glowStrong, radius: 8)
            VStack(spacing: 2) {
                Text(speed.map { String(format: "%.1f", $0) } ?? "--")
                    .font(mono(52, bold: true))
                    .foregroundColor(Theme.primary)
                    .shadow(color: Theme.glowStrong, radius: 8)
                Text("km/h")
                    .font(mono(14))
                    .foregroundColor(Theme.text)
            }
        }
        .frame(width: 220, height: 220)
        .animation(.easeOut(duration: 0.25), value: speed)
    }
}

struct SpeedSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let enabled: Bool
    let onCommit: (Int) -> Void

    private let haptic = UISelectionFeedbackGenerator()

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let fraction = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            ZStack(alignment: .leading) {
                Theme.bg
                LinearGradient(colors: [Theme.primary.opacity(0.5), Theme.primary],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: max(56, w * fraction))
                HStack {
                    Image(systemName: "speedometer")
                    Spacer()
                    Text("\(Int(value)) km/h")
                        .font(mono(20, bold: true))
                }
                .foregroundColor(Color.white)
                .padding(.horizontal, 18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Theme.primary, lineWidth: 1))
            .shadow(color: Theme.glow, radius: 8)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in update(x: g.location.x, width: w) }
                    .onEnded { g in
                        update(x: g.location.x, width: w)
                        onCommit(Int(value.rounded()))
                    }
            )
        }
        .frame(height: 64)
        .opacity(enabled ? 1 : 0.4)
        .allowsHitTesting(enabled)
    }

    private func update(x: CGFloat, width: CGFloat) {
        let f = min(max(x / width, 0), 1)
        let raw = range.lowerBound + Double(f) * (range.upperBound - range.lowerBound)
        let stepped = raw.rounded()
        if stepped != value {
            value = stepped
            haptic.selectionChanged()
        }
    }
}

// MARK: - Main view

struct ScooterView: View {
    @StateObject private var ble = BLEManager()
    @State private var customHex = ""
    @State private var showUnnamed = false
    @State private var limit: Double = 22
    @State private var lastSent: Int?
    @State private var blink = true

    private let columns = [GridItem(.adaptive(minimum: 95), spacing: 8)]
    private let cursorTimer = Timer.publish(every: 0.85, on: .main, in: .common).autoconnect()

    private var visibleDevices: [CBPeripheral] {
        ble.devices
            .filter { showUnnamed || ble.names[$0.identifier] != nil }
            .sorted { (ble.rssis[$0.identifier] ?? -200) > (ble.rssis[$1.identifier] ?? -200) }
    }

    private func commandSection(_ title: String, _ items: [Cmd]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(items) { item in
                    Button(item.name) {
                        ble.send(item.hex, label: item.name)
                    }
                    .buttonStyle(NeonButtonStyle())
                }
            }
            .disabled(!ble.isReady)
            .opacity(ble.isReady ? 1 : 0.4)
        }
        .card()
    }

    var body: some View {
        ZStack {
            TerminalBackground()
            ScrollView {
                VStack(spacing: 18) {
                    header
                    copDetectionCard
                    connectionCard
                    if ble.connected != nil {
                        characteristicCard
                    }
                    liveCard
                    limitCard
                    commandSection("Power mode", Commands.modes)
                    commandSection("Bluetooth", Commands.bluetooth)
                    commandSection("Lock", Commands.lock)
                    customCard
                    logCard
                }
                .padding()
            }
        }
        .preferredColorScheme(.dark)
        .onReceive(cursorTimer) { _ in blink.toggle() }
        .onReceive(NotificationCenter.default.publisher(for: .init("AutoResetLimit"))) { note in
            if let v = note.object as? Int {
                limit = Double(v)
                lastSent = v
            }
        }
    }

    private var header: some View {
        HStack(spacing: 2) {
            Text("> SCOOTER_CTRL")
                .font(mono(20, bold: true))
                .foregroundColor(Theme.primary)
                .shadow(color: Theme.glowStrong, radius: 8)
            Text("█")
                .font(mono(20, bold: true))
                .foregroundColor(Theme.primary)
                .opacity(blink ? 1 : 0)
            Spacer()
        }
        .padding(.top, 6)
    }

    private var copDetectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Cop Detection Ride")
            Text(ble.rideActive
                 ? (ble.isMoving ? "Status: BEWEGUNG ERKANNT (Hintergrund aktiv)" : "Status: STILLSTAND (10s Reset auf 22 km/h läuft)")
                 : "Status: INAKTIV – erst starten, um Bewegung & Hintergrund zu aktivieren")
                .font(mono(12, bold: true))
                .foregroundColor(ble.rideActive ? Theme.primary : Theme.text)

            Text("Standort: \(ble.locationStatusText) · \(ble.lastLocationText)")
                .font(mono(11))
                .foregroundColor(Theme.text.opacity(0.8))

            Button(ble.rideActive ? "Stop Cop Detection Ride" : "Start Cop Detection Ride") {
                if ble.rideActive {
                    ble.stopCopDetectionRide()
                } else {
                    ble.startCopDetectionRide()
                }
            }
            .buttonStyle(NeonButtonStyle())
        }
        .card()
    }

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Connection")
            Text(ble.stateText)
                .font(mono(12))
                .foregroundColor(Theme.text)

            if let p = ble.connected {
                Text("Connected: \(ble.names[p.identifier] ?? p.name ?? "Device")")
                    .font(mono(13))
                    .foregroundColor(Theme.text)
                Button("Disconnect") { ble.disconnect() }
                    .buttonStyle(NeonButtonStyle())
            } else {
                Button(ble.isScanning ? "Stop scanning" : "Scan for devices") {
                    if ble.isScanning { ble.stopScan() } else { ble.startScan() }
                }
                .buttonStyle(NeonButtonStyle())

                Toggle("Show unnamed devices", isOn: $showUnnamed)
                    .font(mono(12))
                    .foregroundColor(Theme.text)
                    .tint(Theme.primary)

                ForEach(visibleDevices, id: \.identifier) { p in
                    Button {
                        ble.connect(p)
                    } label: {
                        HStack {
                            Text(ble.names[p.identifier] ?? "Unknown device")
                                .font(mono(13, bold: true))
                                .foregroundColor(Theme.primary)
                            Spacer()
                            Text("\(ble.rssis[p.identifier] ?? 0) dBm")
                                .font(mono(11))
                                .foregroundColor(Theme.text)
                        }
                    }
                    Divider().background(Theme.glow)
                }
            }
        }
        .card()
    }

    private var characteristicCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Write characteristic")
            Menu {
                ForEach(ble.characteristics.filter {
                    $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse)
                }, id: \.self) { c in
                    Button("\(c.uuid.uuidString) (\(ble.propertiesText(c)))") {
                        ble.selected = c
                    }
                }
            } label: {
                Text(ble.selected?.uuid.uuidString ?? "Select characteristic")
                    .font(mono(11))
                    .foregroundColor(Theme.primary)
            }
            Text("Picked automatically. Change it only if the scooter does not react.")
                .font(mono(11))
                .foregroundColor(Theme.text.opacity(0.7))
        }
        .card()
    }

    private var liveCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Live data")
            HStack {
                Spacer()
                SpeedGauge(speed: ble.speedKmh)
                Spacer()
            }

            if ble.frames.isEmpty {
                Text("No status frames received yet. Ride or spin the wheel.")
                    .font(mono(11))
                    .foregroundColor(Theme.text.opacity(0.7))
            } else {
                Text("Received frames (latest per command)")
                    .font(mono(11, bold: true))
                    .foregroundColor(Theme.primary)
                ForEach(ble.frames.keys.sorted(), id: \.self) { cmd in
                    if let f = ble.frames[cmd] {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(format: "CMD %02X  x%d  ", cmd, f.count) + (f.valid ? "ok" : "checksum?"))
                                .font(mono(11, bold: true))
                                .foregroundColor(Theme.text)
                            Text(spaced(f.hex))
                                .font(mono(11))
                                .foregroundColor(Theme.text.opacity(0.75))
                        }
                    }
                }
            }

            DisclosureGroup("Speed source") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tell the app where the speed is: which CMD, at which byte, 1 or 2 bytes, and the divisor.")
                        .font(mono(11))
                        .foregroundColor(Theme.text.opacity(0.7))
                    TextField("CMD (hex, e.g. 1D)", text: $ble.speedCmd)
                        .neonField()
                        .autocapitalization(.allCharacters)
                        .disableAutocorrection(true)
                    HStack(spacing: 8) {
                        TextField("Byte", text: $ble.speedOffset).neonField().keyboardType(.numberPad)
                        TextField("Bytes", text: $ble.speedBytes).neonField().keyboardType(.numberPad)
                        TextField("Divisor", text: $ble.speedDiv).neonField().keyboardType(.decimalPad)
                    }
                }
                .padding(.top, 6)
            }
            .font(mono(13, bold: true))
            .foregroundColor(Theme.primary)
        }
        .card()
    }

    private var limitCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Speed limit")
            SpeedSlider(value: $limit, range: 8...30, enabled: ble.isReady) { kmh in
                ble.send(speedLimitHex(kmh), label: "limit \(kmh) km/h")
                ble.noteManualLimit(kmh)
                lastSent = kmh
            }
            Text(lastSent != nil
                 ? "Sent: \(lastSent!) km/h"
                 : "Swipe to set 8 to 30 km/h. Sent when you let go.")
                .font(mono(11))
                .foregroundColor(Theme.text.opacity(0.8))
        }
        .card()
    }

    private var customCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Custom hex")
            TextField("e.g. D706A30001AA", text: $customHex)
                .neonField()
                .autocapitalization(.allCharacters)
                .disableAutocorrection(true)
            Button("Send") { ble.send(customHex) }
                .buttonStyle(NeonButtonStyle())
                .disabled(!ble.isReady)
                .opacity(ble.isReady ? 1 : 0.4)
        }
        .card()
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionTitle("Log")
                Button("Clear") { ble.log.removeAll() }
                    .font(mono(12, bold: true))
                    .foregroundColor(Theme.primary)
            }
            ForEach(Array(ble.log.prefix(40).enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(mono(11))
                    .foregroundColor(Theme.text.opacity(0.8))
            }
        }
        .card()
    }
}

@main
struct ScooterControlApp: App {
    var body: some Scene {
        WindowGroup {
            ScooterView()
        }
    }
}
