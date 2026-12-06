import CoreBluetooth
import CoreLocation
import Foundation

enum AppLang: String { case en, de }
enum LinkState { case offline, scanning, connecting, connected }
enum LocState { case standby, active, noPermission }
enum Notice { case btOff, noPermission, connectFailed, linkLost, noCharacteristic }

struct FoundDevice: Identifiable, Equatable {
    let id: UUID
    let name: String?
    let rssi: Int
}

struct CharChoice: Identifiable, Equatable {
    let key: String
    let label: String
    var id: String { key }
}

/// Gesamter App-Zustand: Bluetooth-LE, Befehle, Live-Daten und die automatische Tempo-Begrenzung.
final class ScooterController: NSObject, ObservableObject {
    private let defaults = UserDefaults.standard

    @Published private(set) var lang: AppLang
    @Published private(set) var link: LinkState = .offline
    @Published var notice: Notice? = nil
    @Published private(set) var noticeCode = 0
    @Published private(set) var reconnectAttempt = 0
    @Published private(set) var deviceName: String? = nil
    @Published private(set) var devices: [FoundDevice] = []
    @Published private(set) var charChoices: [CharChoice] = []
    @Published private(set) var selectedCharKey: String? = nil
    @Published private(set) var ready = false
    @Published private(set) var speedKmh: Double? = nil
    @Published private(set) var gpsKmh: Double? = nil
    @Published private(set) var frames: [Int: FrameInfo] = [:]
    @Published private(set) var logLines: [String] = []
    @Published var speedCmd: String
    @Published var speedOffset: String
    @Published var speedBytes: String
    @Published var speedDiv: String
    @Published private(set) var limitValue: Int
    @Published private(set) var lastSentLimit: Int? = nil
    @Published private(set) var sentTick = 0
    @Published private(set) var lastMode: String? = nil
    @Published private(set) var idleTimeoutSec: Int
    @Published private(set) var autoResetKmh: Int
    @Published private(set) var rideActive = false
    @Published private(set) var isMoving = false
    @Published private(set) var idleSeconds = 0
    @Published private(set) var locState: LocState = .standby
    @Published private(set) var lastLocation = "-"

    private var central: CBCentralManager?
    private var pendingScan = false
    private var known: [UUID: CBPeripheral] = [:]
    private var found: [UUID: FoundDevice] = [:]
    private var current: CBPeripheral?
    private var lastDeviceId: UUID?
    private var userDisconnect = false
    private var writable: [CBCharacteristic] = []
    private var selectedChar: CBCharacteristic?
    private var pendingServices = 0
    private var writeQueue: [Data] = []
    private var writeBusy = false
    private let parser = FrameParser()
    private var framesBuf: [Int: FrameInfo] = [:]
    private var logBuf: [String] = []
    private var publishPending = false
    private let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private let location = CLLocationManager()
    private var anchor: CLLocation?
    private var lastMovement: Date?
    private var idleSince: Date?
    private var lastAppliedLimit: Int?
    private var rideTimer: Timer?
    private var scanTimer: Timer?
    private var connectTimer: Timer?
    private var writeTimer: Timer?
    private var reconnectWork: DispatchWorkItem?

    private static let skipServices: Set<CBUUID> = [CBUUID(string: "1800"), CBUUID(string: "1801")]

    override init() {
        let d = UserDefaults.standard
        let saved = AppLang(rawValue: d.string(forKey: "lang") ?? "")
        let sys: AppLang = (Locale.preferredLanguages.first ?? "").hasPrefix("de") ? .de : .en
        _lang = Published(initialValue: saved ?? sys)
        _speedCmd = Published(initialValue: d.string(forKey: "speedCmd") ?? "1D")
        _speedOffset = Published(initialValue: d.string(forKey: "speedOffset") ?? "5")
        _speedBytes = Published(initialValue: d.string(forKey: "speedBytes") ?? "2")
        _speedDiv = Published(initialValue: d.string(forKey: "speedDiv") ?? "10")
        _limitValue = Published(initialValue: clampInt(d.object(forKey: "limitValue") as? Int ?? 22, SPEED_MIN, SPEED_MAX))
        _idleTimeoutSec = Published(initialValue: clampInt(d.object(forKey: "idleTimeoutSec") as? Int ?? 25, 1, 120))
        _autoResetKmh = Published(initialValue: clampInt(d.object(forKey: "autoResetKmh") as? Int ?? 22, SPEED_MIN, SPEED_MAX))
        super.init()
        location.delegate = self
    }

    var de: Bool { lang == .de }

    func toggleLang() {
        lang = lang == .en ? .de : .en
        defaults.set(lang.rawValue, forKey: "lang")
    }

    // MARK: Log

    func log(_ line: String) {
        logBuf.insert(timeFmt.string(from: Date()) + "  " + line, at: 0)
        if logBuf.count > 120 { logBuf.removeLast(logBuf.count - 120) }
        schedulePublish()
    }

    func clearLog() {
        logBuf.removeAll()
        logLines = []
    }

    /// Bündelt schnelle Updates, damit Notifications die Oberfläche nicht fluten.
    private func schedulePublish() {
        if publishPending { return }
        publishPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self else { return }
            self.publishPending = false
            self.frames = self.framesBuf
            self.logLines = self.logBuf
            self.devices = self.found.values.sorted { $0.rssi > $1.rssi }
        }
    }

    // MARK: Scannen

    func startScan() {
        guard link == .offline else { return }
        guard let c = central else {
            pendingScan = true
            central = CBCentralManager(delegate: self, queue: nil)
            return
        }
        switch c.state {
        case .poweredOn: break
        case .unauthorized: notice = .noPermission; return
        case .unknown, .resetting: pendingScan = true; return
        default: notice = .btOff; return
        }
        notice = nil
        found.removeAll()
        devices = []
        c.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        link = .scanning
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(withTimeInterval: 25, repeats: false) { [weak self] _ in self?.stopScan() }
        log("Scan started")
    }

    func stopScan() {
        scanTimer?.invalidate()
        guard link == .scanning else { return }
        central?.stopScan()
        link = .offline
        log("Scan stopped")
    }

    // MARK: Verbinden

    func connect(_ d: FoundDevice) {
        guard let p = known[d.id] else { return }
        if link == .scanning {
            central?.stopScan()
            scanTimer?.invalidate()
        }
        lastDeviceId = d.id
        reconnectAttempt = 0
        userDisconnect = false
        notice = nil
        open(p)
    }

    private func open(_ p: CBPeripheral) {
        closePeripheral()
        resetSession()
        current = p
        p.delegate = self
        deviceName = p.name ?? found[p.identifier]?.name ?? String(p.identifier.uuidString.prefix(8))
        link = .connecting
        connectTimer?.invalidate()
        connectTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in
            self?.log("ERR connect timeout")
            self?.onConnectFailed(-1)
        }
        central?.connect(p, options: nil)
        log("Connecting to " + (deviceName ?? ""))
    }

    func disconnect() {
        userDisconnect = true
        reconnectWork?.cancel()
        cancelTimers()
        closePeripheral()
        resetSession()
        reconnectAttempt = 0
        link = .offline
        log("Disconnected")
    }

    private func closePeripheral() {
        if let p = current { central?.cancelPeripheralConnection(p) }
        current = nil
    }

    private func cancelTimers() {
        connectTimer?.invalidate()
        writeTimer?.invalidate()
    }

    private func resetSession() {
        parser.reset()
        framesBuf.removeAll()
        frames = [:]
        speedKmh = nil
        ready = false
        selectedChar = nil
        selectedCharKey = nil
        writable = []
        charChoices = []
        writeQueue.removeAll()
        writeBusy = false
        pendingServices = 0
    }

    /// Verbindung nicht zustande gekommen oder abgerissen: aufräumen und ggf. neu versuchen.
    private func onConnectFailed(_ code: Int) {
        cancelTimers()
        closePeripheral()
        let wasReady = ready
        resetSession()
        if userDisconnect {
            link = .offline
            return
        }
        log("Link down (status \(code))")
        if let id = lastDeviceId, let p = known[id], reconnectAttempt < MAX_RECONNECT {
            reconnectAttempt += 1
            link = .connecting
            reconnectWork?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.open(p) }
            reconnectWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 * Double(reconnectAttempt), execute: w)
        } else {
            link = .offline
            reconnectAttempt = 0
            notice = wasReady ? .linkLost : .connectFailed
            noticeCode = code
        }
    }

    private func charKey(_ c: CBCharacteristic) -> String {
        (c.service?.uuid.uuidString ?? "") + "/" + c.uuid.uuidString
    }

    private func finishDiscovery(_ p: CBPeripheral) {
        var w: [CBCharacteristic] = []
        var n: [CBCharacteristic] = []
        for s in p.services ?? [] where !ScooterController.skipServices.contains(s.uuid) {
            for ch in s.characteristics ?? [] {
                if ch.properties.contains(.write) || ch.properties.contains(.writeWithoutResponse) { w.append(ch) }
                if ch.properties.contains(.notify) || ch.properties.contains(.indicate) { n.append(ch) }
            }
        }
        let saved = defaults.string(forKey: "charKey")
        let notifyServices = Set(n.compactMap { $0.service?.uuid })
        let chosen = w.first(where: { charKey($0) == saved })
            ?? w.first(where: { ch in ch.service.map { notifyServices.contains($0.uuid) } ?? false })
            ?? w.first
        writable = w
        charChoices = w.map { CharChoice(key: charKey($0), label: shortUuid($0.uuid)) }
        selectedChar = chosen
        selectedCharKey = chosen.map { charKey($0) }
        log("Services ok: \(w.count) writable, \(n.count) notify")
        for ch in n { p.setNotifyValue(true, for: ch) }
        connectTimer?.invalidate()
        reconnectAttempt = 0
        ready = chosen != nil
        link = .connected
        if ready {
            notice = nil
            log("Ready")
        } else {
            notice = .noCharacteristic
            log("No writable characteristic found")
        }
    }

    private func shortUuid(_ u: CBUUID) -> String {
        let s = u.uuidString
        return s.count <= 4 ? s : String(s.prefix(8)) + "..."
    }

    func chooseChar(_ key: String) {
        guard let c = writable.first(where: { charKey($0) == key }) else { return }
        selectedChar = c
        selectedCharKey = key
        ready = current != nil && link == .connected
        if ready { notice = nil }
        defaults.set(key, forKey: "charKey")
        log("Using characteristic " + c.uuid.uuidString)
    }

    // MARK: Senden

    func sendCmd(_ c: Cmd) {
        guard let d = hexToData(c.hex) else {
            log("ERR invalid hex: " + c.hex)
            return
        }
        if sendBytes(d, c.name) && Commands.modes.contains(c) { lastMode = c.name }
    }

    @discardableResult
    func sendHex(_ hex: String) -> Bool {
        guard let d = hexToData(hex) else {
            log("ERR invalid hex")
            return false
        }
        return sendBytes(d, nil)
    }

    func setSpeedLimit(_ kmh: Int, auto: Bool = false) {
        let v = clampInt(kmh, SPEED_MIN, SPEED_MAX)
        limitValue = v
        defaults.set(v, forKey: "limitValue")
        if sendBytes(speedLimitFrame(v), auto ? "auto limit \(v) km/h" : "limit \(v) km/h") {
            lastSentLimit = v
            sentTick += 1
            lastAppliedLimit = v
            if !auto && !isMoving { idleSince = Date() }
        }
    }

    private func sendBytes(_ d: Data, _ label: String?) -> Bool {
        guard ready, current != nil, selectedChar != nil else {
            log("ERR not connected")
            return false
        }
        writeQueue.append(d)
        log("TX " + hexData(d) + (label.map { " (" + $0 + ")" } ?? ""))
        pumpWrites()
        return true
    }

    private func pumpWrites() {
        guard !writeBusy, !writeQueue.isEmpty else { return }
        guard let p = current, let c = selectedChar else {
            writeQueue.removeAll()
            return
        }
        let d = writeQueue.removeFirst()
        if c.properties.contains(.write) {
            writeBusy = true
            p.writeValue(d, for: c, type: .withResponse)
            writeTimer?.invalidate()
            writeTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
                self?.writeBusy = false
                self?.pumpWrites()
            }
        } else {
            p.writeValue(d, for: c, type: .withoutResponse)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.pumpWrites() }
        }
    }

    // MARK: Empfangen

    private func onFrame(_ f: [Int]) {
        if f.count < 7 { return }
        let cmd = f[2]
        framesBuf[cmd] = FrameInfo(hex: hexBytes(f.map { UInt8($0 & 0xFF) }), count: (framesBuf[cmd]?.count ?? 0) + 1)
        schedulePublish()
        let src = parseSpeedSource(cmd: speedCmd, offset: speedOffset, bytes: speedBytes, div: speedDiv)
        guard let v = extractSpeed(f, src) else { return }
        if speedKmh != v { speedKmh = v }
        if v >= 1 && rideActive { markMoving() }
        evaluate()
    }

    func saveSpeedSource() {
        defaults.set(speedCmd, forKey: "speedCmd")
        defaults.set(speedOffset, forKey: "speedOffset")
        defaults.set(speedBytes, forKey: "speedBytes")
        defaults.set(speedDiv, forKey: "speedDiv")
    }

    // MARK: Cop Detection Ride

    func setIdleTimeout(_ sec: Int) {
        idleTimeoutSec = clampInt(sec, 1, 120)
        defaults.set(idleTimeoutSec, forKey: "idleTimeoutSec")
    }

    func setAutoReset(_ kmh: Int) {
        autoResetKmh = clampInt(kmh, SPEED_MIN, SPEED_MAX)
        defaults.set(autoResetKmh, forKey: "autoResetKmh")
    }

    func startRide() {
        if rideActive { return }
        rideActive = true
        isMoving = false
        lastMovement = nil
        anchor = nil
        idleSince = Date()
        idleSeconds = 0
        startLocation()
        rideTimer?.invalidate()
        rideTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        log("Ride started")
        evaluate()
    }

    func stopRide() {
        if !rideActive { return }
        rideActive = false
        isMoving = false
        idleSince = nil
        idleSeconds = 0
        anchor = nil
        gpsKmh = nil
        rideTimer?.invalidate()
        rideTimer = nil
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        locState = .standby
        log("Ride stopped")
    }

    private func startLocation() {
        switch location.authorizationStatus {
        case .notDetermined:
            locState = .standby
            location.requestWhenInUseAuthorization()
        case .denied, .restricted:
            locState = .noPermission
        default:
            location.desiredAccuracy = kCLLocationAccuracyBest
            location.distanceFilter = kCLDistanceFilterNone
            location.pausesLocationUpdatesAutomatically = false
            location.allowsBackgroundLocationUpdates = true
            location.showsBackgroundLocationIndicator = true
            location.startUpdatingLocation()
            locState = .active
        }
    }

    private func markMoving() {
        lastMovement = Date()
        isMoving = true
        idleSince = nil
    }

    private func evaluate() {
        guard rideActive else {
            isMoving = false
            idleSince = nil
            return
        }
        let ble = (speedKmh ?? 0) >= 1
        let gps = lastMovement.map { Date().timeIntervalSince($0) < 2.5 } ?? false
        if ble || gps {
            isMoving = true
            idleSince = nil
        } else {
            isMoving = false
            if idleSince == nil { idleSince = Date() }
        }
    }

    /// Läuft einmal pro Sekunde, solange eine Fahrt aktiv ist (auch im Hintergrund).
    private func tick() {
        evaluate()
        guard let since = idleSince else {
            idleSeconds = 0
            return
        }
        let elapsed = Date().timeIntervalSince(since)
        idleSeconds = Int(elapsed)
        if ready && elapsed >= Double(idleTimeoutSec) {
            if lastAppliedLimit != autoResetKmh {
                log("Idle \(idleTimeoutSec)s -> limit \(autoResetKmh) km/h")
                setSpeedLimit(autoResetKmh, auto: true)
            }
            idleSince = Date()
        }
    }
}

extension ScooterController: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn:
            if pendingScan {
                pendingScan = false
                startScan()
            }
        case .poweredOff:
            pendingScan = false
            scanTimer?.invalidate()
            if link != .offline {
                reconnectWork?.cancel()
                cancelTimers()
                current = nil
                resetSession()
                link = .offline
            }
            notice = .btOff
        case .unauthorized:
            pendingScan = false
            notice = .noPermission
        default:
            break
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let r = RSSI.intValue
        if r == 127 { return }
        let adv = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let advName: String? = (adv ?? "").isEmpty ? nil : adv
        known[p.identifier] = p
        found[p.identifier] = FoundDevice(id: p.identifier, name: advName ?? p.name ?? found[p.identifier]?.name, rssi: r)
        schedulePublish()
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        guard p === current else { return }
        log("Link up")
        p.discoverServices(nil)
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard p === current else { return }
        log("ERR connect: " + (error?.localizedDescription ?? "?"))
        onConnectFailed(-2)
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p === current else { return }
        onConnectFailed((error as NSError?)?.code ?? 0)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === current else { return }
        if let e = error {
            log("ERR services: " + e.localizedDescription)
            onConnectFailed(-3)
            return
        }
        let services = (p.services ?? []).filter { !ScooterController.skipServices.contains($0.uuid) }
        pendingServices = services.count
        if services.isEmpty {
            finishDiscovery(p)
            return
        }
        for s in services { p.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard p === current, link == .connecting else { return }
        pendingServices -= 1
        if pendingServices <= 0 { finishDiscovery(p) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard p === current, error == nil, let data = ch.value else { return }
        log("RX " + hexData(data))
        for f in parser.feed(data) { onFrame(f) }
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor ch: CBCharacteristic, error: Error?) {
        guard p === current else { return }
        if let e = error { log("ERR write: " + e.localizedDescription) }
        writeTimer?.invalidate()
        writeBusy = false
        pumpWrites()
    }
}

extension ScooterController: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        if rideActive && locState != .active { startLocation() }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard rideActive, let loc = locs.last else { return }
        lastLocation = String(format: "%.5f, %.5f", loc.coordinate.latitude, loc.coordinate.longitude)
        gpsKmh = loc.speed >= 0 ? loc.speed * 3.6 : nil
        var moved = false
        if let a = anchor {
            let threshold = (loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= 10) ? 7.0 : 12.0
            if loc.distance(from: a) >= threshold {
                moved = true
                anchor = loc
            }
        } else {
            anchor = loc
        }
        if loc.speed > 1.2 || moved { markMoving() }
        evaluate()
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        if (error as NSError).code == CLError.Code.denied.rawValue { locState = .noPermission }
    }
}
