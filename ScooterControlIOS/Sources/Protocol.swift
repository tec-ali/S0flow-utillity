import Foundation

struct Cmd: Identifiable, Equatable {
    let name: String
    let hex: String
    var id: String { name }
}

enum Commands {
    static let bluetooth = [
        Cmd(name: "Bluetooth on", hex: "D706A60001AD"),
        Cmd(name: "Bluetooth off", hex: "D706A60002AE"),
    ]
    static let modes = [
        Cmd(name: "Eco", hex: "D706A30000A9"),
        Cmd(name: "Normal", hex: "D706A30001AA"),
        Cmd(name: "Sport", hex: "D706A30002AB"),
        Cmd(name: "Mode 4", hex: "D706A30003AC"),
        Cmd(name: "Mode 5", hex: "D706A30004AD"),
        Cmd(name: "Mode 6", hex: "D706A30005AE"),
        Cmd(name: "Mode 7", hex: "D706A30006AF"),
        Cmd(name: "Mode 8", hex: "D706A30007B0"),
        Cmd(name: "Mode 9", hex: "D706A30008B1"),
        Cmd(name: "Mode -", hex: "D706A30009B2"),
    ]
    static let lock = [
        Cmd(name: "Lock", hex: "D707A0000101A9"),
        Cmd(name: "Unlock", hex: "D707A0000301AB"),
    ]
    /// Zwei Sperr-Varianten: A = kurzer A0-Befehl (SoHacks Gen 2), B = langer A000-Befehl.
    /// Je nach Firmware reagiert der Roller nur auf eine davon.
    static let lockA = [
        Cmd(name: "Lock A", hex: "D706A00001A7"),
        Cmd(name: "Unlock A", hex: "D706A00000A6"),
    ]
    static let lockB = [
        Cmd(name: "Lock B", hex: "D707A0000101A9"),
        Cmd(name: "Unlock B", hex: "D707A0000301AB"),
    ]
}

extension Commands {
    /// Sperr-/Entsperr-Befehl für die Parkplatz-Automatik je nach Modell.
    static func parkPair(_ modelId: String) -> (lock: Cmd, unlock: Cmd) {
        let pair = modelId == "so4pro2" ? lockA : lock
        return (pair[0], pair[1])
    }
}

let SPEED_MIN = 8
let SPEED_MAX = 30
let MAX_RECONNECT = 4

func clampInt(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(max(v, lo), hi) }

func speedLimitFrame(_ kmh: Int) -> Data {
    let v = clampInt(kmh, 0, 6000) * 10
    let hi = (v >> 8) & 0xFF
    let lo = v & 0xFF
    let sum = (0x07 + 0xA9 + hi + lo) & 0xFF
    return Data([0xD7, 0x07, 0xA9, 0x00, UInt8(hi), UInt8(lo), UInt8(sum)])
}

/// Advanced-Mode-Frame D7 06 A3 00 <Wert> <Prüfsumme>, Wert 0–254 (wie SoHacks' Advanced-Dropdown).
func advancedModeFrame(_ mode: Int) -> Data {
    let v = clampInt(mode, 0, 254)
    let sum = (0x06 + 0xA3 + 0x00 + v) & 0xFF
    return Data([0xD7, 0x06, 0xA3, 0x00, UInt8(v), UInt8(sum)])
}

func hexBytes(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02X", $0) }.joined() }
func hexData(_ data: Data) -> String { hexBytes([UInt8](data)) }

func spacedHex(_ hex: String) -> String {
    var out = ""
    for (i, c) in hex.enumerated() {
        if i > 0 && i % 2 == 0 { out.append(" ") }
        out.append(c)
    }
    return out
}

func hexToData(_ input: String) -> Data? {
    let clean = input.replacingOccurrences(of: "0x", with: "", options: .caseInsensitive).filter { $0.isHexDigit }
    if clean.isEmpty || clean.count % 2 != 0 { return nil }
    var bytes: [UInt8] = []
    var i = clean.startIndex
    while i < clean.endIndex {
        let j = clean.index(i, offsetBy: 2)
        guard let b = UInt8(clean[i..<j], radix: 16) else { return nil }
        bytes.append(b)
        i = j
    }
    return Data(bytes)
}

struct FrameInfo: Equatable {
    let hex: String
    let count: Int
}

final class FrameParser {
    private var buf: [Int] = []

    func feed(_ data: Data) -> [[Int]] {
        var out: [[Int]] = []
        for b in data { buf.append(Int(b)) }
        if buf.count > 1024 { buf.removeAll() }
        while buf.count >= 2 {
            guard let start = buf.firstIndex(where: { $0 == 0xD5 || $0 == 0xD7 }) else {
                buf.removeAll()
                break
            }
            if start > 0 { buf.removeFirst(start) }
            if buf.count < 2 { break }
            let len = buf[0] == 0xD5 ? 21 : buf[1]
            if len < 4 || len > 64 {
                buf.removeFirst()
                continue
            }
            if buf.count < len { break }
            out.append(Array(buf[0..<len]))
            buf.removeFirst(len)
        }
        return out
    }

    func reset() { buf.removeAll() }
}

struct SpeedSource {
    let cmd: Int?
    let offset: Int
    let bytes: Int
    let div: Double
}

func parseSpeedSource(cmd: String, offset: String, bytes: String, div: String) -> SpeedSource {
    let t: (String) -> String = { $0.trimmingCharacters(in: .whitespaces) }
    return SpeedSource(
        cmd: Int(t(cmd), radix: 16),
        offset: Int(t(offset)) ?? 5,
        bytes: Int(t(bytes)) ?? 2,
        div: Double(t(div).replacingOccurrences(of: ",", with: ".")) ?? 10
    )
}

func extractSpeed(_ frame: [Int], _ s: SpeedSource) -> Double? {
    if frame.count < 3 { return nil }
    if (s.bytes != 1 && s.bytes != 2) || s.div == 0 || s.offset < 0 { return nil }
    if frame.count < s.offset + s.bytes { return nil }
    if let want = s.cmd, want != frame[2], frame[0] != 0xD5 { return nil }
    var raw = 0
    for i in 0..<s.bytes { raw = (raw << 8) | frame[s.offset + i] }
    let v = Double(raw) / s.div
    return v.isFinite ? v : nil
}
