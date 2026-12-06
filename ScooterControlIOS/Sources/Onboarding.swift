import SwiftUI

/// Erster Start: Sprache wählen, dann Einführung, dann einmalig das Webseiten-Pop-up.
struct RootView: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    @State private var step: OnboardingStep = UserDefaults.standard.bool(forKey: "onboardingDone") ? .done : .language

    private func next(_ s: OnboardingStep) {
        Haptics.tap()
        if s == .website || s == .done { UserDefaults.standard.set(true, forKey: "onboardingDone") }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { step = s }
    }

    var body: some View {
        ZStack {
            ContentView(ctrl: ctrl)
            switch step {
            case .language:
                LanguageStep(ctrl: ctrl) { next(.intro) }
                    .transition(.opacity)
                    .zIndex(10)
            case .intro:
                IntroStep(de: ctrl.de) { next(.website) }
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                    .zIndex(11)
            case .website:
                WebsitePopup(de: ctrl.de) { next(.done) }
                    .transition(.opacity)
                    .zIndex(12)
            case .done:
                EmptyView()
            }
        }
    }
}

enum OnboardingStep { case language, intro, website, done }

struct LanguageStep: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let onNext: () -> Void
    @State private var shown = false

    var body: some View {
        let de = ctrl.de
        ZStack {
            th.bg.ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer()
                Image(systemName: "scooter")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 96, height: 96)
                    .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(th.a))
                    .scaleEffect(shown ? 1 : 0.5)
                    .rotationEffect(.degrees(shown ? 0 : -20))
                VStack(spacing: 8) {
                    TText("Scooter Control", size: 30, weight: .bold)
                    TText(de ? "Wähle deine Sprache" : "Choose your language", size: 16, color: th.sub)
                        .id(de)
                        .transition(.opacity)
                }
                VStack(spacing: 10) {
                    LangRow(flag: "🇩🇪", name: "Deutsch", selected: de) { if !ctrl.de { withAnimation(pageSpring) { ctrl.toggleLang() } } }
                    LangRow(flag: "🇬🇧", name: "English", selected: !de) { if ctrl.de { withAnimation(pageSpring) { ctrl.toggleLang() } } }
                }
                .padding(.horizontal, 24)
                Spacer()
                Btn(text: de ? "Weiter" : "Continue", icon: "arrow.right", kind: .primary, action: onNext)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
            }
            .opacity(shown ? 1 : 0)
        }
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.7)) { shown = true } }
    }
}

struct LangRow: View {
    @EnvironmentObject var th: ThemeStore
    let flag: String
    let name: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tick()
            action()
        } label: {
            HStack(spacing: 14) {
                Text(flag).font(.system(size: 28))
                TText(name, size: 18, weight: .semibold)
                Spacer()
                ZStack {
                    Circle().stroke(selected ? th.a : th.sub.opacity(0.4), lineWidth: 2).frame(width: 24, height: 24)
                    if selected {
                        Circle().fill(th.a).frame(width: 14, height: 14).transition(.scale)
                    }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(th.card))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(selected ? th.a : th.line, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(PressStyle())
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: selected)
    }
}

struct IntroSlide {
    let icon: String
    let title: String
    let text: String
}

struct IntroStep: View {
    @EnvironmentObject var th: ThemeStore
    let de: Bool
    let onDone: () -> Void
    @State private var index = 0

    private var slides: [IntroSlide] {
        [
            IntroSlide(icon: "antenna.radiowaves.left.and.right",
                       title: tr(de, "Connect", "Verbinden"),
                       text: tr(de, "Search for your scooter and connect over Bluetooth with one tap.",
                                "Such deinen Scooter und verbinde dich mit einem Tippen per Bluetooth.")),
            IntroSlide(icon: "speedometer",
                       title: tr(de, "Speed & limit", "Tempo & Limit"),
                       text: tr(de, "See your live speed on the gauge and set the speed limit with a swipe.",
                                "Sieh dein Live-Tempo auf dem Tacho und stell das Tempolimit per Wischen ein.")),
            IntroSlide(icon: "shield.fill",
                       title: "Cop Mode",
                       text: tr(de, "Resets the speed limit automatically when you stand still, even in the background.",
                                "Setzt das Tempolimit automatisch zurück, wenn du stehst, auch im Hintergrund.")),
            IntroSlide(icon: "line.3.horizontal",
                       title: tr(de, "Menu & design", "Menü & Design"),
                       text: tr(de, "Every function is in the menu. Pick your color and light or dark mode under Design.",
                                "Alle Funktionen findest du im Menü. Unter Design wählst du Farbe und Hell- oder Dunkelmodus.")),
        ]
    }

    var body: some View {
        let last = index == slides.count - 1
        ZStack {
            th.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    if !last {
                        Button(tr(de, "Skip", "Überspringen")) { onDone() }
                            .font(sf(15, .semibold))
                            .foregroundColor(th.sub)
                            .transition(.opacity)
                    }
                }
                .frame(height: 44)
                .padding(.horizontal, 24)
                TabView(selection: $index) {
                    ForEach(0..<slides.count, id: \.self) { i in
                        SlideView(slide: slides[i], visible: index == i).tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                HStack(spacing: 8) {
                    ForEach(0..<slides.count, id: \.self) { i in
                        Capsule()
                            .fill(i == index ? th.a : th.sub.opacity(0.3))
                            .frame(width: i == index ? 24 : 8, height: 8)
                    }
                }
                .padding(.bottom, 24)
                Btn(text: last ? tr(de, "Let's go", "Los geht's") : tr(de, "Next", "Weiter"),
                    icon: last ? "checkmark" : "arrow.right", kind: .primary) {
                    if last {
                        onDone()
                    } else {
                        withAnimation(pageSpring) { index += 1 }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .animation(pageSpring, value: index)
    }
}

struct SlideView: View {
    @EnvironmentObject var th: ThemeStore
    let slide: IntroSlide
    let visible: Bool

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                Circle().fill(th.a.opacity(0.12)).frame(width: 170, height: 170)
                    .scaleEffect(visible ? 1 : 0.7)
                Circle().fill(th.a).frame(width: 110, height: 110)
                Image(systemName: slide.icon)
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundColor(.white)
                    .rotationEffect(.degrees(visible ? 0 : -30))
            }
            .scaleEffect(visible ? 1 : 0.8)
            .animation(.spring(response: 0.55, dampingFraction: 0.6), value: visible)
            TText(slide.title, size: 28, weight: .bold)
            TText(slide.text, size: 16, color: th.sub)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
        }
    }
}

struct WebsitePopup: View {
    @EnvironmentObject var th: ThemeStore
    @Environment(\.openURL) private var openURL
    let de: Bool
    let onClose: () -> Void
    @State private var shown = false

    var body: some View {
        ZStack {
            Color.black.opacity(shown ? (th.dark ? 0.6 : 0.35) : 0)
                .ignoresSafeArea()
                .onTapGesture { onClose() }
            VStack(spacing: 16) {
                Image(systemName: "globe")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 68, height: 68)
                    .background(Circle().fill(th.a))
                    .rotationEffect(.degrees(shown ? 0 : -90))
                TText(tr(de, "Visit my website", "Besuche meine Webseite"), size: 22, weight: .bold)
                TText(tr(de, "Learn more about me on tecali.de.", "Erfahre auf tecali.de mehr über mich."), size: 15, color: th.sub)
                    .multilineTextAlignment(.center)
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                    Text(tr(de, "This window only appears once.", "Dieses Fenster erscheint nur einmal."))
                }
                .font(sf(13, .medium))
                .foregroundColor(th.sub)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(th.raised))
                VStack(spacing: 10) {
                    Btn(text: tr(de, "Open tecali.de", "tecali.de öffnen"), icon: "safari", kind: .primary) {
                        if let u = URL(string: "https://tecali.de") { openURL(u) }
                        onClose()
                    }
                    Btn(text: tr(de, "Close", "Schließen"), action: onClose)
                }
                .padding(.top, 4)
            }
            .padding(24)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(th.card))
            .padding(.horizontal, 28)
            .scaleEffect(shown ? 1 : 0.85)
            .opacity(shown ? 1 : 0)
        }
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.72).delay(0.15)) { shown = true } }
    }
}
