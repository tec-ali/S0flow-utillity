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
    /// Nur gesendete Befehle (TX), unabhängig vom Daten-Flood der RX-Zeilen.
    @Published private(set) var txLines: [String] = []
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
    // Parkplatz-Automatik
    @Published private(set) var parkSpot: ParkSpot? = nil
    @Published private(set) var parkArmed = false
    @Published private(set) var parkRadius = 50
    @Published private(set) var parkLockMin = 2
    @Published private(set) var parkUnlockMin = 10
    @Published private(set) var parkDistance: Double? = nil
    @Published private(set) var parkInside = false
    @Published private(set) var parkNeedsLeave = false
    @Published private(set) var parkLockedAt: Date? = nil
    @Published private(set) var parkLockRemaining: Int? = nil
    @Published private(set) var parkUnlockRemaining: Int? = nil

    @Published private(set) var telemetry = ScooterTelemetry()
    @Published private(set) var demoTelemetry = false
    @Published var voltCmd: String
    @Published var voltOffset: String
    @Published var voltBytes: String
    @Published var voltDiv: String
    @Published var curCmd: String
    @Published var curOffset: String
    @Published var curBytes: String
    @Published var curDiv: String
    @Published var curSigned: Bool
    @Published var batCmd: String
    @Published var batOffset: String

    /// Modell, nach dem sich der km/h-Bereich richtet (zuletzt benutzter Roller).
    @Published private(set) var model: ScooterModel
    /// Gespeichertes Modell des gerade verbundenen Geräts, nil wenn unbekannt.
    @Published private(set) var connectedModel: ScooterModel? = nil
    @Published private(set) var needsModelPick = false
    @Published private(set) var suggestedModel: ScooterModel? = nil
    @Published private(set) var savedScooters: [SavedScooter] = []
    @Published private(set) var connectedId: String? = nil
    /// Erweiterter Tempobereich bis EXTENDED_MAX_KMH für alle Modelle.
    @Published private(set) var extendedRange: Bool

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
    private var recentFrames: [Int: [[Int]]] = [:]
    private var logBuf: [String] = []
    private var txBuf: [String] = []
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
    private var demoTimer: Timer?
    private var demoV: Float = 41.2
    private var demoA: Float = 2.0
    private var pendingSaved: SavedScooter?
    private let resetActivity = ResetActivityManager()
    private var parkTimer: Timer?
    private var parkInsideSince: Date?
    private var parkDeviceId: String?
    private var parkWatching = false
    private var parkNextWatch: Date?
    private var parkLastLoc: CLLocation?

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
        // SoFlow-Statusframe D5 15 1D …: Tempo Byte 5–6, Spannung Byte 7–8, Strom Byte 9–10, jeweils ÷ 10.
        _voltCmd = Published(initialValue: d.string(forKey: "voltCmd_v2") ?? "1D")
        _voltOffset = Published(initialValue: d.string(forKey: "voltOffset_v2") ?? "7")
        _voltBytes = Published(initialValue: d.string(forKey: "voltBytes_v2") ?? "2")
        _voltDiv = Published(initialValue: d.string(forKey: "voltDiv_v2") ?? "10")
        _curCmd = Published(initialValue: d.string(forKey: "curCmd_v2") ?? "1D")
        _curOffset = Published(initialValue: d.string(forKey: "curOffset_v2") ?? "9")
        _curBytes = Published(initialValue: d.string(forKey: "curBytes_v2") ?? "2")
        _curDiv = Published(initialValue: d.string(forKey: "curDiv_v2") ?? "10")
        _curSigned = Published(initialValue: d.object(forKey: "curSigned_v2") as? Bool ?? true)
        // Akkustand: 1 Byte an Position 19 im selben Frame, Wert direkt in Prozent.
        _batCmd = Published(initialValue: d.string(forKey: "batCmd") ?? "1D")
        _batOffset = Published(initialValue: d.string(forKey: "batOffset") ?? "19")
        let m = ScooterModels.byId(d.string(forKey: "lastModelId")) ?? ScooterModels.generic
        _model = Published(initialValue: m)
        let ext = d.bool(forKey: "extendedRange")
        _extendedRange = Published(initialValue: ext)
        _limitValue = Published(initialValue: clampInt(d.object(forKey: "limitValue") as? Int ?? 22, m.minKmh, topKmh(m, extended: ext)))
        _idleTimeoutSec = Published(initialValue: clampInt(d.object(forKey: "idleTimeoutSec") as? Int ?? 25, 1, 120))
        _autoResetKmh = Published(initialValue: clampInt(d.object(forKey: "autoResetKmh") as? Int ?? 22, m.minKmh, topKmh(m, extended: ext)))
        super.init()
        savedScooters = loadSavedScooters()
        location.delegate = self
        loadPark()
        if parkArmed { parkStart() }
    }

    var de: Bool { lang == .de }

    func toggleLang() {
        lang = lang == .en ? .de : .en
        defaults.set(lang.rawValue, forKey: "lang")
    }

    // MARK: Log

    func log(_ line: String) {
        let stamped = timeFmt.string(from: Date()) + "  " + line
        logBuf.insert(stamped, at: 0)
        if logBuf.count > 120 { logBuf.removeLast(logBuf.count - 120) }
        if line.hasPrefix("TX") || line.hasPrefix("ERR") {
            txBuf.insert(stamped, at: 0)
            if txBuf.count > 60 { txBuf.removeLast(txBuf.count - 60) }
        }
        schedulePublish()
    }

    func clearLog() {
        logBuf.removeAll()
        txBuf.removeAll()
        logLines = []
        txLines = []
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
            self.txLines = self.txBuf
            let mine = Set(self.savedScooters.map { $0.deviceId })
            self.devices = self.found.values.sorted { a, b in
                let am = mine.contains(a.id.uuidString)
                let bm = mine.contains(b.id.uuidString)
                if am != bm { return am }
                return a.rssi > b.rssi
            }
        }
    }

    // MARK: Gemerkte E-Roller

    private func loadSavedScooters() -> [SavedScooter] {
        let ids = defaults.stringArray(forKey: "savedIds") ?? []
        return ids.compactMap { i -> SavedScooter? in
            guard let mid = defaults.string(forKey: "model_" + i) else { return nil }
            return SavedScooter(deviceId: i, modelId: mid, btName: defaults.string(forKey: "btname_" + i))
        }
        .sorted { $0.model.fullName < $1.model.fullName }
    }

    func savedFor(_ id: UUID) -> SavedScooter? {
        let s = id.uuidString
        return savedScooters.first { $0.deviceId == s }
    }

    private func applyModel(_ m: ScooterModel) {
        model = m
        defaults.set(m.id, forKey: "lastModelId")
        let l = clampInt(limitValue, m.minKmh, topKmh(m, extended: extendedRange))
        if l != limitValue {
            limitValue = l
            defaults.set(l, forKey: "limitValue")
        }
        let r = clampInt(autoResetKmh, m.minKmh, topKmh(m, extended: extendedRange))
        if r != autoResetKmh { setAutoReset(r) }
    }

    /// Merkt sich, welcher E-Roller hinter dem verbundenen Bluetooth-Gerät steckt.
    func assignModel(_ m: ScooterModel) {
        guard let id = connectedId else { return }
        var ids = defaults.stringArray(forKey: "savedIds") ?? []
        if !ids.contains(id) { ids.append(id) }
        defaults.set(ids, forKey: "savedIds")
        defaults.set(m.id, forKey: "model_" + id)
        if let bt = deviceName { defaults.set(bt, forKey: "btname_" + id) }
        savedScooters = loadSavedScooters()
        connectedModel = m
        needsModelPick = false
        applyModel(m)
        log("Saved " + String(id.prefix(8)) + " as " + m.fullName)
    }

    /// Aktuelle Obergrenze für Slider, Codes und Senden.
    var maxKmh: Int { topKmh(model, extended: extendedRange) }

    func setExtendedRange(_ on: Bool) {
        extendedRange = on
        defaults.set(on, forKey: "extendedRange")
        applyModel(model)
        log(on ? "Extended range on (max \(maxKmh) km/h)" : "Extended range off (max \(maxKmh) km/h)")
    }

    /// Sendet einen Advanced-Mode-Wert (1–254). Undokumentiert, zum Ausprobieren.
    func sendAdvancedMode(_ mode: Int) {
        let v = clampInt(mode, 1, 254)
        if sendBytes(advancedModeFrame(v), "advanced mode \(v)") { lastMode = "Mode \(v)" }
    }

    func changeModel() {
        if connectedId != nil { needsModelPick = true }
    }

    func forgetScooter(_ id: String) {
        var ids = defaults.stringArray(forKey: "savedIds") ?? []
        ids.removeAll { $0 == id }
        defaults.set(ids, forKey: "savedIds")
        defaults.removeObject(forKey: "model_" + id)
        defaults.removeObject(forKey: "btname_" + id)
        savedScooters = loadSavedScooters()
        if connectedId == id {
            connectedModel = nil
            needsModelPick = link == .connected
        }
        log("Forgot " + String(id.prefix(8)))
    }

    /// Verbindet direkt mit einem gespeicherten Roller, ohne erst die ganze Liste zu durchsuchen.
    func connectSaved(_ s: SavedScooter) {
        guard link == .offline || link == .scanning else { return }
        guard let uuid = UUID(uuidString: s.deviceId) else { return }
        guard let c = central else {
            pendingSaved = s
            central = makeCentral()
            return
        }
        switch c.state {
        case .poweredOn: break
        case .unauthorized: notice = .noPermission; return
        case .unknown, .resetting: pendingSaved = s; return
        default: notice = .btOff; return
        }
        if known[uuid] == nil, let p = c.retrievePeripherals(withIdentifiers: [uuid]).first {
            known[uuid] = p
        }
        guard known[uuid] != nil else {
            log("ERR saved scooter not found, search again")
            notice = .connectFailed
            noticeCode = -4
            return
        }
        connect(found[uuid] ?? FoundDevice(id: uuid, name: s.btName, rssi: 0))
    }

    // MARK: Volt/Ampere automatisch finden

    var recentFrameCount: Int { recentFrames.values.map { $0.count }.max() ?? 0 }

    func voltageCandidates() -> [ValueCandidate] { findVoltageCandidates(recentFrames) }

    func currentCandidates() -> [ValueCandidate] { findCurrentCandidates(recentFrames) }

    func applyVoltage(_ c: ValueCandidate) {
        if demoTelemetry { setDemo(false) }
        voltCmd = c.cmdHex
        voltOffset = String(c.offset)
        voltBytes = String(c.bytes)
        voltDiv = c.divText
        saveSpeedSource()
        log("Voltage source CMD \(c.cmdHex) offset \(c.offset) bytes \(c.bytes) div \(c.divText)")
    }

    func applyCurrent(_ c: ValueCandidate) {
        if demoTelemetry { setDemo(false) }
        curCmd = c.cmdHex
        curOffset = String(c.offset)
        curBytes = String(c.bytes)
        curDiv = c.divText
        curSigned = true
        saveSpeedSource()
        log("Current source CMD \(c.cmdHex) offset \(c.offset) bytes \(c.bytes) div \(c.divText)")
    }

    // MARK: Testdaten

    func setDemo(_ on: Bool) {
        demoTelemetry = on
        demoTimer?.invalidate()
        demoTimer = nil
        if on {
            demoTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.demoStep() }
            demoStep()
            log("Demo telemetry on")
        } else {
            telemetry = ScooterTelemetry()
            log("Demo telemetry off")
        }
    }

    private func demoStep() {
        guard demoTelemetry else { return }
        demoA = min(max(demoA + (Float.random(in: 0..<1) - 0.45) * 2.5, -3), 18)
        demoV = min(max(demoV - demoA * 0.004 + (Float.random(in: 0..<1) - 0.5) * 0.1, 33), 42)
        let pct = Int(((demoV - 33) / (42 - 33) * 100).rounded())
        telemetry = ScooterTelemetry(voltageV: demoV, currentA: demoA, batteryPct: min(max(pct, 0), 100))
    }

    // MARK: Scannen

    func startScan() {
        guard link == .offline else { return }
        guard let c = central else {
            pendingScan = true
            central = makeCentral()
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
        deviceName = p.name ?? found[p.identifier]?.name ?? savedFor(p.identifier)?.btName ?? String(p.identifier.uuidString.prefix(8))
        connectedId = p.identifier.uuidString
        connectedModel = savedFor(p.identifier)?.model
        needsModelPick = false
        link = .connecting
        connectTimer?.invalidate()
        if !parkWatching {
            connectTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in
                self?.log("ERR connect timeout")
                self?.onConnectFailed(-1)
            }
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
        needsModelPick = false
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
        recentFrames.removeAll()
        frames = [:]
        speedKmh = nil
        if !demoTelemetry { telemetry = ScooterTelemetry() }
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
            needsModelPick = false
            link = .offline
            return
        }
        parkWatching = false
        if parkArmed && parkLockedAt != nil {
            // Roller ist gesperrt und weg: kein Fehler, die Automatik verbindet sich zum Entsperren wieder.
            log("Park: link down while locked")
            needsModelPick = false
            reconnectAttempt = 0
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
            needsModelPick = false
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
        parkWatching = false
        reconnectAttempt = 0
        ready = chosen != nil
        link = .connected
        if let km = connectedModel {
            applyModel(km)
            needsModelPick = false
            log("Known scooter: " + km.fullName)
        } else {
            suggestedModel = ScooterModels.guess(deviceName)
            needsModelPick = true
        }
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
        if sendBytes(d, c.name) {
            if Commands.modes.contains(c) { lastMode = c.name }
            if c.name.hasPrefix("Unlock") { parkNoteUnlocked() }
        }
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
        let v = clampInt(kmh, model.minKmh, maxKmh)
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
        var recent = recentFrames[cmd] ?? []
        recent.append(f)
        if recent.count > 40 { recent.removeFirst(recent.count - 40) }
        recentFrames[cmd] = recent
        framesBuf[cmd] = FrameInfo(hex: hexBytes(f.map { UInt8($0 & 0xFF) }), count: (framesBuf[cmd]?.count ?? 0) + 1)
        schedulePublish()
        if !demoTelemetry {
            let vs = parseValueSource(cmd: voltCmd, offset: voltOffset, bytes: voltBytes, div: voltDiv, signed: false)
            let cs = parseValueSource(cmd: curCmd, offset: curOffset, bytes: curBytes, div: curDiv, signed: curSigned)
            let bs = parseValueSource(cmd: batCmd, offset: batOffset, bytes: "1", div: "1", signed: false)
            let volt = extractValue(f, vs)
            let cur = extractValue(f, cs)
            let bat = extractValue(f, bs).flatMap { $0 >= 0 && $0 <= 100 ? Int($0) : nil }
            if volt != nil || cur != nil || bat != nil {
                let next = ScooterTelemetry(voltageV: volt.map { Float($0) } ?? telemetry.voltageV,
                                            currentA: cur.map { Float($0) } ?? telemetry.currentA,
                                            batteryPct: bat ?? telemetry.batteryPct)
                if next != telemetry { telemetry = next }
            }
        }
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
        defaults.set(voltCmd, forKey: "voltCmd_v2")
        defaults.set(voltOffset, forKey: "voltOffset_v2")
        defaults.set(voltBytes, forKey: "voltBytes_v2")
        defaults.set(voltDiv, forKey: "voltDiv_v2")
        defaults.set(curCmd, forKey: "curCmd_v2")
        defaults.set(curOffset, forKey: "curOffset_v2")
        defaults.set(curBytes, forKey: "curBytes_v2")
        defaults.set(curDiv, forKey: "curDiv_v2")
        defaults.set(curSigned, forKey: "curSigned_v2")
        defaults.set(batCmd, forKey: "batCmd")
        defaults.set(batOffset, forKey: "batOffset")
    }

    // MARK: Cop Detection Ride

    func setIdleTimeout(_ sec: Int) {
        idleTimeoutSec = clampInt(sec, 1, 120)
        defaults.set(idleTimeoutSec, forKey: "idleTimeoutSec")
    }

    func setAutoReset(_ kmh: Int) {
        autoResetKmh = clampInt(kmh, model.minKmh, maxKmh)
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
        resetActivity.cancel()
        log("Ride stopped")
        startLocation()
    }

    private func startLocation() {
        switch location.authorizationStatus {
        case .notDetermined:
            if !rideActive && !parkArmed { locState = .standby; return }
            locState = .standby
            location.requestWhenInUseAuthorization()
        case .denied, .restricted:
            locState = .noPermission
        default:
            if !rideActive && !parkArmed {
                location.stopUpdatingLocation()
                location.allowsBackgroundLocationUpdates = false
                locState = .standby
                return
            }
            location.desiredAccuracy = rideActive ? kCLLocationAccuracyBest : kCLLocationAccuracyNearestTenMeters
            location.distanceFilter = rideActive ? kCLDistanceFilterNone : 10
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
            resetActivity.cancel()
            return
        }
        let elapsed = Date().timeIntervalSince(since)
        idleSeconds = Int(elapsed)
        let remaining = Int(ceil(Double(idleTimeoutSec) - elapsed))
        let willReset = ready && lastAppliedLimit != autoResetKmh
        if ready && remaining > 0 && remaining <= ResetActivityManager.showFromSeconds && willReset {
            resetActivity.update(remaining: remaining, limit: autoResetKmh, scooter: deviceName ?? "Scooter", de: de)
        } else if remaining > ResetActivityManager.showFromSeconds || !ready {
            resetActivity.cancel()
        }
        if ready && elapsed >= Double(idleTimeoutSec) {
            if lastAppliedLimit != autoResetKmh {
                log("Idle \(idleTimeoutSec)s -> limit \(autoResetKmh) km/h")
                setSpeedLimit(autoResetKmh, auto: true)
                resetActivity.finish(limit: autoResetKmh, scooter: deviceName ?? "Scooter", de: de)
            } else {
                resetActivity.cancel()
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
            if let s = pendingSaved {
                pendingSaved = nil
                connectSaved(s)
            }
        case .poweredOff:
            pendingScan = false
            pendingSaved = nil
            scanTimer?.invalidate()
            if link != .offline {
                reconnectWork?.cancel()
                cancelTimers()
                current = nil
                resetSession()
                needsModelPick = false
                link = .offline
            }
            notice = .btOff
        case .unauthorized:
            pendingScan = false
            pendingSaved = nil
            notice = .noPermission
        default:
            break
        }
    }

    func centralManager(_ c: CBCentralManager, willRestoreState dict: [String: Any]) {
        let ps = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        for p in ps { known[p.identifier] = p }
        log("Restored \(ps.count) peripheral(s)")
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
        if (rideActive || parkArmed) && locState != .active { startLocation() }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let loc = locs.last else { return }
        parkOnLocation(loc)
        guard rideActive else { return }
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

// MARK: Parkplatz-Automatik

extension ScooterController {
    var currentCoordinate: CLLocationCoordinate2D? {
        parkLastLoc?.coordinate ?? location.location?.coordinate
    }

    fileprivate func loadPark() {
        let d = defaults
        if let lat = d.object(forKey: "parkLat") as? Double, let lon = d.object(forKey: "parkLon") as? Double {
            parkSpot = ParkSpot(name: d.string(forKey: "parkName") ?? "", latitude: lat, longitude: lon)
        }
        parkArmed = d.bool(forKey: "parkArmed")
        parkRadius = clampInt(d.object(forKey: "parkRadius") as? Int ?? 50, 10, 1000)
        parkLockMin = clampInt(d.object(forKey: "parkLockMin") as? Int ?? 2, 0, 30)
        parkUnlockMin = clampInt(d.object(forKey: "parkUnlockMin") as? Int ?? 10, 0, 120)
        if let t = d.object(forKey: "parkLockedAt") as? Double { parkLockedAt = Date(timeIntervalSince1970: t) }
        parkDeviceId = d.string(forKey: "parkDeviceId")
        if parkLockedAt == nil { parkDeviceId = nil }
    }

    func requestLocationAccess() {
        switch location.authorizationStatus {
        case .notDetermined: location.requestWhenInUseAuthorization()
        case .denied, .restricted: locState = .noPermission
        default: location.requestLocation()
        }
    }

    func setParkSpot(_ s: ParkSpot?) {
        parkSpot = s
        if let s = s {
            defaults.set(s.latitude, forKey: "parkLat")
            defaults.set(s.longitude, forKey: "parkLon")
            defaults.set(s.name, forKey: "parkName")
        } else {
            defaults.removeObject(forKey: "parkLat")
            defaults.removeObject(forKey: "parkLon")
            defaults.removeObject(forKey: "parkName")
        }
        parkInsideSince = nil
        parkLockRemaining = nil
        parkNeedsLeave = false
        parkRecompute()
    }

    func setParkArmed(_ on: Bool) {
        if on == parkArmed { return }
        parkArmed = on
        defaults.set(on, forKey: "parkArmed")
        if on {
            parkNeedsLeave = false
            parkStart()
            log("Park: on")
        } else {
            parkStop()
            log("Park: off")
        }
    }

    func setParkRadius(_ m: Int) {
        parkRadius = clampInt(m, 10, 1000)
        defaults.set(parkRadius, forKey: "parkRadius")
        parkRecompute()
    }

    func setParkLockMin(_ m: Int) {
        parkLockMin = clampInt(m, 0, 30)
        defaults.set(parkLockMin, forKey: "parkLockMin")
    }

    func setParkUnlockMin(_ m: Int) {
        parkUnlockMin = clampInt(m, 0, 120)
        defaults.set(parkUnlockMin, forKey: "parkUnlockMin")
    }

    /// Entsperren sofort (nur bei bestehender Verbindung), sonst Verbindung aufbauen.
    func parkUnlockNow() {
        guard ready, link == .connected else {
            parkEnsureWatching()
            return
        }
        sendCmd(Commands.parkPair(model.id).unlock)
    }

    /// Mit Restore-ID, damit iOS die App bei einer wartenden Roller-Verbindung wieder starten kann.
    fileprivate func makeCentral() -> CBCentralManager {
        CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionRestoreIdentifierKey: "scootercontrol.central"])
    }

    fileprivate func parkStart() {
        if central == nil { central = makeCentral() }
        if location.authorizationStatus == .authorizedWhenInUse { location.requestAlwaysAuthorization() }
        if CLLocationManager.significantLocationChangeMonitoringAvailable() { location.startMonitoringSignificantLocationChanges() }
        startLocation()
        parkTimer?.invalidate()
        parkTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.parkTick() }
        parkRecompute()
    }

    fileprivate func parkStop() {
        parkTimer?.invalidate()
        parkTimer = nil
        parkInsideSince = nil
        parkWatching = false
        parkNextWatch = nil
        parkLockRemaining = nil
        parkUnlockRemaining = nil
        parkNeedsLeave = false
        parkLockedAt = nil
        parkDeviceId = nil
        defaults.removeObject(forKey: "parkLockedAt")
        defaults.removeObject(forKey: "parkDeviceId")
        location.stopMonitoringSignificantLocationChanges()
        startLocation()
    }

    fileprivate func parkRecompute() {
        guard parkArmed, let s = parkSpot, let loc = parkLastLoc else {
            parkDistance = nil
            parkInside = false
            return
        }
        let d = loc.distance(from: CLLocation(latitude: s.latitude, longitude: s.longitude))
        parkDistance = d
        parkInside = d <= Double(parkRadius)
        if !parkInside { parkNeedsLeave = false }
    }

    fileprivate func parkOnLocation(_ loc: CLLocation) {
        if loc.horizontalAccuracy < 0 || loc.horizontalAccuracy > 150 { return }
        parkLastLoc = loc
        if parkArmed { parkRecompute() }
    }

    fileprivate func parkNoteUnlocked() {
        if parkLockedAt != nil { log("Park: unlocked") }
        parkLockedAt = nil
        parkDeviceId = nil
        parkWatching = false
        parkUnlockRemaining = nil
        defaults.removeObject(forKey: "parkLockedAt")
        defaults.removeObject(forKey: "parkDeviceId")
        parkInsideSince = nil
        parkLockRemaining = nil
        // Nicht gleich wieder sperren, solange du noch am Ort bist.
        parkNeedsLeave = parkArmed && parkInside
    }

    fileprivate func parkTick() {
        guard parkArmed else { return }
        if let at = parkLockedAt {
            let rem = max(Int(ceil(at.addingTimeInterval(TimeInterval(parkUnlockMin * 60)).timeIntervalSinceNow)), 0)
            if parkUnlockRemaining != rem { parkUnlockRemaining = rem }
            if parkLockRemaining != nil { parkLockRemaining = nil }
            if rem == 0 {
                if ready && link == .connected { parkUnlockNow() } else { parkEnsureWatching() }
            }
            return
        }
        if parkUnlockRemaining != nil { parkUnlockRemaining = nil }
        guard parkSpot != nil, parkInside, ready, !parkNeedsLeave, (speedKmh ?? 0) < 1 else {
            parkInsideSince = nil
            if parkLockRemaining != nil { parkLockRemaining = nil }
            return
        }
        let since = parkInsideSince ?? Date()
        parkInsideSince = since
        let rem = max(parkLockMin * 60 - Int(Date().timeIntervalSince(since)), 0)
        if parkLockRemaining != rem { parkLockRemaining = rem }
        if rem == 0 { parkSendLock() }
    }

    fileprivate func parkSendLock() {
        parkInsideSince = nil
        parkLockRemaining = nil
        guard let id = connectedId else { return }
        log("Park: auto lock")
        let c = Commands.parkPair(model.id).lock
        guard let d = hexToData(c.hex), sendBytes(d, c.name) else { return }
        let now = Date()
        parkLockedAt = now
        parkDeviceId = id
        defaults.set(now.timeIntervalSince1970, forKey: "parkLockedAt")
        defaults.set(id, forKey: "parkDeviceId")
    }

    /// Nach dem Sperren: Verbindung zum Roller wieder aufbauen (wartet ohne Zeitlimit, bis er in Reichweite ist).
    fileprivate func parkEnsureWatching() {
        guard parkArmed, parkLockedAt != nil, let id = parkDeviceId else { return }
        guard link == .offline, !parkWatching else { return }
        if let t = parkNextWatch, t > Date() { return }
        parkNextWatch = Date().addingTimeInterval(3)
        guard let s = savedScooters.first(where: { $0.deviceId == id }) else { return }
        parkWatching = true
        userDisconnect = false
        connectSaved(s)
        if link == .offline { parkWatching = false }
        notice = nil
    }
}
