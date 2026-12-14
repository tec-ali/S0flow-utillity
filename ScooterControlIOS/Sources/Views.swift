import SwiftUI
import UIKit

@main
struct ScooterControlApp: App {
    @StateObject private var ctrl = ScooterController()
    @StateObject private var theme = ThemeStore()

    var body: some Scene {
        WindowGroup { RootView(ctrl: ctrl).environmentObject(theme) }
    }
}

enum Page: String, CaseIterable, Identifiable {
    case home, connection, cop, parking, modes, codes, scooter, source, frames, hex, log, design, credits
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "speedometer"
        case .connection: return "antenna.radiowaves.left.and.right"
        case .cop: return "shield.fill"
        case .parking: return "mappin.and.ellipse"
        case .modes: return "slider.horizontal.3"
        case .codes: return "list.number"
        case .scooter: return "scooter"
        case .source: return "waveform.path.ecg"
        case .frames: return "list.bullet.rectangle"
        case .hex: return "chevron.left.forwardslash.chevron.right"
        case .log: return "doc.text"
        case .design: return "paintpalette"
        case .credits: return "person.crop.circle"
        }
    }

    func title(_ de: Bool) -> String {
        switch self {
        case .home: return tr(de, "Dashboard", "Übersicht")
        case .connection: return tr(de, "Connection", "Verbindung")
        case .cop: return "Cop Mode"
        case .parking: return tr(de, "Parking", "Parkplatz")
        case .modes: return tr(de, "Ride mode", "Fahrmodus")
        case .codes: return "km/h-Codes"
        case .scooter: return "Scooter"
        case .source: return tr(de, "Data sources", "Datenquellen")
        case .frames: return "Live Frames"
        case .hex: return tr(de, "Hex command", "Hex-Befehl")
        case .log: return "Log"
        case .design: return "Design"
        case .credits: return "Credits"
        }
    }
}

func linkText(_ s: LinkState, _ de: Bool) -> String {
    switch s {
    case .offline: return tr(de, "Disconnected", "Getrennt")
    case .scanning: return tr(de, "Searching…", "Suche läuft…")
    case .connecting: return tr(de, "Connecting…", "Verbinde…")
    case .connected: return tr(de, "Connected", "Verbunden")
    }
}

func locText(_ s: LocState, _ de: Bool) -> String {
    switch s {
    case .standby: return tr(de, "GPS ready", "GPS bereit")
    case .active: return tr(de, "GPS active", "GPS aktiv")
    case .noPermission: return tr(de, "No location permission, Bluetooth speed only", "Keine Standort-Freigabe, nur Bluetooth-Tempo")
    }
}

func noticeText(_ n: Notice, _ code: Int, _ de: Bool) -> String {
    switch n {
    case .btOff:
        return tr(de, "Bluetooth is off. Turn it on and search again.", "Bluetooth ist aus. Schalte es ein und suche erneut.")
    case .noPermission:
        return tr(de, "Permission missing. Allow Bluetooth and location in Settings.", "Berechtigung fehlt. Erlaube Bluetooth und Standort in den Einstellungen.")
    case .connectFailed:
        return tr(de, "Could not connect (code \(code)). Move closer and check that the scooter is on and not connected to another phone.",
                  "Verbindung fehlgeschlagen (Code \(code)). Geh näher ran und prüfe, ob der Scooter an ist und nicht mit einem anderen Handy verbunden ist.")
    case .linkLost:
        return tr(de, "Connection lost (code \(code)).", "Verbindung abgebrochen (Code \(code)).")
    case .noCharacteristic:
        return tr(de, "Connected, but no writable characteristic found.", "Verbunden, aber keine beschreibbare Characteristic gefunden.")
    }
}

@MainActor
func openSettings() {
    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
}

private let slide = AnyTransition.opacity.combined(with: .move(edge: .top))

// MARK: Grundgerüst mit Menü

struct ContentView: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    @State private var page: Page = .home
    @State private var menuOpen = false

    private func go(_ p: Page) {
        Haptics.tap()
        withAnimation(pageSpring) {
            page = p
            menuOpen = false
        }
    }

    private func toggleMenu() {
        Haptics.tap()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.84)) { menuOpen.toggle() }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            th.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                TopBar(ctrl: ctrl, title: page.title(ctrl.de), menuOpen: menuOpen, onMenu: toggleMenu)
                ZStack {
                    ScrollView {
                        PageView(ctrl: ctrl, page: page, go: go)
                            .padding(.horizontal, 16)
                            .padding(.top, 6)
                            .padding(.bottom, 40)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .id(page)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .move(edge: .leading).combined(with: .opacity)))
                }
                .frame(maxHeight: .infinity)
            }
            .scaleEffect(menuOpen ? 0.94 : 1, anchor: .trailing)
            if menuOpen {
                Color.black.opacity(th.dark ? 0.55 : 0.25)
                    .ignoresSafeArea()
                    .onTapGesture { toggleMenu() }
                    .transition(.opacity)
                    .zIndex(1)
                SideMenu(ctrl: ctrl, current: page, go: go, close: toggleMenu)
                    .transition(.move(edge: .leading))
                    .zIndex(2)
            }
        }
        .preferredColorScheme(th.dark ? .dark : .light)
    }
}

struct TopBar: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let title: String
    let menuOpen: Bool
    let onMenu: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onMenu) {
                MenuIcon(open: menuOpen, color: th.text)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(th.card))
            }
            .buttonStyle(PressStyle())
            ZStack(alignment: .leading) {
                Text(title)
                    .font(sf(24, .bold))
                    .foregroundColor(th.text)
                    .id(title)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            Spacer()
            StatusDot(color: ctrl.link == .connected ? th.a : (ctrl.link == .offline ? th.sub : th.warn),
                      pulsing: ctrl.link == .scanning || ctrl.link == .connecting)
            Button {
                Haptics.tap()
                withAnimation(.easeInOut(duration: 0.4)) { th.dark.toggle() }
            } label: {
                Image(systemName: th.dark ? "moon.fill" : "sun.max.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(th.text)
                    .rotationEffect(.degrees(th.dark ? 0 : 180))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(th.card))
            }
            .buttonStyle(PressStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

struct SideMenu: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let current: Page
    let go: (Page) -> Void
    let close: () -> Void

    var body: some View {
        let de = ctrl.de
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "scooter")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 48, height: 48)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(th.a))
                VStack(alignment: .leading, spacing: 2) {
                    TText("Scooter Control", size: 18, weight: .bold)
                    TText(linkText(ctrl.link, de), size: 13, color: th.sub)
                }
            }
            .padding(.bottom, 20)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(Array(Page.allCases.enumerated()), id: \.element) { i, p in
                        MenuRow(page: p, de: de, selected: p == current, index: i,
                                dot: (p == .cop && ctrl.rideActive) || (p == .parking && ctrl.parkArmed) || (p == .connection && ctrl.ready)) { go(p) }
                    }
                }
            }
            HStack {
                TText("made by tec-Ali", size: 13, weight: .medium, color: th.sub)
                Spacer()
                Btn(text: de ? "EN" : "DE", fill: false) { withAnimation(pageSpring) { ctrl.toggleLang() } }
            }
            .padding(.top, 12)
        }
        .padding(20)
        .frame(width: 300)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(th.card.ignoresSafeArea())
        .gesture(DragGesture().onEnded { g in if g.translation.width < -60 { close() } })
    }
}

struct MenuRow: View {
    @EnvironmentObject var th: ThemeStore
    let page: Page
    let de: Bool
    let selected: Bool
    let index: Int
    let dot: Bool
    let action: () -> Void
    @State private var shown = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: page.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 24)
                Text(page.title(de)).font(sf(16, selected ? .semibold : .regular))
                Spacer()
                if dot { Circle().fill(th.a).frame(width: 8, height: 8) }
            }
            .foregroundColor(selected ? th.a : th.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? th.a.opacity(0.12) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .opacity(shown ? 1 : 0)
        .offset(x: shown ? 0 : -24)
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8).delay(0.05 + 0.03 * Double(index))) { shown = true }
        }
    }
}

struct PageView: View {
    @ObservedObject var ctrl: ScooterController
    let page: Page
    let go: (Page) -> Void

    var body: some View {
        let de = ctrl.de
        switch page {
        case .home: HomePage(ctrl: ctrl, de: de, go: go)
        case .connection: ConnectionPage(ctrl: ctrl, de: de)
        case .cop: CopPage(ctrl: ctrl, de: de)
        case .parking: ParkingPage(ctrl: ctrl, de: de)
        case .modes: ModesPage(ctrl: ctrl, de: de)
        case .codes: CodesPage(ctrl: ctrl, de: de)
        case .scooter: ScooterPage(ctrl: ctrl, de: de)
        case .source: SourcePage(ctrl: ctrl, de: de)
        case .frames: FramesPage(ctrl: ctrl, de: de)
        case .hex: HexPage(ctrl: ctrl, de: de)
        case .log: LogPage(ctrl: ctrl, de: de)
        case .design: DesignPage(ctrl: ctrl, de: de)
        case .credits: CreditsPage(de: de)
        }
    }
}

// MARK: Seiten

struct HomePage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    let go: (Page) -> Void

    private var homeSubtitle: String {
        if ctrl.link == .offline {
            if let first = ctrl.savedScooters.first {
                return tr(de, "Tap to connect · ", "Tippen zum Verbinden · ") + modelLabel(first.model, de)
            }
            return tr(de, "Tap to connect", "Tippen zum Verbinden")
        }
        if let m = ctrl.connectedModel { return modelLabel(m, de) + " · " + (ctrl.deviceName ?? "") }
        return ctrl.deviceName ?? ""
    }

    private var sentText: String {
        if let v = ctrl.lastSentLimit { return tr(de, "Sent: ", "Gesendet: ") + "\(v) km/h" }
        return tr(de, "No limit sent yet", "Noch kein Limit gesendet")
    }

    var body: some View {
        VStack(spacing: 14) {
            Reveal(index: 0) {
                Button {
                    Haptics.tap()
                    go(.connection)
                } label: {
                    HStack(spacing: 12) {
                        StatusDot(color: ctrl.ready ? th.a : th.sub, pulsing: ctrl.link == .scanning || ctrl.link == .connecting)
                        VStack(alignment: .leading, spacing: 2) {
                            TText(linkText(ctrl.link, de), size: 16, weight: .semibold)
                            TText(homeSubtitle, size: 13, color: th.sub)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(th.sub)
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(th.card))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(th.line, lineWidth: 1))
                }
                .buttonStyle(PressStyle())
            }
            Reveal(index: 1) {
                Card {
                    SpeedGauge(speed: ctrl.speedKmh, limit: ctrl.limitValue, live: ctrl.ready,
                               gaugeMax: max(GAUGE_MAX, Double(ctrl.maxKmh) + 5))
                        .frame(maxWidth: .infinity)
                    if ctrl.rideActive {
                        TText("GPS " + (ctrl.gpsKmh.map(fmt1) ?? "--") + " km/h", size: 13, color: th.sub)
                            .frame(maxWidth: .infinity)
                            .transition(slide)
                    }
                }
                .animation(pageSpring, value: ctrl.rideActive)
            }
            if ctrl.needsModelPick {
                Reveal(index: 1) {
                    Button {
                        Haptics.tap()
                        go(.connection)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "info.circle.fill").font(.system(size: 20, weight: .semibold)).foregroundColor(th.a)
                            TText(tr(de, "Which e-scooter is this? Tap to choose your model.", "Welcher E-Roller ist das? Tippe, um dein Modell zu wählen."),
                                  size: 14, weight: .medium)
                                .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(th.sub)
                        }
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(th.a.opacity(0.12)))
                    }
                    .buttonStyle(PressStyle())
                }
            }
            Reveal(index: 2) { TelemetryCard(ctrl: ctrl, de: de) }
            Reveal(index: 2) {
                Card(title: tr(de, "Speed limit", "Tempolimit") + " · " + modelLabel(ctrl.model, de)) {
                    ValueSlider(value: ctrl.limitValue, minV: ctrl.model.minKmh, maxV: ctrl.maxKmh, enabled: ctrl.ready, showBolt: true,
                                format: { "\($0) km/h" }, onCommit: { ctrl.setSpeedLimit($0) })
                    TText(sentText, size: 13, color: ctrl.lastSentLimit == nil ? th.sub : th.a)
                        .id(ctrl.sentTick)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                }
                .animation(.easeOut(duration: 0.26), value: ctrl.sentTick)
            }
            Reveal(index: 3) {
                HStack(spacing: 12) {
                    QuickTile(icon: "shield.fill", title: "Cop Mode", value: ctrl.rideActive ? tr(de, "On", "An") : tr(de, "Off", "Aus"), on: ctrl.rideActive) { go(.cop) }
                    QuickTile(icon: "slider.horizontal.3", title: tr(de, "Ride mode", "Fahrmodus"), value: ctrl.lastMode ?? "–", on: ctrl.lastMode != nil) { go(.modes) }
                }
            }
        }
    }
}

struct QuickTile: View {
    @EnvironmentObject var th: ThemeStore
    let icon: String
    let title: String
    let value: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(on ? .white : th.a)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(on ? th.a : th.a.opacity(0.12)))
                TText(title, size: 13, color: th.sub)
                TText(value, size: 18, weight: .semibold)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(th.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(th.line, lineWidth: 1))
        }
        .buttonStyle(PressStyle())
        .animation(pageSpring, value: on)
    }
}

struct ConnectionPage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool

    var body: some View {
        let link = ctrl.link
        VStack(spacing: 14) {
            Reveal(index: 0) {
                Card {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            TText(linkText(link, de), size: 20, weight: .bold)
                            if let n = ctrl.deviceName, link != .offline {
                                TText(n, size: 14, color: th.sub).lineLimit(1)
                            }
                            if link == .connecting && ctrl.reconnectAttempt > 0 {
                                TText(tr(de, "Retry ", "Versuch ") + "\(ctrl.reconnectAttempt)/\(MAX_RECONNECT)", size: 13, color: th.warn)
                            }
                        }
                        Spacer()
                        if link == .scanning { RadarPulse(color: th.a).transition(.scale.combined(with: .opacity)) }
                    }
                    switch link {
                    case .offline:
                        Btn(text: tr(de, "Search for scooter", "Scooter suchen"), icon: "magnifyingglass", kind: .primary) { ctrl.startScan() }
                    case .scanning:
                        Btn(text: tr(de, "Stop search", "Suche stoppen"), icon: "stop.fill") { ctrl.stopScan() }
                    default:
                        Btn(text: tr(de, "Disconnect", "Trennen"), icon: "xmark") { ctrl.disconnect() }
                    }
                    if let n = ctrl.notice {
                        NoticeBanner(ctrl: ctrl, de: de, notice: n).transition(slide)
                    }
                }
                .animation(pageSpring, value: link)
                .animation(pageSpring, value: ctrl.notice)
            }
            if link == .connected {
                Reveal(index: 1) {
                    if ctrl.needsModelPick || ctrl.connectedModel == nil {
                        Card(title: tr(de, "Which e-scooter is this?", "Welcher E-Roller ist das?")) {
                            TText(tr(de, "Pick your model once. The app remembers this Bluetooth device and shows the model next time.",
                                     "Wähle dein Modell einmal aus. Die App merkt sich dieses Bluetooth-Gerät und zeigt beim nächsten Mal das Modell an."),
                                  size: 13, color: th.sub)
                            ModelPicker(de: de, selectedId: ctrl.connectedModel?.id ?? ctrl.suggestedModel?.id,
                                        suggestedId: ctrl.suggestedModel?.id) { m in
                                withAnimation(pageSpring) { ctrl.assignModel(m) }
                            }
                        }
                    } else if let known = ctrl.connectedModel {
                        Card(title: tr(de, "Your e-scooter", "Dein E-Roller")) {
                            InfoRow(label: tr(de, "Model", "Modell"), value: modelLabel(known, de))
                            InfoRow(label: tr(de, "Speed range", "Tempobereich"), value: "\(known.minKmh)–\(topKmh(known, extended: ctrl.extendedRange)) km/h")
                            InfoRow(label: "Bluetooth", value: ctrl.deviceName ?? "")
                            Btn(text: tr(de, "Change model", "Modell ändern"), icon: "pencil") {
                                withAnimation(pageSpring) { ctrl.changeModel() }
                            }
                        }
                    }
                }
            }
            if (link == .scanning || link == .offline) && !ctrl.savedScooters.isEmpty {
                Reveal(index: 1) {
                    Card(title: tr(de, "My e-scooters", "Meine E-Roller")) {
                        ForEach(ctrl.savedScooters) { s in
                            SavedRow(s: s, de: de, onConnect: { ctrl.connectSaved(s) }, onForget: {
                                withAnimation(pageSpring) { ctrl.forgetScooter(s.deviceId) }
                            })
                            .transition(slide)
                        }
                    }
                    .animation(pageSpring, value: ctrl.savedScooters)
                }
            }
            if link == .scanning || link == .offline {
                Reveal(index: 2) {
                    Card(title: tr(de, "Devices", "Geräte")) {
                        if ctrl.devices.isEmpty {
                            TText(link == .scanning ? tr(de, "Looking for devices… the scooter must be on.", "Suche Geräte… der Scooter muss an sein.")
                                                    : tr(de, "No devices yet. Start a search.", "Noch keine Geräte. Starte eine Suche."),
                                  size: 14, color: th.sub)
                        }
                        ForEach(ctrl.devices) { d in
                            let saved = ctrl.savedFor(d.id)
                            DeviceRow(d: d, de: de, model: saved?.model ?? ScooterModels.guess(d.name), saved: saved != nil) {
                                ctrl.connect(d)
                            }
                            .transition(slide)
                        }
                    }
                    .animation(pageSpring, value: ctrl.devices)
                }
            }
            if link == .connected && ctrl.charChoices.count > 1 {
                Reveal(index: 3) {
                    Card(title: tr(de, "Write characteristic", "Schreib-Characteristic")) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(ctrl.charChoices) { c in
                                Btn(text: c.label, selected: c.key == ctrl.selectedCharKey) { ctrl.chooseChar(c.key) }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct NoticeBanner: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    let notice: Notice

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(th.warn)
                TText(noticeText(notice, ctrl.noticeCode, de), size: 14)
            }
            HStack(spacing: 8) {
                if notice == .btOff || notice == .noPermission {
                    Btn(text: tr(de, "Settings", "Einstellungen"), fill: false) { openSettings() }
                }
                Btn(text: "OK", fill: false) { withAnimation(pageSpring) { ctrl.notice = nil } }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(th.warn.opacity(0.12)))
    }
}

struct CopPage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool

    var body: some View {
        let active = ctrl.rideActive
        let moving = ctrl.isMoving
        let status: String = moving
            ? tr(de, "Moving", "In Bewegung")
            : tr(de, "Standing ", "Stillstand ") + "\(ctrl.idleSeconds) / \(ctrl.idleTimeoutSec) s"
        VStack(spacing: 14) {
            Reveal(index: 0) {
                Card {
                    HStack(spacing: 14) {
                        Image(systemName: "shield.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(active ? .white : th.a)
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(active ? th.a : th.a.opacity(0.12)))
                            .scaleEffect(active ? 1.06 : 1)
                        VStack(alignment: .leading, spacing: 3) {
                            TText(active ? tr(de, "Active", "Aktiv") : tr(de, "Off", "Aus"), size: 22, weight: .bold)
                            TText(tr(de, "Resets the limit when you stand still", "Setzt das Limit beim Stehenbleiben zurück"), size: 13, color: th.sub)
                        }
                    }
                    if active {
                        VStack(alignment: .leading, spacing: 10) {
                            TText(locText(ctrl.locState, de), size: 13, color: ctrl.locState == .active ? th.a : th.warn)
                            TText(status, size: 16, weight: .semibold)
                            IdleBar(progress: Double(ctrl.idleSeconds) / Double(max(ctrl.idleTimeoutSec, 1)), active: !moving)
                            TText("Position: " + ctrl.lastLocation, size: 12, color: th.sub)
                            if !ctrl.ready {
                                TText(tr(de, "Scooter not connected, the limit cannot be reset.", "Scooter nicht verbunden, das Limit kann nicht zurückgesetzt werden."),
                                      size: 13, color: th.warn)
                            }
                        }
                        .transition(slide)
                    }
                    Btn(text: active ? tr(de, "Stop Cop Mode", "Cop Mode beenden") : tr(de, "Start Cop Mode", "Cop Mode starten"),
                        icon: active ? "stop.fill" : "play.fill", kind: .primary) {
                        if active { ctrl.stopRide() } else { ctrl.startRide() }
                    }
                }
                .animation(pageSpring, value: active)
            }
            Reveal(index: 1) {
                Card(title: tr(de, "Idle time before reset", "Stillstand bis zum Reset")) {
                    ValueSlider(value: ctrl.idleTimeoutSec, minV: 1, maxV: 120, height: 50, tickStep: 0,
                                format: { "\($0) s" }, onCommit: { ctrl.setIdleTimeout($0) })
                }
            }
            Reveal(index: 2) {
                Card(title: tr(de, "Limit after reset", "Limit nach dem Reset")) {
                    ValueSlider(value: ctrl.autoResetKmh, minV: ctrl.model.minKmh, maxV: ctrl.maxKmh, height: 50, showBolt: true,
                                format: { "\($0) km/h" }, onCommit: { ctrl.setAutoReset($0) })
                }
            }
            Reveal(index: 3) {
                TText(tr(de, "GPS and Bluetooth speed detect movement. Cop Mode keeps running in the background (blue location indicator).",
                         "GPS und Bluetooth-Tempo erkennen Bewegung. Cop Mode läuft im Hintergrund weiter (blaues Standort-Symbol)."),
                      size: 13, color: th.sub)
                    .padding(.horizontal, 4)
            }
        }
    }
}

struct ModesPage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool

    var body: some View {
        VStack(spacing: 14) {
            Reveal(index: 0) {
                Card(title: tr(de, "Ride mode", "Fahrmodus")) {
                    CommandGrid(items: Commands.modes, enabled: ctrl.ready, selected: ctrl.lastMode) { ctrl.sendCmd($0) }
                }
            }
            if !ctrl.ready {
                Reveal(index: 1) {
                    TText(tr(de, "Connect to the scooter to send commands.", "Mit dem Scooter verbinden, um Befehle zu senden."), size: 13, color: th.sub)
                }
            }
        }
    }
}

struct ScooterPage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    @State private var advMode = 10

    var body: some View {
        VStack(spacing: 14) {
            Reveal(index: 0) {
                Card(title: tr(de, "Speed range", "Tempobereich")) {
                    Segmented(items: [SegItem(value: false, icon: nil, label: tr(de, "Model", "Modell") + " (\(ctrl.model.maxKmh))"),
                                      SegItem(value: true, icon: nil, label: tr(de, "Extended", "Erweitert") + " (\(EXTENDED_MAX_KMH))")],
                              selected: ctrl.extendedRange) { v in ctrl.setExtendedRange(v) }
                    TText(ctrl.extendedRange
                          ? tr(de, "Limit, Cop Mode and km/h codes go up to \(EXTENDED_MAX_KMH) km/h. How fast the scooter really gets depends on motor, battery and firmware. Brakes and tyres are built for much lower speeds.",
                               "Limit, Cop Mode und km/h-Codes gehen bis \(EXTENDED_MAX_KMH) km/h. Wie schnell der Roller wirklich wird, hängt von Motor, Akku und Firmware ab. Bremsen und Reifen sind für deutlich weniger ausgelegt.")
                          : tr(de, "Uses the range of your model (\(ctrl.model.minKmh)–\(ctrl.model.maxKmh) km/h).",
                               "Nutzt den Bereich deines Modells (\(ctrl.model.minKmh)–\(ctrl.model.maxKmh) km/h)."),
                          size: 13, color: ctrl.extendedRange ? th.warn : th.sub)
                }
                .animation(pageSpring, value: ctrl.extendedRange)
            }
            Reveal(index: 1) {
                Card(title: "Bluetooth") {
                    CommandGrid(items: Commands.bluetooth, enabled: ctrl.ready, selected: nil) { ctrl.sendCmd($0) }
                }
            }
            Reveal(index: 2) {
                Card(title: tr(de, "Advanced mode (experimental)", "Advanced-Modus (Experiment)")) {
                    TText(tr(de, "Sends a raw mode value 1–254 (D706A3…). Modes 0–3 are Eco/Normal/Sport/Dev; higher values are undocumented — nobody knows what they do. Try with the scooter on a stand, wheel in the air.",
                             "Sendet einen rohen Mode-Wert 1–254 (D706A3…). 0–3 sind Eco/Normal/Sport/Dev; höhere Werte sind undokumentiert — keiner weiß, was sie tun. Teste mit aufgebocktem Roller, Rad in der Luft."),
                          size: 13, color: th.sub)
                    ValueSlider(value: advMode, minV: 1, maxV: 254, enabled: ctrl.ready, height: 50, tickStep: 0,
                                format: { "Mode \($0)" }, onCommit: { advMode = $0 })
                    Btn(text: tr(de, "Send mode", "Mode senden") + " \(advMode)", icon: "paperplane.fill", kind: .primary, enabled: ctrl.ready) {
                        ctrl.sendAdvancedMode(advMode)
                    }
                    TText(tr(de, "After trying a mode, set your speed limit again and check if it holds above 30.",
                             "Nach einem Mode das Tempolimit neu setzen und prüfen, ob es über 30 hält."),
                          size: 12, color: th.sub)
                }
            }
            Reveal(index: 3) {
                Card(title: tr(de, "Lock", "Schloss") + " · " + modelLabel(ctrl.model, de)) {
                    TText(tr(de, "Two variants. If one does nothing, use the other — your scooter only reacts to one.",
                             "Zwei Varianten. Wenn eine nichts tut, nimm die andere — dein Roller reagiert nur auf eine."),
                          size: 13, color: th.sub)
                    CommandGrid(items: Commands.lockA, enabled: ctrl.ready, selected: nil) { ctrl.sendCmd($0) }
                    CommandGrid(items: Commands.lockB, enabled: ctrl.ready, selected: nil) { ctrl.sendCmd($0) }
                }
            }
        }
    }
}

struct SourcePage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    @State private var saved = false
    @State private var voltFound: [ValueCandidate]? = nil
    @State private var curFound: [ValueCandidate]? = nil

    var body: some View {
        VStack(spacing: 14) {
            Reveal(index: 0) {
                Card {
                    TText(tr(de, "Where the speed sits in the scooter's data frames: command byte (hex), position in the frame, 1 or 2 bytes, divisor for km/h.",
                             "Wo das Tempo in den Datenframes des Scooters steckt: Befehlsbyte (Hex), Position im Frame, 1 oder 2 Bytes, Teiler für km/h."),
                          size: 13, color: th.sub)
                    HStack(spacing: 10) {
                        Field(label: "CMD (hex)", text: $ctrl.speedCmd)
                        Field(label: "Offset", text: $ctrl.speedOffset, keyboard: .numberPad)
                    }
                    HStack(spacing: 10) {
                        Field(label: "Bytes (1/2)", text: $ctrl.speedBytes, keyboard: .numberPad)
                        Field(label: tr(de, "Divisor", "Teiler"), text: $ctrl.speedDiv, keyboard: .decimalPad)
                    }
                    InfoRow(label: tr(de, "Decoded now", "Aktuell gelesen"), value: (ctrl.speedKmh.map(fmt1) ?? "--") + " km/h")
                    saveButton
                }
            }
            Reveal(index: 1) {
                Card(title: tr(de, "Voltage (V)", "Spannung (V)")) {
                    TText(tr(de, "Leave CMD empty to switch it off. Value = raw / divisor.", "CMD leer lassen zum Abschalten. Wert = Rohwert / Teiler."),
                          size: 13, color: th.sub)
                    HStack(spacing: 10) {
                        Field(label: "CMD (hex)", text: $ctrl.voltCmd)
                        Field(label: "Offset", text: $ctrl.voltOffset, keyboard: .numberPad)
                    }
                    HStack(spacing: 10) {
                        Field(label: "Bytes (1/2)", text: $ctrl.voltBytes, keyboard: .numberPad)
                        Field(label: tr(de, "Divisor", "Teiler"), text: $ctrl.voltDiv, keyboard: .decimalPad)
                    }
                    InfoRow(label: tr(de, "Read now", "Aktuell gelesen"), value: TelemetryFormatter.voltage(ctrl.telemetry))
                    TText(tr(de, "Connect, wait a few seconds with the scooter switched on, then search. Pick the value that matches your battery (about 36–42 V for 36 V, 44–54 V for 48 V).",
                             "Verbinden, ein paar Sekunden mit eingeschaltetem Roller warten, dann suchen. Nimm den Wert, der zu deinem Akku passt (ca. 36–42 V bei 36 V, 44–54 V bei 48 V)."),
                          size: 12, color: th.sub)
                    Btn(text: tr(de, "Find voltage automatically", "Spannung automatisch finden"), icon: "sparkle.magnifyingglass",
                        enabled: ctrl.link == .connected) {
                        withAnimation(pageSpring) { voltFound = ctrl.voltageCandidates() }
                    }
                    if let list = voltFound {
                        CandidateList(de: de, list: list, unit: "V", frameCount: ctrl.recentFrameCount) { c in
                            ctrl.applyVoltage(c)
                            withAnimation(pageSpring) {
                                voltFound = nil
                                saved = true
                            }
                        }
                        .transition(slide)
                    }
                }
            }
            Reveal(index: 2) {
                Card(title: tr(de, "Current (A)", "Strom (A)")) {
                    HStack(spacing: 10) {
                        Field(label: "CMD (hex)", text: $ctrl.curCmd)
                        Field(label: "Offset", text: $ctrl.curOffset, keyboard: .numberPad)
                    }
                    HStack(spacing: 10) {
                        Field(label: "Bytes (1/2)", text: $ctrl.curBytes, keyboard: .numberPad)
                        Field(label: tr(de, "Divisor", "Teiler"), text: $ctrl.curDiv, keyboard: .decimalPad)
                    }
                    Segmented(items: [SegItem(value: true, icon: nil, label: tr(de, "Signed (±)", "Mit Vorzeichen (±)")),
                                      SegItem(value: false, icon: nil, label: tr(de, "Unsigned", "Ohne Vorzeichen"))],
                              selected: ctrl.curSigned) { v in ctrl.curSigned = v }
                    InfoRow(label: tr(de, "Read now", "Aktuell gelesen"), value: TelemetryFormatter.current(ctrl.telemetry))
                    InfoRow(label: tr(de, "Power (V × A)", "Leistung (V × A)"), value: TelemetryFormatter.power(ctrl.telemetry))
                    TText(tr(de, "Current only shows up while it changes: put the scooter on its stand (wheel in the air), give some throttle for a few seconds, then search.",
                             "Strom erkennt man nur, wenn er sich ändert: Roller aufbocken (Rad in der Luft), ein paar Sekunden Gas geben, dann suchen."),
                          size: 12, color: th.sub)
                    Btn(text: tr(de, "Find current automatically", "Strom automatisch finden"), icon: "sparkle.magnifyingglass",
                        enabled: ctrl.link == .connected) {
                        withAnimation(pageSpring) { curFound = ctrl.currentCandidates() }
                    }
                    if let list = curFound {
                        CandidateList(de: de, list: list, unit: "A", frameCount: ctrl.recentFrameCount) { c in
                            ctrl.applyCurrent(c)
                            withAnimation(pageSpring) {
                                curFound = nil
                                saved = true
                            }
                        }
                        .transition(slide)
                    }
                    saveButton
                }
            }
            Reveal(index: 3) {
                Card(title: tr(de, "Battery (%)", "Akku (%)")) {
                    TText(tr(de, "One byte, value is the charge in percent. Leave CMD empty to switch it off.",
                             "Ein Byte, der Wert ist direkt der Ladestand in Prozent. CMD leer lassen zum Abschalten."),
                          size: 13, color: th.sub)
                    HStack(spacing: 10) {
                        Field(label: "CMD (hex)", text: $ctrl.batCmd)
                        Field(label: "Offset", text: $ctrl.batOffset, keyboard: .numberPad)
                    }
                    InfoRow(label: tr(de, "Read now", "Aktuell gelesen"), value: TelemetryFormatter.battery(ctrl.telemetry))
                    saveButton
                }
            }
            Reveal(index: 4) {
                Card(title: tr(de, "Test data", "Testdaten")) {
                    TText(tr(de, "Shows simulated voltage, current and battery so you can test the display without a scooter.",
                             "Zeigt simulierte Spannung, Strom und Akku, damit du die Anzeige ohne Scooter testen kannst."),
                          size: 13, color: th.sub)
                    Segmented(items: [SegItem(value: false, icon: nil, label: tr(de, "Off", "Aus")),
                                      SegItem(value: true, icon: nil, label: tr(de, "On", "An"))],
                              selected: ctrl.demoTelemetry) { v in ctrl.setDemo(v) }
                }
            }
        }
        .onChange(of: sourceKey) { _ in saved = false }
    }

    private var sourceKey: String {
        [ctrl.speedCmd, ctrl.speedOffset, ctrl.speedBytes, ctrl.speedDiv,
         ctrl.voltCmd, ctrl.voltOffset, ctrl.voltBytes, ctrl.voltDiv,
         ctrl.curCmd, ctrl.curOffset, ctrl.curBytes, ctrl.curDiv, ctrl.curSigned ? "1" : "0",
         ctrl.batCmd, ctrl.batOffset].joined(separator: "|")
    }

    private var saveButton: some View {
        Btn(text: saved ? tr(de, "Saved", "Gespeichert") : tr(de, "Save", "Speichern"), icon: saved ? "checkmark" : nil, kind: .primary) {
            ctrl.saveSpeedSource()
            withAnimation(pageSpring) { saved = true }
        }
    }
}

struct FramesPage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool

    var body: some View {
        Reveal(index: 0) {
            Card(title: tr(de, "Received frames", "Empfangene Frames") + " (\(ctrl.frames.count))") {
                if ctrl.frames.isEmpty {
                    TText(tr(de, "No frames received yet.", "Noch keine Frames empfangen."), size: 14, color: th.sub)
                }
                ForEach(ctrl.frames.keys.sorted(), id: \.self) { k in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            TText("CMD " + String(format: "%02X", k), size: 14, weight: .semibold, color: th.a)
                            Spacer()
                            TText("×\(ctrl.frames[k]?.count ?? 0)", size: 12, color: th.sub)
                        }
                        Text(spacedHex(ctrl.frames[k]?.hex ?? "")).font(mono(12)).foregroundColor(th.text)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(th.raised))
                }
            }
        }
    }
}

struct HexPage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    @State private var text = ""
    @State private var result: Bool? = nil

    var body: some View {
        Reveal(index: 0) {
            Card {
                TText(tr(de, "Complete frame including checksum, e.g. D706A30001AA. Spaces are fine.",
                         "Kompletter Frame mit Prüfsumme, z. B. D706A30001AA. Leerzeichen sind erlaubt."),
                      size: 13, color: th.sub)
                Field(label: "Hex", text: $text)
                Btn(text: tr(de, "Send", "Senden"), icon: "paperplane.fill", kind: .primary,
                    enabled: ctrl.ready && !text.trimmingCharacters(in: .whitespaces).isEmpty) {
                    withAnimation(pageSpring) { result = ctrl.sendHex(text) }
                }
                if let ok = result {
                    TText(ok ? tr(de, "Sent", "Gesendet") : tr(de, "Invalid hex", "Ungültiger Hex"), size: 14, weight: .medium, color: ok ? th.a : th.warn)
                        .transition(slide)
                }
            }
        }
        .onChange(of: text) { _ in result = nil }
    }
}

struct LogPage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    @State private var sentOnly = true

    var body: some View {
        let lines = sentOnly ? ctrl.txLines : ctrl.logLines
        Reveal(index: 0) {
            Card {
                Segmented(items: [SegItem(value: true, icon: nil, label: tr(de, "Sent", "Gesendet")),
                                  SegItem(value: false, icon: nil, label: tr(de, "All", "Alles"))],
                          selected: sentOnly) { v in sentOnly = v }
                HStack {
                    Caption("\(lines.count) " + tr(de, "entries", "Einträge"))
                    Spacer()
                    Btn(text: tr(de, "Clear", "Leeren"), enabled: !ctrl.logLines.isEmpty, fill: false) { ctrl.clearLog() }
                }
                if lines.isEmpty {
                    TText(sentOnly ? tr(de, "No commands sent yet.", "Noch keine Befehle gesendet.")
                                   : tr(de, "Log is empty.", "Log ist leer."),
                          size: 14, color: th.sub)
                }
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(lines.prefix(80).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(mono(11))
                            .foregroundColor(line.contains("ERR") ? th.warn : (line.contains("TX") ? th.a : th.sub))
                    }
                }
            }
        }
    }
}

struct DesignPage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool

    var body: some View {
        VStack(spacing: 14) {
            Reveal(index: 0) {
                Card(title: tr(de, "Color", "Farbe")) {
                    HStack(spacing: 10) {
                        ForEach(Accent.allCases) { ac in
                            Button {
                                Haptics.tick()
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { th.accent = ac }
                            } label: {
                                VStack(spacing: 8) {
                                    ZStack {
                                        Circle().fill(ac.color).frame(width: 44, height: 44)
                                        if th.accent == ac {
                                            Circle().stroke(ac.color, lineWidth: 2.5).frame(width: 56, height: 56)
                                                .transition(.scale.combined(with: .opacity))
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 16, weight: .bold))
                                                .foregroundColor(.white)
                                                .transition(.scale)
                                        }
                                    }
                                    .frame(width: 60, height: 60)
                                    TText(ac.name(de), size: 13, weight: th.accent == ac ? .semibold : .regular, color: th.accent == ac ? th.text : th.sub)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                }
            }
            Reveal(index: 1) {
                Card(title: tr(de, "Appearance", "Darstellung")) {
                    Segmented(items: [SegItem(value: false, icon: "sun.max.fill", label: tr(de, "Light", "Hell")),
                                      SegItem(value: true, icon: "moon.fill", label: tr(de, "Dark", "Dunkel"))],
                              selected: th.dark) { v in
                        withAnimation(.easeInOut(duration: 0.4)) { th.dark = v }
                    }
                }
            }
            Reveal(index: 2) {
                Card(title: tr(de, "Language", "Sprache")) {
                    Segmented(items: [SegItem(value: true, icon: "character.bubble", label: "Deutsch"),
                                      SegItem(value: false, icon: "globe", label: "English")],
                              selected: de) { v in
                        if v != ctrl.de { ctrl.toggleLang() }
                    }
                }
            }
        }
    }
}

struct CreditsPage: View {
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    @State private var shown = false

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return v + " (" + b + ")"
    }

    var body: some View {
        VStack(spacing: 14) {
            Card {
                VStack(spacing: 14) {
                    ZStack {
                        Circle().fill(th.a.opacity(0.12)).frame(width: 128, height: 128)
                            .scaleEffect(shown ? 1 : 0.4)
                        Circle().fill(th.a).frame(width: 90, height: 90)
                        Text("tA")
                            .font(.system(size: 36, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                    }
                    .scaleEffect(shown ? 1 : 0.5)
                    .rotationEffect(.degrees(shown ? 0 : -25))
                    TText("tec-Ali", size: 32, weight: .bold)
                    TText(tr(de, "Design & development", "Design & Entwicklung"), size: 15, color: th.sub)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .opacity(shown ? 1 : 0)
            }
            Reveal(index: 1) {
                Card(title: "App") {
                    InfoRow(label: "Name", value: "Scooter Control")
                    InfoRow(label: "Version", value: version)
                    InfoRow(label: tr(de, "Made by", "Erstellt von"), value: "tec-Ali")
                }
            }
            Reveal(index: 2) {
                TText("© 2026 tec-Ali", size: 13, color: th.sub)
            }
        }
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.62)) { shown = true } }
    }
}
