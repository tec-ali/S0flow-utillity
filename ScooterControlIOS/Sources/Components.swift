import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

enum Accent: String, CaseIterable, Identifiable {
    case blue, red, green
    var id: String { rawValue }

    var color: Color {
        switch self {
        case .blue: return Color(hex: 0x2F7CF6)
        case .red: return Color(hex: 0xE5484D)
        case .green: return Color(hex: 0x2FA36B)
        }
    }

    func name(_ de: Bool) -> String {
        switch self {
        case .blue: return tr(de, "Blue", "Blau")
        case .red: return tr(de, "Red", "Rot")
        case .green: return tr(de, "Green", "Grün")
        }
    }
}

/// Farbthema und Hell/Dunkel-Modus, wird gespeichert.
final class ThemeStore: ObservableObject {
    @Published var accent: Accent { didSet { UserDefaults.standard.set(accent.rawValue, forKey: "accent") } }
    @Published var dark: Bool { didSet { UserDefaults.standard.set(dark, forKey: "dark") } }

    init() {
        let d = UserDefaults.standard
        _accent = Published(initialValue: Accent(rawValue: d.string(forKey: "accent") ?? "") ?? .blue)
        _dark = Published(initialValue: d.object(forKey: "dark") as? Bool ?? true)
    }

    var a: Color { accent.color }
    var bg: Color { dark ? Color(hex: 0x0E0F12) : Color(hex: 0xF2F2F5) }
    var card: Color { dark ? Color(hex: 0x17191D) : Color.white }
    var raised: Color { dark ? Color(hex: 0x23262C) : Color(hex: 0xECEDF0) }
    var text: Color { dark ? Color(hex: 0xF2F3F5) : Color(hex: 0x15171C) }
    var sub: Color { dark ? Color(hex: 0x8E949E) : Color(hex: 0x6B7079) }
    var line: Color { dark ? Color.white.opacity(0.07) : Color.black.opacity(0.07) }
    let warn = Color(hex: 0xF0A020)
}

let GAUGE_MAX = 35.0

func sf(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
func mono(_ size: CGFloat, _ bold: Bool = false) -> Font { .system(size: size, weight: bold ? .bold : .regular, design: .monospaced) }
func tr(_ de: Bool, _ en: String, _ deText: String) -> String { de ? deText : en }
func fmt1(_ v: Double) -> String { String(format: "%.1f", v) }

let pageSpring = Animation.spring(response: 0.42, dampingFraction: 0.86)

@MainActor
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func tick() { UISelectionFeedbackGenerator().selectionChanged() }
}

struct TText: View {
    @EnvironmentObject var th: ThemeStore
    let text: String
    let size: CGFloat
    let weight: Font.Weight
    let color: Color?

    init(_ text: String, size: CGFloat = 15, weight: Font.Weight = .regular, color: Color? = nil) {
        self.text = text
        self.size = size
        self.weight = weight
        self.color = color
    }

    var body: some View {
        Text(text).font(sf(size, weight)).foregroundColor(color ?? th.text)
    }
}

struct Caption: View {
    @EnvironmentObject var th: ThemeStore
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(sf(12, .semibold)).tracking(0.6).foregroundColor(th.sub)
    }
}

struct Card<Content: View>: View {
    @EnvironmentObject var th: ThemeStore
    var title: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let t = title { Caption(t) }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(th.card))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(th.line, lineWidth: 1))
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

enum BtnKind { case primary, secondary }

struct BtnStyle: ButtonStyle {
    let th: ThemeStore
    let kind: BtnKind
    let selected: Bool
    let enabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        let p = configuration.isPressed
        let filled = kind == .primary || selected
        return configuration.label
            .font(sf(15, .semibold))
            .foregroundColor(filled ? .white : th.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(filled ? th.a : th.raised))
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(p ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: p)
            .animation(.easeInOut(duration: 0.2), value: selected)
    }
}

struct Btn: View {
    @EnvironmentObject var th: ThemeStore
    let text: String
    var icon: String? = nil
    var kind: BtnKind = .secondary
    var selected = false
    var enabled = true
    var fill = true
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 8) {
                if let i = icon { Image(systemName: i) }
                Text(text).lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: fill ? .infinity : nil)
        }
        .buttonStyle(BtnStyle(th: th, kind: kind, selected: selected, enabled: enabled))
        .disabled(!enabled)
    }
}

struct CommandGrid: View {
    let items: [Cmd]
    let enabled: Bool
    let selected: String?
    let onCmd: (Cmd) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(items) { c in
                Btn(text: c.name, selected: c.name == selected, enabled: enabled) { onCmd(c) }
            }
        }
    }
}

struct SegItem<T: Hashable>: Identifiable {
    let value: T
    let icon: String?
    let label: String
    var id: T { value }
}

/// Umschalter mit gleitender Markierung.
struct Segmented<T: Hashable>: View {
    @EnvironmentObject var th: ThemeStore
    let items: [SegItem<T>]
    let selected: T
    let pick: (T) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items) { item in
                Button {
                    Haptics.tick()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { pick(item.value) }
                } label: {
                    HStack(spacing: 6) {
                        if let i = item.icon { Image(systemName: i) }
                        Text(item.label).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .font(sf(15, .semibold))
                    .foregroundColor(selected == item.value ? .white : th.text)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background {
                        if selected == item.value {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(th.a)
                                .matchedGeometryEffect(id: "seg", in: ns)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(th.raised))
    }
}

struct StatusDot: View {
    let color: Color
    let pulsing: Bool

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let a = pulsing ? 0.625 + 0.375 * cos(t * .pi / 0.9) : 1.0
            Circle().fill(color).frame(width: 10, height: 10).opacity(a)
        }
        .frame(width: 10, height: 10)
    }
}

struct RadarPulse: View {
    let color: Color

    var body: some View {
        TimelineView(.animation) { ctx in
            let phase = CGFloat(ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8)
            Canvas { g, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let maxR = min(size.width, size.height) / 2
                for i in 0..<3 {
                    let ph = (phase + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
                    let r = maxR * ph
                    let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
                    g.stroke(Path(ellipseIn: rect), with: .color(color.opacity(Double((1 - ph) * 0.7))), lineWidth: 1.5)
                }
                g.fill(Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)), with: .color(color))
            }
        }
        .frame(width: 40, height: 40)
    }
}

struct SignalBars: View {
    @EnvironmentObject var th: ThemeStore
    let rssi: Int

    var body: some View {
        let level = rssi >= -60 ? 4 : (rssi >= -70 ? 3 : (rssi >= -82 ? 2 : 1))
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < level ? th.a : th.raised)
                    .frame(width: 3, height: 5 + CGFloat(i) * 3)
            }
        }
    }
}

struct IdleBar: View {
    @EnvironmentObject var th: ThemeStore
    let progress: Double
    let active: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(th.raised)
                Capsule()
                    .fill(active ? th.a : th.sub)
                    .frame(width: geo.size.width * CGFloat(min(max(progress, 0), 1)))
            }
        }
        .frame(height: 6)
        .animation(.linear(duration: 0.9), value: progress)
    }
}

struct Field: View {
    @EnvironmentObject var th: ThemeStore
    let label: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TText(label, size: 12, weight: .medium, color: th.sub)
            TextField("", text: $text)
                .font(.system(size: 16, design: .monospaced))
                .foregroundColor(th.text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($focused)
                .tint(th.a)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(th.raised))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(focused ? th.a : Color.clear, lineWidth: 1.5))
                .animation(.easeInOut(duration: 0.15), value: focused)
        }
    }
}

/// Wisch-Slider: wischen oder tippen, beim Loslassen wird der Wert übernommen.
struct ValueSlider: View {
    @EnvironmentObject var th: ThemeStore
    let value: Int
    let minV: Int
    let maxV: Int
    var enabled = true
    var height: CGFloat = 60
    var tickStep = 1
    var showBolt = false
    let format: (Int) -> String
    let onCommit: (Int) -> Void
    @State private var draft: Int? = nil

    var body: some View {
        let shown = draft ?? value
        let span = CGFloat(max(maxV - minV, 1))
        let frac = CGFloat(shown - minV) / span
        GeometryReader { geo in
            let w = geo.size.width
            let fillW = max(0, min(w, w * frac))
            ZStack(alignment: .leading) {
                Rectangle().fill(th.raised)
                Rectangle().fill(th.a.opacity(0.85)).frame(width: fillW)
                if tickStep > 0 {
                    ForEach(Array(stride(from: minV, through: maxV, by: tickStep)), id: \.self) { i in
                        let x = w * CGFloat(i - minV) / span
                        Rectangle()
                            .fill(x <= fillW ? Color.white.opacity(0.45) : th.sub.opacity(0.35))
                            .frame(width: 1, height: height * 0.14)
                            .position(x: x, y: height * 0.84)
                    }
                }
                Capsule().fill(Color.white).frame(width: 4, height: height * 0.5).offset(x: max(fillW - 8, 4))
                HStack {
                    if showBolt {
                        Image(systemName: "bolt.fill").foregroundColor(frac > 0.08 ? .white : th.a)
                    }
                    Spacer()
                    Text(format(shown))
                        .font(.system(size: height >= 56 ? 19 : 15, weight: .bold).monospacedDigit())
                        .foregroundColor(frac > 0.85 ? .white : th.text)
                }
                .padding(.horizontal, 18)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        guard enabled else { return }
                        let v = valueAt(g.location.x, w)
                        if v != draft {
                            draft = v
                            Haptics.tick()
                        }
                    }
                    .onEnded { g in
                        guard enabled else { return }
                        let v = valueAt(g.location.x, w)
                        draft = nil
                        onCommit(v)
                    }
            )
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(enabled ? 1 : 0.45)
        .animation(draft == nil ? Animation.spring(response: 0.35, dampingFraction: 0.75) : nil, value: shown)
    }

    private func valueAt(_ x: CGFloat, _ w: CGFloat) -> Int {
        let f = min(max(x / max(w, 1), 0), 1)
        let v = Int((CGFloat(minV) + f * CGFloat(maxV - minV)).rounded())
        return clampInt(v, minV, maxV)
    }
}

/// Tacho: Zeichnung und Animation unverändert, nur die Farben kommen aus dem Thema.
struct SpeedGauge: View {
    @EnvironmentObject var th: ThemeStore
    let speed: Double?
    let limit: Int
    let live: Bool
    var gaugeMax: Double = GAUGE_MAX
    private let radius: CGFloat = 108

    var body: some View {
        let frac = min(max((speed ?? 0) / gaugeMax, 0), 1)
        let over = speed != nil && (speed ?? 0) > Double(limit) + 0.5
        let arc = over ? th.warn : th.a
        let limitFrac = min(max(Double(limit) / gaugeMax, 0), 1)
        let tipAngle = (126 + 288 * frac) * Double.pi / 180
        ZStack {
            Circle().trim(from: 0, to: 0.8)
                .stroke(th.a.opacity(0.15), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(126))
            ForEach(0..<8, id: \.self) { i in
                Capsule()
                    .fill(th.sub.opacity(i % 2 == 0 ? 0.9 : 0.5))
                    .frame(width: i % 2 == 0 ? 2 : 1, height: i % 2 == 0 ? 12 : 7)
                    .offset(y: -(radius - 24))
                    .rotationEffect(.degrees(126 + 288 * Double(i) / 7 + 90))
            }
            Circle().trim(from: 0, to: 0.8 * frac)
                .stroke(arc.opacity(0.25), style: StrokeStyle(lineWidth: 34, lineCap: .round))
                .rotationEffect(.degrees(126))
                .blur(radius: 8)
            Circle().trim(from: 0, to: max(0.8 * frac, 0.002))
                .stroke(arc, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(126))
            Capsule()
                .fill(th.text)
                .frame(width: 3, height: 30)
                .offset(y: -radius)
                .rotationEffect(.degrees(126 + 288 * limitFrac + 90))
            if live && frac > 0.001 {
                TimelineView(.animation) { ctx in
                    let p = (sin(ctx.date.timeIntervalSinceReferenceDate * 2.2) + 1) / 2
                    Circle()
                        .fill(arc.opacity(0.15 + 0.25 * p))
                        .frame(width: CGFloat(24 + 14 * p), height: CGFloat(24 + 14 * p))
                }
                .offset(x: radius * CGFloat(cos(tipAngle)), y: radius * CGFloat(sin(tipAngle)))
            }
            VStack(spacing: 2) {
                Text(speed.map(fmt1) ?? "--")
                    .font(mono(58, true))
                    .foregroundColor(arc)
                    .contentTransition(.numericText())
                TText("km/h", size: 15)
                TText("LIMIT \(limit)", size: 12, color: th.sub)
            }
        }
        .frame(width: 2 * radius, height: 2 * radius)
        .padding(22)
        .opacity(live ? 1 : 0.45)
        .animation(.spring(response: 0.6, dampingFraction: 0.8), value: frac)
        .animation(.easeInOut(duration: 0.3), value: over)
        .animation(.easeInOut(duration: 0.4), value: live)
    }
}

/// Blendet Inhalte beim Öffnen einer Seite gestaffelt ein.
struct Reveal<Content: View>: View {
    let index: Int
    @ViewBuilder let content: () -> Content
    @State private var shown = false

    var body: some View {
        content()
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 16)
            .onAppear {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85).delay(0.06 * Double(index))) { shown = true }
            }
    }
}

/// Menü-Symbol, das sich beim Öffnen in ein X verwandelt.
struct MenuIcon: View {
    let open: Bool
    let color: Color

    var body: some View {
        ZStack {
            Capsule().fill(color).frame(width: 20, height: 2.2)
                .rotationEffect(.degrees(open ? 45 : 0))
                .offset(y: open ? 0 : -6)
            Capsule().fill(color).frame(width: 20, height: 2.2)
                .scaleEffect(x: open ? 0.1 : 1)
                .opacity(open ? 0 : 1)
            Capsule().fill(color).frame(width: 20, height: 2.2)
                .rotationEffect(.degrees(open ? -45 : 0))
                .offset(y: open ? 0 : 6)
        }
        .frame(width: 24, height: 24)
    }
}

struct InfoRow: View {
    @EnvironmentObject var th: ThemeStore
    let label: String
    let value: String

    var body: some View {
        HStack {
            TText(label, size: 15, color: th.sub)
            Spacer()
            TText(value, size: 15, weight: .medium)
        }
    }
}
