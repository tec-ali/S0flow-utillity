import SwiftUI
import MapKit
import CoreLocation

// MARK: Daten

struct ParkSpot: Equatable {
    var name: String
    var latitude: Double
    var longitude: Double
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// Anforderung an die Karte, auf eine Stelle zu zoomen (über die id erkannt).
struct MapFocus: Equatable {
    let id: Int
    let coordinate: CLLocationCoordinate2D
    let meters: Double
    static func == (a: MapFocus, b: MapFocus) -> Bool { a.id == b.id }
}

struct PlaceHit: Identifiable {
    let id = UUID()
    let name: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
}

final class PlaceSearch: ObservableObject {
    @Published var results: [PlaceHit] = []
    @Published var searching = false
    @Published var failed = false

    @MainActor
    func search(_ text: String, near: CLLocationCoordinate2D?) async {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            results = []
            failed = false
            return
        }
        searching = true
        failed = false
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = q
        if let c = near {
            req.region = MKCoordinateRegion(center: c, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        do {
            let resp = try await MKLocalSearch(request: req).start()
            results = resp.mapItems.prefix(6).map { item in
                let p = item.placemark
                let sub = [p.thoroughfare, p.locality, p.country].compactMap { $0 }.joined(separator: ", ")
                return PlaceHit(name: item.name ?? q, subtitle: sub, coordinate: p.coordinate)
            }
            failed = results.isEmpty
        } catch {
            results = []
            failed = true
        }
        searching = false
    }
}

// MARK: Karte

struct ParkMapView: UIViewRepresentable {
    let spot: ParkSpot?
    let radius: Double
    let focus: MapFocus?
    let accent: UIColor
    let onCenter: (CLLocationCoordinate2D) -> Void
    let onLongPress: (CLLocationCoordinate2D) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView()
        m.delegate = context.coordinator
        m.showsUserLocation = true
        m.showsCompass = false
        m.pointOfInterestFilter = .includingAll
        let lp = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.longPress(_:)))
        lp.minimumPressDuration = 0.5
        m.addGestureRecognizer(lp)
        if let s = spot {
            m.setRegion(MKCoordinateRegion(center: s.coordinate, latitudinalMeters: 600, longitudinalMeters: 600), animated: false)
        }
        return m
    }

    func updateUIView(_ m: MKMapView, context: Context) {
        let c = context.coordinator
        c.parent = self
        // Pin
        let pins = m.annotations.compactMap { $0 as? ParkPin }
        if let s = spot {
            if let p = pins.first {
                if p.coordinate.latitude != s.latitude || p.coordinate.longitude != s.longitude { p.coordinate = s.coordinate }
                p.title = s.name
            } else {
                let p = ParkPin()
                p.coordinate = s.coordinate
                p.title = s.name
                m.addAnnotation(p)
            }
        } else {
            m.removeAnnotations(pins)
        }
        // Radiuskreis
        let circles = m.overlays.compactMap { $0 as? MKCircle }
        let needsNew: Bool
        if let s = spot, let old = circles.first {
            needsNew = old.radius != radius || old.coordinate.latitude != s.latitude || old.coordinate.longitude != s.longitude
        } else {
            needsNew = spot != nil || !circles.isEmpty
        }
        if needsNew {
            m.removeOverlays(circles)
            if let s = spot { m.addOverlay(MKCircle(center: s.coordinate, radius: radius)) }
        }
        // Zoom auf Ziel
        if let f = focus, f.id != c.lastFocusId {
            c.lastFocusId = f.id
            m.setRegion(MKCoordinateRegion(center: f.coordinate, latitudinalMeters: f.meters, longitudinalMeters: f.meters), animated: true)
        }
    }

    final class ParkPin: MKPointAnnotation {}

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: ParkMapView
        var lastFocusId = -1
        private var centeredOnUser = false

        init(_ p: ParkMapView) { parent = p }

        @objc func longPress(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, let m = g.view as? MKMapView else { return }
            let pt = g.location(in: m)
            parent.onLongPress(m.convert(pt, toCoordinateFrom: m))
        }

        func mapView(_ m: MKMapView, regionDidChangeAnimated animated: Bool) {
            let c = m.centerCoordinate
            let cb = parent.onCenter
            DispatchQueue.main.async { cb(c) }
        }

        func mapView(_ m: MKMapView, didUpdate userLocation: MKUserLocation) {
            guard !centeredOnUser, parent.spot == nil, let loc = userLocation.location else { return }
            centeredOnUser = true
            m.setRegion(MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 600, longitudinalMeters: 600), animated: true)
        }

        func mapView(_ m: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let c = overlay as? MKCircle {
                let r = MKCircleRenderer(circle: c)
                r.fillColor = parent.accent.withAlphaComponent(0.15)
                r.strokeColor = parent.accent
                r.lineWidth = 2
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ m: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation { return nil }
            let id = "parkpin"
            let v = (m.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: id)
            v.annotation = annotation
            v.markerTintColor = parent.accent
            v.glyphImage = UIImage(systemName: "scooter")
            v.canShowCallout = true
            return v
        }
    }
}

// MARK: Seite

struct ParkingPage: View {
    @ObservedObject var ctrl: ScooterController
    @EnvironmentObject var th: ThemeStore
    let de: Bool

    @StateObject private var search = PlaceSearch()
    @State private var query = ""
    @State private var center: CLLocationCoordinate2D? = nil
    @State private var focus: MapFocus? = nil
    @State private var focusCounter = 0
    @State private var searchTask: Task<Void, Never>? = nil

    private let radii = [25, 50, 100, 200]

    var body: some View {
        VStack(spacing: 14) {
            Reveal(index: 0) { statusCard }
            Reveal(index: 1) { placeCard }
            Reveal(index: 2) { settingsCard }
            Reveal(index: 3) {
                TText(tr(de,
                         "Lock and unlock only work while the app is running (blue location indicator) and the phone is near the scooter. The scooter must be in Bluetooth range to unlock. Manual locks are never unlocked automatically.",
                         "Sperren und Entsperren funktioniert nur, solange die App läuft (blaues Standort-Symbol) und das Handy in der Nähe des Rollers ist. Zum Entsperren muss der Roller in Bluetooth-Reichweite sein. Manuell gesperrte Roller werden nie automatisch entsperrt."),
                      size: 13, color: th.sub)
                    .padding(.horizontal, 4)
            }
        }
    }

    // MARK: Status

    private func mmss(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }

    private var statusText: (String, Color) {
        if !ctrl.parkArmed { return (tr(de, "Off", "Aus"), th.sub) }
        guard ctrl.parkSpot != nil else { return (tr(de, "No place marked yet", "Noch kein Ort markiert"), th.warn) }
        if ctrl.locState == .noPermission {
            return (tr(de, "No location access. Allow it in iOS settings.", "Kein Standort-Zugriff. Erlaube ihn in den iOS-Einstellungen."), th.warn)
        }
        if ctrl.parkLockedAt != nil {
            if let r = ctrl.parkUnlockRemaining, r > 0 {
                return (tr(de, "Locked, unlocks in ", "Gesperrt, entsperrt in ") + mmss(r), th.a)
            }
            return (tr(de, "Waiting for the scooter to unlock it…", "Warte auf den Roller zum Entsperren…"), th.a)
        }
        if ctrl.parkNeedsLeave {
            return (tr(de, "Unlocked. Starts again once you leave the place.", "Entsperrt. Startet wieder, wenn du den Ort verlässt."), th.sub)
        }
        if ctrl.parkInside {
            if !ctrl.ready { return (tr(de, "At the place, scooter not connected", "Am Ort, Roller nicht verbunden"), th.warn) }
            if let r = ctrl.parkLockRemaining {
                return (r > 0 ? tr(de, "Locks in ", "Sperrt in ") + mmss(r) : tr(de, "Locking…", "Sperre…"), th.a)
            }
            return (tr(de, "At the place", "Am Ort"), th.a)
        }
        if let d = ctrl.parkDistance {
            return (tr(de, "On the way, ", "Unterwegs, ") + distText(d) + tr(de, " away", " entfernt"), th.sub)
        }
        return (tr(de, "Waiting for location…", "Warte auf Standort…"), th.sub)
    }

    private func distText(_ m: Double) -> String {
        m >= 1000 ? String(format: "%.1f km", m / 1000) : "\(Int(m)) m"
    }

    private var statusCard: some View {
        let st = statusText
        return Card {
            HStack(spacing: 14) {
                Image(systemName: ctrl.parkLockedAt != nil ? "lock.fill" : "mappin.and.ellipse")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(ctrl.parkArmed ? .white : th.a)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(ctrl.parkArmed ? th.a : th.a.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    TText(tr(de, "Auto parking", "Parkplatz-Automatik"), size: 20, weight: .bold)
                    TText(st.0, size: 13, color: st.1)
                }
            }
            Segmented(items: [
                SegItem(value: false, icon: "power", label: tr(de, "Off", "Aus")),
                SegItem(value: true, icon: "checkmark.circle", label: tr(de, "On", "An")),
            ], selected: ctrl.parkArmed) { on in
                if on { ctrl.requestLocationAccess() }
                ctrl.setParkArmed(on)
            }
            if ctrl.parkArmed, ctrl.parkSpot != nil {
                Btn(text: tr(de, "Unlock now", "Jetzt entsperren"), icon: "lock.open.fill", enabled: ctrl.ready) {
                    ctrl.parkUnlockNow()
                }
            }
        }
        .animation(pageSpring, value: ctrl.parkArmed)
    }

    // MARK: Ort

    private var placeCard: some View {
        Card(title: tr(de, "Place", "Ort")) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(th.sub)
                TextField(tr(de, "Search address or place", "Adresse oder Ort suchen"), text: $query)
                    .font(sf(15, .regular))
                    .foregroundColor(th.text)
                    .autocorrectionDisabled(true)
                    .submitLabel(.search)
                    .onSubmit { runSearch() }
                if !query.isEmpty {
                    Button {
                        query = ""
                        search.results = []
                        search.failed = false
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(th.sub)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(th.raised))

            if search.searching {
                TText(tr(de, "Searching…", "Suche läuft…"), size: 13, color: th.sub)
            } else if search.failed {
                TText(tr(de, "Nothing found.", "Nichts gefunden."), size: 13, color: th.warn)
            }
            ForEach(search.results) { hit in
                Button { pick(hit) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.circle.fill").foregroundColor(th.a)
                        VStack(alignment: .leading, spacing: 1) {
                            TText(hit.name, size: 15, weight: .semibold)
                            if !hit.subtitle.isEmpty { TText(hit.subtitle, size: 12, color: th.sub) }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            ParkMapView(spot: ctrl.parkSpot,
                        radius: Double(ctrl.parkRadius),
                        focus: focus,
                        accent: UIColor(th.a),
                        onCenter: { center = $0 },
                        onLongPress: { markCoordinate($0) })
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(th.a)
                        .allowsHitTesting(false)
                )

            HStack(spacing: 10) {
                Btn(text: tr(de, "My location", "Mein Standort"), icon: "location.fill") { useMyLocation() }
                Btn(text: tr(de, "Mark center", "Mitte markieren"), icon: "mappin", kind: .primary, enabled: center != nil) {
                    if let c = center { markCoordinate(c) }
                }
            }
            TText(tr(de, "Tip: long-press on the map to mark a place.", "Tipp: Lange auf die Karte drücken, um einen Ort zu markieren."),
                  size: 12, color: th.sub)

            if let s = ctrl.parkSpot {
                Divider().background(th.line)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        TText(s.name, size: 16, weight: .semibold)
                        TText(String(format: "%.5f, %.5f", s.latitude, s.longitude), size: 12, color: th.sub)
                    }
                    Spacer()
                    Button {
                        ctrl.setParkSpot(nil)
                    } label: {
                        Image(systemName: "trash").foregroundColor(th.warn).padding(8)
                    }
                }
            }
        }
    }

    private func runSearch() {
        searchTask?.cancel()
        let q = query
        let near = center
        searchTask = Task { await search.search(q, near: near) }
    }

    private func pick(_ hit: PlaceHit) {
        ctrl.setParkSpot(ParkSpot(name: hit.name, latitude: hit.coordinate.latitude, longitude: hit.coordinate.longitude))
        zoom(hit.coordinate)
        search.results = []
        query = hit.name
        Haptics.tap()
    }

    private func zoom(_ c: CLLocationCoordinate2D) {
        focusCounter += 1
        focus = MapFocus(id: focusCounter, coordinate: c, meters: 500)
    }

    private func useMyLocation() {
        ctrl.requestLocationAccess()
        if let c = ctrl.currentCoordinate {
            markCoordinate(c, nameHint: tr(de, "My location", "Mein Standort"))
        }
    }

    private func markCoordinate(_ c: CLLocationCoordinate2D, nameHint: String? = nil) {
        let fallback = nameHint ?? tr(de, "Marked place", "Markierter Ort")
        ctrl.setParkSpot(ParkSpot(name: fallback, latitude: c.latitude, longitude: c.longitude))
        zoom(c)
        Haptics.tap()
        // Adresse für den Namen nachladen
        CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude)) { marks, _ in
            guard let p = marks?.first else { return }
            let parts = [p.thoroughfare, p.subThoroughfare, p.locality].compactMap { $0 }
            let name = parts.isEmpty ? (p.name ?? fallback) : parts.joined(separator: " ")
            DispatchQueue.main.async {
                if let s = ctrl.parkSpot, s.latitude == c.latitude, s.longitude == c.longitude {
                    ctrl.setParkSpot(ParkSpot(name: name, latitude: c.latitude, longitude: c.longitude))
                }
            }
        }
    }

    // MARK: Einstellungen

    private var settingsCard: some View {
        VStack(spacing: 14) {
            Card(title: tr(de, "Radius", "Radius")) {
                Segmented(items: radii.map { SegItem(value: $0, icon: nil, label: "\($0) m") },
                          selected: ctrl.parkRadius) { ctrl.setParkRadius($0) }
            }
            Card(title: tr(de, "Lock after", "Sperren nach")) {
                ValueSlider(value: ctrl.parkLockMin, minV: 0, maxV: 30, height: 50, tickStep: 0,
                            format: { $0 == 0 ? tr(de, "right away", "sofort") : "\($0) min" },
                            onCommit: { ctrl.setParkLockMin($0) })
                TText(tr(de, "Time at the place with the scooter standing still.", "Zeit am Ort, in der der Roller still steht."),
                      size: 12, color: th.sub)
            }
            Card(title: tr(de, "Unlock after", "Entsperren nach")) {
                ValueSlider(value: ctrl.parkUnlockMin, minV: 0, maxV: 120, height: 50, tickStep: 0,
                            format: { $0 == 0 ? tr(de, "as soon as found", "sobald gefunden") : "\($0) min" },
                            onCommit: { ctrl.setParkUnlockMin($0) })
                TText(tr(de, "Earliest time after locking. Then it unlocks as soon as the scooter is found.", "Frühestens so lange nach dem Sperren. Danach wird entsperrt, sobald der Roller gefunden wird."),
                      size: 12, color: th.sub)
            }
        }
    }
}
