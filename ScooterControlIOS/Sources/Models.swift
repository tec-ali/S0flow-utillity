import Foundation

/// Ein E-Roller-Modell mit seinem eigenen km/h-Bereich für das Tempolimit.
/// `hints` sind Teile des Bluetooth-Namens (ohne Leerzeichen, Großbuchstaben),
/// an denen das Modell beim Suchen vorgeschlagen wird.
struct ScooterModel: Identifiable, Equatable, Hashable {
    let id: String
    let brand: String
    let name: String
    let minKmh: Int
    let maxKmh: Int
    let defaultKmh: Int
    let hints: [String]

    var fullName: String { brand.isEmpty ? name : brand + " " + name }
}

enum ScooterModels {
    static let generic = ScooterModel(id: "generic", brand: "", name: "Anderer E-Roller", minKmh: SPEED_MIN, maxKmh: SPEED_MAX, defaultKmh: 22, hints: [])

    static let all: [ScooterModel] = [
        ScooterModel(id: "so1", brand: "SoFlow", name: "SO1", minKmh: 8, maxKmh: 25, defaultKmh: 20, hints: ["SO1"]),
        ScooterModel(id: "so1pro", brand: "SoFlow", name: "SO1 Pro", minKmh: 8, maxKmh: 25, defaultKmh: 20, hints: ["SO1PRO"]),
        ScooterModel(id: "so2air", brand: "SoFlow", name: "SO2 Air", minKmh: 8, maxKmh: 25, defaultKmh: 20, hints: ["SO2AIR"]),
        ScooterModel(id: "so2zero", brand: "SoFlow", name: "SO2 Zero", minKmh: 8, maxKmh: 25, defaultKmh: 20, hints: ["SO2ZERO"]),
        ScooterModel(id: "so2", brand: "SoFlow", name: "SO2", minKmh: 8, maxKmh: 25, defaultKmh: 20, hints: ["SO2"]),
        ScooterModel(id: "so3", brand: "SoFlow", name: "SO3", minKmh: 8, maxKmh: 30, defaultKmh: 20, hints: ["SO3"]),
        ScooterModel(id: "so3pro", brand: "SoFlow", name: "SO3 Pro", minKmh: 8, maxKmh: 30, defaultKmh: 20, hints: ["SO3PRO"]),
        ScooterModel(id: "so4", brand: "SoFlow", name: "SO4", minKmh: 8, maxKmh: 30, defaultKmh: 20, hints: ["SO4"]),
        ScooterModel(id: "so4pro", brand: "SoFlow", name: "SO4 Pro", minKmh: 8, maxKmh: 30, defaultKmh: 20, hints: ["SO4PRO"]),
        ScooterModel(id: "so4pro2", brand: "SoFlow", name: "SO4 Pro Gen 2", minKmh: 8, maxKmh: 30, defaultKmh: 20, hints: ["SO4PROGEN2", "SO4PRO2"]),
        ScooterModel(id: "so6", brand: "SoFlow", name: "SO6", minKmh: 8, maxKmh: 35, defaultKmh: 20, hints: ["SO6"]),
        ScooterModel(id: "soone", brand: "SoFlow", name: "SO ONE", minKmh: 8, maxKmh: 25, defaultKmh: 20, hints: ["SOONE"]),
        ScooterModel(id: "soonep", brand: "SoFlow", name: "SO ONE+", minKmh: 8, maxKmh: 30, defaultKmh: 20, hints: ["SOONE+", "SOONEPLUS", "SOONEPRO"]),
        generic,
    ]

    static func byId(_ id: String?) -> ScooterModel? {
        guard let id = id else { return nil }
        return all.first { $0.id == id }
    }

    /// Schlägt anhand des Bluetooth-Namens ein Modell vor (längster passender Treffer gewinnt).
    static func guess(_ btName: String?) -> ScooterModel? {
        guard let raw = btName, !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let n = raw.uppercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
        var best: ScooterModel? = nil
        var bestLen = 0
        for m in all {
            for h in m.hints where h.count > bestLen && n.contains(h) {
                best = m
                bestLen = h.count
            }
        }
        return best
    }
}

struct SpeedCode: Identifiable, Equatable {
    let kmh: Int
    let hex: String
    var id: Int { kmh }
}

/// Alle km/h-Codes (fertige Frames inkl. Prüfsumme) für den Bereich des Modells.
/// Höchstes Tempo im erweiterten Bereich (so weit erzeugt auch SoHacks Tempo-Befehle).
let EXTENDED_MAX_KMH = 65

/// Obergrenze für ein Modell: normal sein eigener Bereich, im erweiterten Bereich bis EXTENDED_MAX_KMH.
func topKmh(_ model: ScooterModel, extended: Bool) -> Int {
    extended ? max(model.maxKmh, EXTENDED_MAX_KMH) : model.maxKmh
}

func speedCodes(_ model: ScooterModel, extended: Bool = false) -> [SpeedCode] {
    (model.minKmh...topKmh(model, extended: extended)).map { SpeedCode(kmh: $0, hex: hexData(speedLimitFrame($0))) }
}

/// Ein gemerkter E-Roller: Bluetooth-Gerät (iOS-Kennung) + gewähltes Modell.
struct SavedScooter: Identifiable, Equatable {
    let deviceId: String
    let modelId: String
    let btName: String?

    var id: String { deviceId }
    var model: ScooterModel { ScooterModels.byId(modelId) ?? ScooterModels.generic }
    var shortId: String { String(deviceId.prefix(13)) }
}

func modelLabel(_ m: ScooterModel, _ de: Bool) -> String {
    m.id == ScooterModels.generic.id ? tr(de, "Other e-scooter", "Anderer E-Roller") : m.fullName
}

// MARK: Telemetrie

/// Live-Werte vom Scooter. Leistung wird nicht gespeichert, sondern aus Volt × Ampere berechnet.
struct ScooterTelemetry: Equatable {
    var voltageV: Float? = nil
    var currentA: Float? = nil
    /// Akkustand in Prozent (0–100), so wie der Roller ihn meldet.
    var batteryPct: Int? = nil
}

enum TelemetryFormatter {
    static let empty = "—"
    static let emptyPower = "— W"
    private static let us = Locale(identifier: "en_US_POSIX")

    static func voltage(_ t: ScooterTelemetry) -> String {
        guard let v = t.voltageV else { return empty }
        return String(format: "%.1f", locale: us, Double(v)) + " V"
    }

    static func current(_ t: ScooterTelemetry) -> String {
        guard let a = t.currentA else { return empty }
        return String(format: "%.1f", locale: us, Double(a)) + " A"
    }

    static func battery(_ t: ScooterTelemetry) -> String {
        guard let b = t.batteryPct else { return empty }
        return "\(b) %"
    }

    static func power(_ t: ScooterTelemetry) -> String {
        guard let v = t.voltageV, let a = t.currentA else { return emptyPower }
        return String(format: "%.1f W", locale: us, Double(v * a))
    }
}

/// Wo ein Messwert im Frame steht. `cmd == nil` bedeutet: Wert ist nicht eingerichtet.
/// `signed` liest die Bytes als Zweierkomplement (z. B. negativer Strom beim Rekuperieren).
struct ValueSource {
    let cmd: Int?
    let offset: Int
    let bytes: Int
    let div: Double
    let signed: Bool
}

func parseValueSource(cmd: String, offset: String, bytes: String, div: String, signed: Bool) -> ValueSource {
    let t: (String) -> String = { $0.trimmingCharacters(in: .whitespaces) }
    return ValueSource(
        cmd: Int(t(cmd), radix: 16),
        offset: Int(t(offset)) ?? -1,
        bytes: Int(t(bytes)) ?? 2,
        div: Double(t(div).replacingOccurrences(of: ",", with: ".")) ?? 1,
        signed: signed
    )
}

func extractValue(_ frame: [Int], _ src: ValueSource) -> Double? {
    guard let want = src.cmd else { return nil }
    if frame.count < 3 || src.offset < 0 || src.div == 0 { return nil }
    if src.bytes != 1 && src.bytes != 2 { return nil }
    if frame.count < src.offset + src.bytes { return nil }
    if frame[2] != want { return nil }
    var raw = 0
    for i in 0..<src.bytes { raw = (raw << 8) | frame[src.offset + i] }
    if src.signed {
        let bits = src.bytes * 8
        if raw >= (1 << (bits - 1)) { raw -= (1 << bits) }
    }
    let v = Double(raw) / src.div
    return v.isFinite ? v : nil
}

/// Ein möglicher Fundort für einen Messwert, aus echten Frames ermittelt.
struct ValueCandidate: Identifiable, Equatable {
    let cmd: Int
    let offset: Int
    let bytes: Int
    let div: Double
    let value: Double
    let minValue: Double
    let maxValue: Double
    var id: String { "\(cmd)-\(offset)-\(bytes)-\(div)" }
    var cmdHex: String { String(format: "%02X", cmd) }
    var divText: String { div == div.rounded() ? String(Int(div)) : String(div) }
}

/// Sucht in den zuletzt empfangenen Frames nach Werten, die wie eine Akkuspannung aussehen:
/// im Bereich 20–100 V und über mehrere Frames hinweg nahezu konstant.
func findVoltageCandidates(_ framesByCmd: [Int: [[Int]]]) -> [ValueCandidate] {
    var out: [ValueCandidate] = []
    for (cmd, frames) in framesByCmd where frames.count >= 3 {
        let len = frames.map { $0.count }.min() ?? 0
        if len < 5 { continue }
        for bytes in [2, 1] {
            let divs: [Double] = bytes == 2 ? [100, 10] : [1]
            for offset in 3..<(len - bytes + 1) {
                for div in divs {
                    let src = ValueSource(cmd: cmd, offset: offset, bytes: bytes, div: div, signed: false)
                    let vals = frames.compactMap { extractValue($0, src) }
                    guard vals.count == frames.count, let lo = vals.min(), let hi = vals.max(), let last = vals.last else { continue }
                    if lo < 20 || hi > 100 || hi - lo > 1.5 { continue }
                    out.append(ValueCandidate(cmd: cmd, offset: offset, bytes: bytes, div: div, value: last, minValue: lo, maxValue: hi))
                }
            }
        }
    }
    return out.sorted { a, b in
        if a.bytes != b.bytes { return a.bytes > b.bytes }
        if a.div != b.div { return a.div > b.div }
        if a.cmd != b.cmd { return a.cmd < b.cmd }
        return a.offset < b.offset
    }
}

/// Sucht Werte, die wie ein Strom aussehen: 2 Byte mit Vorzeichen, Betrag unter 60 A,
/// und sie haben sich während der Aufnahme verändert (also beim Fahren/Gasgeben).
func findCurrentCandidates(_ framesByCmd: [Int: [[Int]]]) -> [ValueCandidate] {
    var out: [ValueCandidate] = []
    for (cmd, frames) in framesByCmd where frames.count >= 3 {
        let len = frames.map { $0.count }.min() ?? 0
        if len < 5 { continue }
        for offset in 3..<(len - 1) {
            for div in [100.0, 10.0] {
                let src = ValueSource(cmd: cmd, offset: offset, bytes: 2, div: div, signed: true)
                let vals = frames.compactMap { extractValue($0, src) }
                guard vals.count == frames.count, let lo = vals.min(), let hi = vals.max(), let last = vals.last else { continue }
                if lo < -60 || hi > 60 || hi - lo < 0.3 { continue }
                out.append(ValueCandidate(cmd: cmd, offset: offset, bytes: 2, div: div, value: last, minValue: lo, maxValue: hi))
            }
        }
    }
    return out.sorted { a, b in
        if a.div != b.div { return a.div > b.div }
        if a.cmd != b.cmd { return a.cmd < b.cmd }
        return a.offset < b.offset
    }
}
