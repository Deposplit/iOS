import CryptoKit
import Foundation

/// A contact payload spread over several QR codes shown one after the other in a loop.
///
/// Post-quantum keys make the payload about 4.4 KB, and a single QR code holds 2,953 bytes at the very
/// most. A frame is `deposplit:<index>/<count>:<id>:<data>`: the index counts from 1, and the id is the
/// first 8 bytes of the whole payload's SHA-256 in hex, so frames of two payloads cannot be mixed and a
/// complete sequence can be checked.
///
/// Android's `QrFrames.kt` and phon's `QrFrames.scala` must split a payload into the very same frames.
/// It lives in the hexagon, where theirs live in the app, because this is where Swift Testing can reach
/// it: the app target has no tests.
public enum QrFrames {
    /// How long a frame stays on screen. Four changes a second are at most two flashes, below the three
    /// that WCAG allows, so speeding this up is limited to 0.167 s.
    public static let frameDuration: TimeInterval = 0.25

    private static let maxDataBytes = 500

    /// `json` is a `QrPayload` as the app encodes it.
    public static func split(_ json: String) -> [String] {
        let text = Array(escapingNonASCII(json).utf8)
        guard !text.isEmpty else { return [] }
        let id = identifier(of: text)
        // Even lengths rather than a short last frame, so every code has the same number of modules.
        let size = ceilDiv(text.count, ceilDiv(text.count, maxDataBytes))
        let chunks = stride(from: 0, to: text.count, by: size).map { text[$0..<min($0 + size, text.count)] }
        return chunks.enumerated().map { index, chunk in
            "deposplit:\(index + 1)/\(chunks.count):\(id):" + String(decoding: chunk, as: UTF8.self)
        }
    }

    static func identifier(of text: [UInt8]) -> String {
        SHA256.hash(data: text).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// JSON allows any character of a string to be written as `\uXXXX`, so this changes nothing about
    /// what the payload says. It keeps every frame plain ASCII: a pseudonym cannot be cut in the middle
    /// of a character, and no scanner has to guess an encoding.
    private static func escapingNonASCII(_ json: String) -> String {
        json.utf16.map { unit in
            unit < 0x80 ? String(UnicodeScalar(UInt8(unit))) : String(format: "\\u%04x", unit)
        }.joined()
    }

    private static func ceilDiv(_ a: Int, _ b: Int) -> Int { (a + b - 1) / b }
}

/// Puts the frames of `QrFrames` back together, in whatever order the camera catches them.
public struct QrFrameCollector: Sendable {
    public enum Outcome: Equatable, Sendable {
        /// Not one of Deposplit's codes.
        case notAFrame
        case collecting(collected: Int, count: Int)
        case complete(String)
    }

    private var id = ""
    private var count = 0
    private var parts: [Int: String] = [:]

    public init() {}

    /// A frame of another payload starts over, since the other phone may have changed what it shows. Any
    /// other code is ignored once a sequence has begun: it is merely in view too.
    public mutating func accept(_ raw: String) -> Outcome {
        guard let frame = Frame(raw) else {
            return parts.isEmpty ? .notAFrame : .collecting(collected: parts.count, count: count)
        }
        if frame.id != id || frame.count != count {
            id = frame.id
            count = frame.count
            parts = [:]
        }
        parts[frame.index] = frame.data
        guard parts.count == count else { return .collecting(collected: parts.count, count: count) }

        let payload = (1...count).compactMap { parts[$0] }.joined()
        let intact = QrFrames.identifier(of: Array(payload.utf8)) == id
        let outcome: Outcome = intact ? .complete(payload) : .collecting(collected: 0, count: count)
        self = QrFrameCollector()
        return outcome
    }
}

private struct Frame {
    let index: Int
    let count: Int
    let id: String
    let data: String

    init?(_ raw: String) {
        guard raw.utf8.allSatisfy({ (0x20...0x7e).contains($0) }) else { return nil }
        let fields = raw.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
        guard fields.count == 4, fields[0] == "deposplit", !fields[3].isEmpty,
              fields[2].count == 16, fields[2].allSatisfy({ $0.isHexDigit && !$0.isUppercase })
        else { return nil }
        let position = fields[1].split(separator: "/", omittingEmptySubsequences: false)
        // Two digits bound what a hostile code can make this device collect.
        guard position.count == 2, position.allSatisfy({ $0.count <= 2 && $0.allSatisfy(\.isNumber) }),
              let index = Int(position[0]), let count = Int(position[1]), index >= 1, index <= count
        else { return nil }
        self.index = index
        self.count = count
        self.id = String(fields[2])
        self.data = String(fields[3])
    }
}
