import SwiftUI
import UIKit

@main
struct ScooterControlApp: App {
    @StateObject private var ctrl = ScooterController()

    var body: some Scene {
        WindowGroup { ContentView(ctrl: ctrl) }
    }
}

struct ContentView: View {
    @ObservedObject var ctrl: ScooterController

    var body: some View {
        let de = ctrl.de
        ZStack {
            Neon.bg.ignoresSafeArea()
            AmbientBackground().ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    Reveal(index: 0) { BootHeader(de: de, onToggle: { withAnimation { ctrl.toggleLang() } }) }
                    Reveal(index: 1) { ConnectionCard(ctrl: ctrl, de: de) }
                    Reveal(index: 2) { SpeedCard(ctrl: ctrl, de: de) }
                    Reveal(index: 3) { ModesCard(ctrl: ctrl, de: de) }
                    Reveal(index: 4) { ExtrasCard(ctrl: ctrl, de: de) }
                    Reveal(index: 5) { RideCard(ctrl: ctrl, de: de) }
                    Reveal(index: 6) { SpeedSourceCard(ctrl: ctrl, de: de) }
                    Reveal(index: 7) { FramesCard(ctrl: ctrl, de: de) }
                    Reveal(index: 8) { HexSendCard(ctrl: ctrl, de: de) }
                    Reveal(index: 9) { LogCard(ctrl: ctrl, de: de) }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { BootState.played = true }
        }
    }
}

func linkText(_ s: LinkState, _ de: Bool) -> String {
    switch s {
    case .offline: return tr(de, "OFFLINE", "GETRENNT")
    case .scanning: return tr(de, "SCANNING", "SUCHE LÄUFT")
    case .connecting: return tr(de, "CONNECTING", "VERBINDE")
    case .connected: return tr(de, "CONNECTED", "VERBUNDEN")
    }
}

func locText(_ s: LocState, _ de: Bool) -> String {
    switch s {
    case .standby: return tr(de, "GPS standby", "GPS bereit")
    case .active: return tr(de, "GPS active", "GPS aktiv")
    case .noPermission: return tr(de, "GPS: no permission (BLE speed only)", "GPS: keine Berechtigung (nur BLE-Tempo)")
    }
}

func noticeText(_ n: Notice, _ code: Int, _ de: Bool) -> String {
    switch n {
    case .btOff:
        return tr(de, "Bluetooth is off. Turn it on and scan again.", "Bluetooth ist aus. Schalte es ein und suche erneut.")
    case .noPermission:
        return tr(de, "Permission missing. Allow Bluetooth and location in Settings.", "Berechtigung fehlt. Erlaube Bluetooth und Standort in den Einstellungen.")
    case .connectFailed:
        return tr(de, "Could not connect (code \(code)). Move closer and check that the scooter is on and not connected to another phone.",
                  "Verbindung fehlgeschlagen (Code \(code)). Geh näher ran und prüfe, ob der Scooter an ist und nicht mit einem anderen Handy verbunden ist.")
    case .linkLost:
        return tr(de, "Connection lost (code \(code)).", "Verbindung abgebrochen (Code \(code)).")
    case .noCharacteristic:
        return tr(de, "Connected, but no writable characteristic found. Commands cannot be sent.",
                  "Verbunden, aber keine beschreibbare Characteristic gefunden. Befehle können nicht gesendet werden.")
    }
}

@MainActor
func openSettings() {
    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
}

private let slide = AnyTransition.opacity.combined(with: .move(edge: .top))

struct ConnectionCard: View {
    @ObservedObject var ctrl: ScooterController
    let de: Bool

    var body: some View {
        let link = ctrl.link
        let busy = link == .scanning || link == .connecting
        NeonCard {
            SectionHeader(tr(de, "LINK", "VERBINDUNG"))
            HStack(spacing: 10) {
                StatusDot(color: link == .connected ? Neon.bright : (link == .offline ? Neon.dim : Neon.primary), pulsing: busy)
                VStack(alignment: .leading, spacing: 2) {
                    TText(linkText(link, de), size: 15, bold: true, color: link == .connected ? Neon.bright : Neon.text)
                    if let n = ctrl.deviceName, link != .offline {
                        TText(n, size: 11, color: Neon.dim).lineLimit(1)
                    }
                    if link == .connecting && ctrl.reconnectAttempt > 0 {
                        TText(tr(de, "retry ", "Versuch ") + "\(ctrl.reconnectAttempt)/\(MAX_RECONNECT)", size: 11, color: Neon.warn)
                    }
                }
                Spacer()
                if link == .scanning { RadarPulse().transition(.opacity) }
            }
            switch link {
            case .offline:
                NeonButton(text: tr(de, "SCAN", "SUCHEN")) { ctrl.startScan() }
            case .scanning:
                NeonButton(text: "STOP") { ctrl.stopScan() }
            default:
                NeonButton(text: tr(de, "DISCONNECT", "TRENNEN")) { ctrl.disconnect() }
            }
            if let n = ctrl.notice {
                NoticeBanner(ctrl: ctrl, de: de, notice: n).transition(slide)
            }
            if link == .scanning && ctrl.devices.isEmpty {
                TText(tr(de, "Looking for devices... the scooter must be switched on.", "Suche Geräte... der Scooter muss eingeschaltet sein."), size: 12, color: Neon.dim)
                    .transition(.opacity)
            }
            if (link == .scanning || link == .offline) && !ctrl.devices.isEmpty {
                SubLabel(tr(de, "DEVICES - tap to connect", "GERÄTE - antippen zum Verbinden"))
                ForEach(ctrl.devices) { d in
                    Button {
                        Haptics.tap()
                        ctrl.connect(d)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                TText(d.name ?? tr(de, "(no name)", "(ohne Name)"), size: 14, bold: true).lineLimit(1)
                                TText(String(d.id.uuidString.prefix(13)), size: 11, color: Neon.dim)
                            }
                            Spacer()
                            TText("\(d.rssi) dBm", size: 11, color: Neon.dim)
                            SignalBars(rssi: d.rssi)
                        }
                    }
                    .buttonStyle(RowStyle())
                    .transition(slide)
                }
            }
            if link == .connected && ctrl.charChoices.count > 1 {
                SubLabel(tr(de, "WRITE CHARACTERISTIC", "SCHREIB-CHARACTERISTIC"))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(ctrl.charChoices) { c in
                        NeonButton(text: c.label, selected: c.key == ctrl.selectedCharKey) { ctrl.chooseChar(c.key) }
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: link)
        .animation(.easeInOut(duration: 0.25), value: ctrl.devices)
        .animation(.easeInOut(duration: 0.25), value: ctrl.notice)
    }
}

struct NoticeBanner: View {
    @ObservedObject var ctrl: ScooterController
    let de: Bool
    let notice: Notice

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TText(noticeText(notice, ctrl.noticeCode, de), size: 12, color: Neon.warn)
            HStack(spacing: 8) {
                if notice == .btOff || notice == .noPermission {
                    NeonButton(text: tr(de, "SETTINGS", "EINSTELLUNGEN"), fill: false) { openSettings() }
                }
                NeonButton(text: "OK", fill: false) { ctrl.notice = nil }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Neon.warn.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Neon.warn.opacity(0.6), lineWidth: 1))
    }
}

struct SpeedCard: View {
    @ObservedObject var ctrl: ScooterController
    let de: Bool

    private var sentText: String {
        if let v = ctrl.lastSentLimit { return tr(de, "sent: ", "gesendet: ") + "\(v) km/h" }
        return tr(de, "no limit sent yet", "noch kein Limit gesendet")
    }

    var body: some View {
        NeonCard {
            SectionHeader(title: tr(de, "SPEED", "TEMPO")) {
                TText(ctrl.ready ? "LIVE" : tr(de, "NO DATA", "KEINE DATEN"), size: 11, color: ctrl.ready ? Neon.bright : Neon.dim)
            }
            SpeedGauge(speed: ctrl.speedKmh, limit: ctrl.limitValue, live: ctrl.ready)
                .frame(maxWidth: .infinity)
            if ctrl.rideActive {
                TText("GPS " + (ctrl.gpsKmh.map(fmt1) ?? "--") + " km/h", size: 12, color: Neon.dim)
                    .frame(maxWidth: .infinity)
                    .transition(slide)
            }
            SubLabel(tr(de, "SPEED LIMIT - swipe or tap", "TEMPOLIMIT - wischen oder tippen"))
            ValueSlider(value: ctrl.limitValue, minV: SPEED_MIN, maxV: SPEED_MAX, enabled: ctrl.ready, showBolt: true,
                        format: { "\($0) km/h" }, onCommit: { ctrl.setSpeedLimit($0) })
            TText(sentText, size: 12, color: ctrl.lastSentLimit == nil ? Neon.dim : Neon.bright)
                .id(ctrl.sentTick)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
        }
        .animation(.easeOut(duration: 0.26), value: ctrl.sentTick)
        .animation(.easeInOut(duration: 0.25), value: ctrl.rideActive)
    }
}

struct ModesCard: View {
    @ObservedObject var ctrl: ScooterController
    let de: Bool

    var body: some View {
        NeonCard {
            SectionHeader(tr(de, "RIDE MODE", "FAHRMODUS"))
            CommandGrid(items: Commands.modes, enabled: ctrl.ready, selected: ctrl.lastMode) { ctrl.sendCmd($0) }
            if !ctrl.ready {
                TText(tr(de, "Connect to the scooter to send commands.", "Mit dem Scooter verbinden, um Befehle zu senden."), size: 11, color: Neon.dim)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: ctrl.ready)
    }
}

struct ExtrasCard: View {
    @ObservedObject var ctrl: ScooterController
    let de: Bool

    var body: some View {
        NeonCard {
            SectionHeader("SCOOTER")
            SubLabel("BLUETOOTH")
            CommandGrid(items: Commands.bluetooth, enabled: ctrl.ready, selected: nil) { ctrl.sendCmd($0) }
            SubLabel(tr(de, "LOCK", "SCHLOSS"))
            CommandGrid(items: Commands.lock, enabled: ctrl.ready, selected: nil) { ctrl.sendCmd($0) }
        }
    }
}

struct RideCard: View {
    @ObservedObject var ctrl: ScooterController
    let de: Bool

    var body: some View {
        let active = ctrl.rideActive
        NeonCard {
            SectionHeader(title: tr(de, "COP DETECTION RIDE", "COP-DETECTION-FAHRT")) {
                StatusDot(color: active ? Neon.bright : Neon.dim, pulsing: active)
            }
            TText(tr(de, "Resets the speed limit automatically when you stand still for the idle time. GPS and Bluetooth speed detect movement. Keeps running in the background (blue location indicator).",
                     "Setzt das Tempolimit automatisch zurück, wenn du die eingestellte Zeit stehst. GPS und Bluetooth-Tempo erkennen Bewegung. Läuft auch im Hintergrund weiter (blaues Standort-Symbol)."),
                  size: 11, color: Neon.dim)
            if active {
                RideStatus(ctrl: ctrl, de: de).transition(slide)
            }
            SubLabel(tr(de, "IDLE TIME BEFORE RESET", "STILLSTAND BIS ZUM RESET"))
            ValueSlider(value: ctrl.idleTimeoutSec, minV: 1, maxV: 120, height: 48, tickStep: 0,
                        format: { "\($0) s" }, onCommit: { ctrl.setIdleTimeout($0) })
            SubLabel(tr(de, "LIMIT AFTER RESET", "LIMIT NACH DEM RESET"))
            ValueSlider(value: ctrl.autoResetKmh, minV: SPEED_MIN, maxV: SPEED_MAX, height: 48, showBolt: true,
                        format: { "\($0) km/h" }, onCommit: { ctrl.setAutoReset($0) })
            NeonButton(text: active ? tr(de, "STOP RIDE", "FAHRT BEENDEN") : tr(de, "START RIDE", "FAHRT STARTEN"), selected: active) {
                if active { ctrl.stopRide() } else { ctrl.startRide() }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: active)
    }
}

struct RideStatus: View {
    @ObservedObject var ctrl: ScooterController
    let de: Bool

    var body: some View {
        let moving = ctrl.isMoving
        let status: String = moving
            ? tr(de, "MOVING", "IN BEWEGUNG")
            : tr(de, "STANDING ", "STILLSTAND ") + "\(ctrl.idleSeconds) s / \(ctrl.idleTimeoutSec) s"
        VStack(alignment: .leading, spacing: 8) {
            TText(locText(ctrl.locState, de), size: 12, color: ctrl.locState == .active ? Neon.bright : Neon.warn)
            TText(status, size: 13, bold: true, color: moving ? Neon.bright : Neon.text)
            IdleBar(progress: Double(ctrl.idleSeconds) / Double(max(ctrl.idleTimeoutSec, 1)), active: !moving)
            TText("Position: " + ctrl.lastLocation, size: 11, color: Neon.dim)
            if !ctrl.ready {
                TText(tr(de, "Scooter not connected - the limit cannot be reset.", "Scooter nicht verbunden - das Limit kann nicht zurückgesetzt werden."),
                      size: 11, color: Neon.warn)
            }
        }
    }
}

struct SpeedSourceCard: View {
    @ObservedObject var ctrl: ScooterController
    let de: Bool
    @State private var saved = false

    var body: some View {
        CollapsibleCard(title: tr(de, "SPEED SOURCE", "TEMPOQUELLE")) {
            TText(tr(de, "Where the speed sits in the scooter's data frames. Command byte in hex, byte position in the frame, 1 or 2 bytes, divisor to get km/h.",
                     "Wo das Tempo in den Datenframes des Scooters steckt. Befehlsbyte in Hex, Position im Frame, 1 oder 2 Bytes, Teiler für km/h."),
                  size: 11, color: Neon.dim)
            HStack(spacing: 10) {
                NeonField(label: "CMD (hex)", text: $ctrl.speedCmd)
                NeonField(label: "OFFSET", text: $ctrl.speedOffset, keyboard: .numberPad)
            }
            HStack(spacing: 10) {
                NeonField(label: "BYTES (1/2)", text: $ctrl.speedBytes, keyboard: .numberPad)
                NeonField(label: tr(de, "DIVISOR", "TEILER"), text: $ctrl.speedDiv, keyboard: .decimalPad)
            }
            TText(tr(de, "decoded now: ", "aktuell gelesen: ") + (ctrl.speedKmh.map(fmt1) ?? "--") + " km/h", size: 12, color: Neon.bright)
            NeonButton(text: saved ? tr(de, "SAVED", "GESPEICHERT") : tr(de, "SAVE", "SPEICHERN"), selected: saved) {
                ctrl.saveSpeedSource()
                saved = true
            }
        }
        .onChange(of: ctrl.speedCmd + "|" + ctrl.speedOffset + "|" + ctrl.speedBytes + "|" + ctrl.speedDiv) { _ in saved = false }
    }
}

struct FramesCard: View {
    @ObservedObject var ctrl: ScooterController
    let de: Bool

    var body: some View {
        CollapsibleCard(title: tr(de, "LIVE FRAMES", "LIVE-FRAMES"), badge: "\(ctrl.frames.count)") {
            if ctrl.frames.isEmpty {
                TText(tr(de, "No frames received yet.", "Noch keine Frames empfangen."), size: 12, color: Neon.dim)
            } else {
                ForEach(ctrl.frames.keys.sorted(), id: \.self) { k in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            TText("CMD " + String(format: "%02X", k), size: 12, bold: true, color: Neon.bright)
                            Spacer()
                            TText("x\(ctrl.frames[k]?.count ?? 0)", size: 11, color: Neon.dim)
                        }
                        TText(spacedHex(ctrl.frames[k]?.hex ?? ""), size: 11)
                    }
                }
            }
        }
    }
}

struct HexSendCard: View {
    @ObservedObject var ctrl: ScooterController
    let de: Bool
    @State private var text = ""
    @State private var result: Bool? = nil

    var body: some View {
        CollapsibleCard(title: tr(de, "CUSTOM HEX", "EIGENER HEX-BEFEHL")) {
            TText(tr(de, "Complete frame including checksum, for example D706A30001AA. Spaces are fine.",
                     "Kompletter Frame mit Prüfsumme, zum Beispiel D706A30001AA. Leerzeichen sind erlaubt."),
                  size: 11, color: Neon.dim)
            NeonField(label: "HEX", text: $text)
            NeonButton(text: tr(de, "SEND", "SENDEN"), enabled: ctrl.ready && !text.trimmingCharacters(in: .whitespaces).isEmpty) {
                result = ctrl.sendHex(text)
            }
            if let ok = result {
                TText(ok ? "OK" : tr(de, "INVALID HEX", "UNGÜLTIGER HEX"), size: 12, color: ok ? Neon.bright : Neon.warn)
                    .transition(.opacity)
            }
        }
        .onChange(of: text) { _ in result = nil }
        .animation(.easeInOut(duration: 0.2), value: result)
    }
}

struct LogCard: View {
    @ObservedObject var ctrl: ScooterController
    let de: Bool

    var body: some View {
        CollapsibleCard(title: "LOG", badge: "\(ctrl.logLines.count)") {
            HStack {
                Spacer()
                NeonButton(text: tr(de, "CLEAR", "LEEREN"), enabled: !ctrl.logLines.isEmpty, fill: false) { ctrl.clearLog() }
            }
            if ctrl.logLines.isEmpty {
                TText(tr(de, "Log is empty.", "Log ist leer."), size: 12, color: Neon.dim)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(ctrl.logLines.prefix(60).enumerated()), id: \.offset) { _, line in
                        TText(line, size: 10, color: line.contains("ERR") ? Neon.warn : (line.contains("TX") ? Neon.bright : Neon.dim))
                    }
                }
            }
        }
    }
}
