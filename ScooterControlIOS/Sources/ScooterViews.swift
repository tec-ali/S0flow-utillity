import SwiftUI
import UIKit

private let rowSlide = AnyTransition.opacity.combined(with: .move(edge: .top))

/// Gefundenes Bluetooth-Gerät. Gemerkte Roller zeigen direkt ihr Modell statt nur des Bluetooth-Namens.
struct DeviceRow: View {
    @EnvironmentObject var th: ThemeStore
    let d: FoundDevice
    let de: Bool
    let model: ScooterModel?
    let saved: Bool
    let action: () -> Void

    var body: some View {
        let btName = d.name ?? tr(de, "Unnamed", "Ohne Name")
        let shortId = String(d.id.uuidString.prefix(13))
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if let m = model, saved {
                        HStack(spacing: 8) {
                            TText(modelLabel(m, de), size: 16, weight: .semibold, color: th.a).lineLimit(1)
                            Badge(text: tr(de, "Mine", "Meiner"))
                        }
                        TText(btName + " · " + shortId, size: 12, color: th.sub).lineLimit(1)
                    } else {
                        TText(btName, size: 16, weight: .semibold).lineLimit(1)
                        TText(model.map { tr(de, "Maybe ", "Vermutlich ") + modelLabel($0, de) + " · " + shortId } ?? shortId,
                              size: 12, color: th.sub)
                            .lineLimit(1)
                    }
                }
                Spacer()
                TText("\(d.rssi) dBm", size: 12, color: th.sub)
                SignalBars(rssi: d.rssi)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(saved ? th.a.opacity(0.10) : th.raised))
        }
        .buttonStyle(PressStyle())
    }
}

struct Badge: View {
    @EnvironmentObject var th: ThemeStore
    let text: String

    var body: some View {
        Text(text)
            .font(sf(11, .semibold))
            .foregroundColor(th.a)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(th.a.opacity(0.15)))
    }
}

struct SavedRow: View {
    @EnvironmentObject var th: ThemeStore
    let s: SavedScooter
    let de: Bool
    let onConnect: () -> Void
    let onForget: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                TText(modelLabel(s.model, de), size: 16, weight: .semibold).lineLimit(1)
                TText((s.btName.map { $0 + " · " } ?? "") + s.shortId, size: 12, color: th.sub).lineLimit(1)
            }
            Spacer()
            Btn(text: tr(de, "Connect", "Verbinden"), kind: .primary, fill: false, action: onConnect)
            Button {
                Haptics.tap()
                onForget()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(th.sub)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(PressStyle())
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(th.raised))
    }
}

/// Auswahl aller bekannten E-Roller-Modelle, zwei pro Zeile.
struct ModelPicker: View {
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    let selectedId: String?
    let suggestedId: String?
    let onPick: (ScooterModel) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let s = ScooterModels.byId(suggestedId) {
                TText(tr(de, "Suggestion from the Bluetooth name: ", "Vorschlag anhand des Bluetooth-Namens: ") + modelLabel(s, de),
                      size: 13, color: th.a)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(ScooterModels.all) { m in
                    Btn(text: modelLabel(m, de), selected: m.id == selectedId) { onPick(m) }
                }
            }
        }
    }
}

/// Akku & Leistung: Spannung, Strom und Watt (= Volt × Ampere), live aktualisiert.
struct TelemetryCard: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool

    var body: some View {
        let t = ctrl.telemetry
        Card(title: tr(de, "Battery & power", "Akku & Leistung") + (ctrl.demoTelemetry ? " · DEMO" : "")) {
            BatteryBar(de: de, pct: t.batteryPct)
            HStack(spacing: 10) {
                TeleTile(label: tr(de, "Voltage", "Spannung"), value: TelemetryFormatter.voltage(t))
                TeleTile(label: tr(de, "Current", "Strom"), value: TelemetryFormatter.current(t))
                TeleTile(label: tr(de, "Power", "Leistung"), value: TelemetryFormatter.power(t))
            }
            if ctrl.voltCmd.trimmingCharacters(in: .whitespaces).isEmpty
                && ctrl.curCmd.trimmingCharacters(in: .whitespaces).isEmpty
                && !ctrl.demoTelemetry {
                TText(tr(de, "Set up voltage and current under Data sources.", "Spannung und Strom unter Datenquellen einrichten."),
                      size: 12, color: th.sub)
            }
        }
    }
}

/// Akkustand als Zahl und Balken; Farbe wechselt bei wenig Ladung.
struct BatteryBar: View {
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    let pct: Int?

    private var icon: String {
        guard let p = pct else { return "battery.0" }
        if p >= 88 { return "battery.100" }
        if p >= 63 { return "battery.75" }
        if p >= 38 { return "battery.50" }
        if p >= 13 { return "battery.25" }
        return "battery.0"
    }

    var body: some View {
        let frac = Double(pct ?? 0) / 100
        let low = (pct ?? 100) <= 15
        let color = pct == nil ? th.sub : (low ? th.warn : th.a)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(color)
                TText(tr(de, "Battery", "Akku"), size: 14, color: th.sub)
                Spacer()
                Text(TelemetryFormatter.battery(ScooterTelemetry(batteryPct: pct)))
                    .font(sf(22, .bold).monospacedDigit())
                    .foregroundColor(pct == nil ? th.sub : th.text)
                    .contentTransition(.numericText())
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(th.raised)
                    Capsule().fill(color).frame(width: max(0, g.size.width * frac))
                }
            }
            .frame(height: 10)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: pct)
    }
}

struct TeleTile: View {
    @EnvironmentObject var th: ThemeStore
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 4) {
            TText(label, size: 12, color: th.sub).lineLimit(1)
            Text(value)
                .font(sf(18, .bold).monospacedDigit())
                .foregroundColor(th.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.15), value: value)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(th.raised))
    }
}

/// Alle km/h-Codes je Modell: antippen kopiert den Frame, Senden setzt das Limit am verbundenen Roller.
struct CodesPage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    @State private var viewId: String? = nil
    @State private var copied: Int? = nil

    var body: some View {
        let view = ScooterModels.byId(viewId) ?? ctrl.model
        let active = view.id == ctrl.model.id
        VStack(spacing: 14) {
            Reveal(index: 0) {
                Card(title: tr(de, "Model", "Modell")) {
                    ModelPicker(de: de, selectedId: view.id, suggestedId: nil) { m in
                        withAnimation(pageSpring) {
                            viewId = m.id
                            copied = nil
                        }
                    }
                }
            }
            Reveal(index: 1) {
                Card(title: "km/h-Codes · " + modelLabel(view, de) + " (\(view.minKmh)–\(topKmh(view, extended: ctrl.extendedRange)) km/h)") {
                    TText(active
                          ? tr(de, "Tap a code to copy it. Send sets the limit on the connected scooter.",
                               "Code antippen zum Kopieren. Senden setzt das Limit am verbundenen Roller.")
                          : tr(de, "Viewing only. Sending works for the model of your connected scooter.",
                               "Nur Ansicht. Senden geht für das Modell deines verbundenen Rollers."),
                          size: 13, color: th.sub)
                    ForEach(speedCodes(view, extended: ctrl.extendedRange)) { c in
                        HStack(spacing: 10) {
                            TText("\(c.kmh) km/h", size: 15, weight: .semibold)
                                .frame(width: 70, alignment: .leading)
                            Button {
                                UIPasteboard.general.string = c.hex
                                Haptics.tick()
                                withAnimation(pageSpring) { copied = c.kmh }
                            } label: {
                                HStack(spacing: 6) {
                                    Text(spacedHex(c.hex))
                                        .font(mono(13))
                                        .foregroundColor(th.text)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                    if copied == c.kmh {
                                        Image(systemName: "doc.on.doc.fill")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(th.a)
                                            .transition(.scale.combined(with: .opacity))
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                            Btn(text: tr(de, "Send", "Senden"), enabled: active && ctrl.ready, fill: false) {
                                ctrl.setSpeedLimit(c.kmh)
                            }
                        }
                        .padding(.leading, 12)
                        .padding(.trailing, 6)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(active && ctrl.lastSentLimit == c.kmh ? th.a.opacity(0.12) : th.raised))
                        .transition(rowSlide)
                    }
                }
                .animation(pageSpring, value: view.id)
            }
        }
    }
}

/// Treffer der automatischen Suche: Wert, Schwankung und Fundort, mit Übernehmen-Knopf.
struct CandidateList: View {
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    let list: [ValueCandidate]
    let unit: String
    let frameCount: Int
    let onApply: (ValueCandidate) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if frameCount < 3 {
                TText(tr(de, "Not enough data yet. Wait a few seconds while connected and try again.",
                         "Noch zu wenig Daten. Ein paar Sekunden verbunden bleiben und nochmal suchen."),
                      size: 13, color: th.warn)
            } else if list.isEmpty {
                TText(tr(de, "Nothing found. Check Live Frames whether the scooter sends data, or enter the values by hand.",
                         "Nichts gefunden. Prüfe unter Live Frames, ob der Roller Daten sendet, oder trage die Werte von Hand ein."),
                      size: 13, color: th.warn)
            } else {
                TText(tr(de, "\(list.count) found. Tap the one that fits:", "\(list.count) gefunden. Tippe den passenden an:"),
                      size: 13, color: th.sub)
                ForEach(list.prefix(12)) { c in
                    Button {
                        Haptics.tap()
                        onApply(c)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fmt1(c.value) + " " + unit)
                                    .font(sf(17, .bold).monospacedDigit())
                                    .foregroundColor(th.text)
                                TText("CMD \(c.cmdHex) · Offset \(c.offset) · \(c.bytes) Byte · ÷\(c.divText)", size: 12, color: th.sub)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                TText(fmt1(c.minValue) + " … " + fmt1(c.maxValue) + " " + unit, size: 11, color: th.sub)
                            }
                            Spacer()
                            TText(tr(de, "Use", "Übernehmen"), size: 14, weight: .semibold, color: th.a)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(th.raised))
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }
}
