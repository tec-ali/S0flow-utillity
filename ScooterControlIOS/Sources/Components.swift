import SwiftUI
import UIKit

enum Neon {
    static let bg = Color(hex: 0x03060C)
    static let card = Color(hex: 0x050B14)
    static let cardTop = Color(hex: 0x08182B)
    static let primary = Color(hex: 0x0088FF)
    static let bright = Color(hex: 0x5CB8FF)
    static let text = Color(hex: 0xB0D4FF)
    static let dim = Color(hex: 0x7391B8)
    static let glow = Color(hex: 0x0088FF).opacity(0.35)
    static let glowSoft = Color(hex: 0x0088FF).opacity(0.15)
    static let warn = Color(hex: 0xFFB020)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

enum BootState { static var played = false }

let GAUGE_MAX = 35.0

func mono(_ size: CGFloat, _ bold: Bool = false) -> Font {
    .system(size: size, weight: bold ? .bold : .regular, design: .monospaced)
}

func tr(_ de: Bool, _ en: String, _ deText: String) -> String { de ? deText : en }
func fmt1(_ v: Double) -> String { String(format: "%.1f", v) }

@MainActor
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func tick() { UISelectionFeedbackGenerator().selectionChanged() }
}

struct TText: View {
    let text: String
    let size: CGFloat
    let bold: Bool
    let color: Color

    init(_ text: String, size: CGFloat = 13, bold: Bool = false, color: Color = Neon.text) {
        self.text = text
        self.size = size
        self.bold = bold
        self.color = color
    }

    var body: some View {
        Text(text).font(mono(size, bold)).foregroundColor(color)
    }
}

struct SubLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { TText(text, size: 11, color: Neon.dim).padding(.top, 2) }
}

struct NeonCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Neon.cardTop, Neon.card], startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Neon.glow, lineWidth: 1))
            .shadow(color: Neon.primary.opacity(0.18), radius: 12)
    }
}

struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TText("> " + title, size: 15, bold: true, color: Neon.primary)
                Spacer()
                trailing()
            }
            Rectangle().fill(Neon.glow).frame(height: 1)
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.title = title
        self.trailing = { EmptyView() }
    }
}

struct NeonButtonStyle: ButtonStyle {
    let selected: Bool
    let enabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let fg = !enabled ? Neon.primary.opacity(0.4) : (selected ? Neon.bright : Neon.primary)
        let border = !enabled ? Neon.primary.opacity(0.3) : (selected ? Neon.bright : Neon.primary)
        let fill = selected ? Neon.primary.opacity(0.28) : (pressed ? Neon.primary.opacity(0.16) : Neon.card)
        return configuration.label
            .font(mono(13, true))
            .foregroundColor(fg)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Capsule().fill(fill))
            .overlay(Capsule().stroke(border, lineWidth: 1))
            .shadow(color: selected ? Neon.primary.opacity(0.5) : .clear, radius: 8)
            .scaleEffect(pressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: pressed)
            .animation(.easeInOut(duration: 0.16), value: selected)
    }
}

struct NeonButton: View {
    let text: String
    var enabled = true
    var selected = false
    var fill = true
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: fill ? .infinity : nil)
        }
        .buttonStyle(NeonButtonStyle(selected: selected, enabled: enabled))
        .disabled(!enabled)
    }
}

struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Neon.bg))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(pressed ? Neon.bright : Neon.glow, lineWidth: 1))
            .scaleEffect(pressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: pressed)
    }
}

struct CommandGrid: View {
    let items: [Cmd]
    let enabled: Bool
    let selected: String?
    let onCmd: (Cmd) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(items) { c in
                NeonButton(text: c.name, enabled: enabled, selected: c.name == selected) { onCmd(c) }
            }
        }
    }
}

struct StatusDot: View {
    let color: Color
    let pulsing: Bool

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let a = pulsing ? 0.625 + 0.375 * cos(t * .pi / 0.9) : 1.0
            Circle().fill(color).frame(width: 10, height: 10).shadow(color: color, radius: 4).opacity(a)
        }
        .frame(width: 10, height: 10)
    }
}

struct RadarPulse: View {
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
                    g.stroke(Path(ellipseIn: rect), with: .color(Neon.primary.opacity(Double((1 - ph) * 0.7))), lineWidth: 1.5)
                }
                g.fill(Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)), with: .color(Neon.primary))
            }
        }
        .frame(width: 44, height: 44)
    }
}

struct SignalBars: View {
    let rssi: Int

    var body: some View {
        let level = rssi >= -60 ? 4 : (rssi >= -70 ? 3 : (rssi >= -82 ? 2 : 1))
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < level ? Neon.primary : Neon.glow)
                    .frame(width: 3, height: 5 + CGFloat(i) * 3)
            }
        }
    }
}

struct IdleBar: View {
    let progress: Double
    let active: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Neon.glowSoft)
                Capsule()
                    .fill(active ? Neon.primary : Neon.dim)
                    .frame(width: geo.size.width * CGFloat(min(max(progress, 0), 1)))
            }
        }
        .frame(height: 6)
        .animation(.linear(duration: 0.9), value: progress)
    }
}

struct NeonField: View {
    let label: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TText(label, size: 11, color: Neon.dim)
            TextField("", text: $text)
                .font(mono(14))
                .foregroundColor(Neon.text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($focused)
                .tint(Neon.bright)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Neon.bg))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(focused ? Neon.bright : Neon.glow, lineWidth: 1))
                .animation(.easeInOut(duration: 0.15), value: focused)
        }
    }
}

/// Wisch-Slider wie die Helligkeit bei Android: wischen oder tippen, beim Loslassen wird der Wert übernommen.
struct ValueSlider: View {
    let value: Int
    let minV: Int
    let maxV: Int
    var enabled = true
    var height: CGFloat = 64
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
                Rectangle().fill(Neon.bg)
                Rectangle()
                    .fill(LinearGradient(colors: [Neon.primary.opacity(0.18), Neon.primary.opacity(0.75)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: fillW)
                if tickStep > 0 {
                    ForEach(Array(stride(from: minV, through: maxV, by: tickStep)), id: \.self) { i in
                        let x = w * CGFloat(i - minV) / span
                        Rectangle()
                            .fill(x <= fillW ? Neon.bright.opacity(0.55) : Neon.primary.opacity(0.22))
                            .frame(width: 1, height: height * 0.12)
                            .position(x: x, y: height * 0.86)
                    }
                }
                Rectangle().fill(Neon.bright).frame(width: 3).offset(x: fillW - 1.5)
                HStack {
                    if showBolt {
                        Image(systemName: "bolt.fill").foregroundColor(Neon.bright)
                    }
                    Spacer()
                    Text(format(shown)).font(mono(height >= 56 ? 18 : 14, true)).foregroundColor(.white)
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
        .clipShape(RoundedRectangle(cornerRadius: height / 2.6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: height / 2.6, style: .continuous).stroke(Neon.primary.opacity(0.7), lineWidth: 1))
        .opacity(enabled ? 1 : 0.4)
        .animation(draft == nil ? Animation.spring(response: 0.35, dampingFraction: 0.75) : nil, value: shown)
    }

    private func valueAt(_ x: CGFloat, _ w: CGFloat) -> Int {
        let f = min(max(x / max(w, 1), 0), 1)
        let v = Int((CGFloat(minV) + f * CGFloat(maxV - minV)).rounded())
        return clampInt(v, minV, maxV)
    }
}

struct SpeedGauge: View {
    let speed: Double?
    let limit: Int
    let live: Bool
    private let radius: CGFloat = 108

    var body: some View {
        let frac = min(max((speed ?? 0) / GAUGE_MAX, 0), 1)
        let over = speed != nil && (speed ?? 0) > Double(limit) + 0.5
        let arc = over ? Neon.warn : Neon.primary
        let limitFrac = min(max(Double(limit) / GAUGE_MAX, 0), 1)
        let tipAngle = (126 + 288 * frac) * Double.pi / 180
        ZStack {
            Circle().trim(from: 0, to: 0.8)
                .stroke(Neon.glowSoft, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(126))
            ForEach(0..<8, id: \.self) { i in
                Capsule()
                    .fill(Neon.dim.opacity(i % 2 == 0 ? 0.9 : 0.5))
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
                .fill(Neon.text)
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
                TText("LIMIT \(limit)", size: 12, color: Neon.dim)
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

struct CollapsibleCard<Content: View>: View {
    let title: String
    var badge: String? = nil
    @ViewBuilder let content: () -> Content
    @State private var open = false

    var body: some View {
        NeonCard {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { open.toggle() }
            } label: {
                HStack(spacing: 10) {
                    TText("> " + title, size: 15, bold: true, color: Neon.primary)
                    Spacer()
                    if let b = badge { TText(b, size: 11, color: Neon.dim) }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Neon.primary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                VStack(alignment: .leading, spacing: 12) { content() }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// Blendet die Karten beim ersten Start gestaffelt ein.
struct Reveal<Content: View>: View {
    let index: Int
    @ViewBuilder let content: () -> Content
    @State private var shown = BootState.played

    var body: some View {
        content()
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 20)
            .onAppear {
                if !shown {
                    withAnimation(.easeOut(duration: 0.42).delay(0.09 * Double(index))) { shown = true }
                }
            }
    }
}

struct BootHeader: View {
    let de: Bool
    let onToggle: () -> Void
    @State private var count = BootState.played ? 14 : 0
    private let full = "> SCOOTER_CTRL"

    var body: some View {
        HStack {
            HStack(spacing: 4) {
                TText(String(full.prefix(count)), size: 20, bold: true, color: Neon.primary)
                TimelineView(.animation) { ctx in
                    let a = (cos(ctx.date.timeIntervalSinceReferenceDate * .pi / 0.65) + 1) / 2
                    Rectangle().fill(Neon.primary).frame(width: 10, height: 20).opacity(0.1 + 0.9 * a)
                }
                .frame(width: 10, height: 20)
            }
            Spacer()
            NeonButton(text: de ? "EN" : "DE", fill: false, action: onToggle)
        }
        .task {
            guard count < full.count else { return }
            for i in 1...full.count {
                count = i
                try? await Task.sleep(nanoseconds: 55_000_000)
            }
        }
    }
}

struct AmbientBackground: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let phase = CGFloat((sin(t * 2 * .pi / 18) + 1) / 2)
            GeometryReader { geo in
                let w = geo.size.width
                ZStack {
                    RadialGradient(colors: [Neon.primary.opacity(0.17), .clear], center: UnitPoint(x: 0.15 + 0.7 * phase, y: -0.04), startRadius: 0, endRadius: w * 0.95)
                    RadialGradient(colors: [Neon.primary.opacity(0.11), .clear], center: UnitPoint(x: 0.85 - 0.7 * phase, y: 1.03), startRadius: 0, endRadius: w * 0.85)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
