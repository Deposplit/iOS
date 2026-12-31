import CryptoKit
import Foundation
import Testing
@testable import hexagon

// The same payload and digest are checked into Android's QrFramesTest.kt and phon's QrFramesSpec.scala,
// so all three split a payload into the very same frames.
private let vectorFramesSha256 = "bf30d6ee5e6dd218cb0b1d0d3bf55481fe950d35328b1698f83a6c63257deb1e"

private func payload(pseudonym: String, length: Int = 1200) -> String {
    let filler = (0..<length).map { String(UnicodeScalar(UInt8(97 + $0 % 26))) }.joined()
    return "{\"v\":1,\"pseudonym\":\"\(pseudonym)\",\"filler\":\"\(filler)\"}"
}

private func pseudonym(in json: String) throws -> String? {
    let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    return object?["pseudonym"] as? String
}

private func acceptAll(_ frames: some Sequence<String>, into collector: inout QrFrameCollector) -> QrFrameCollector.Outcome {
    var outcome = QrFrameCollector.Outcome.notAFrame
    for frame in frames { outcome = collector.accept(frame) }
    return outcome
}

@Test func theFixedPayloadSplitsIntoTheFixedFrames() {
    let frames = QrFrames.split(payload(pseudonym: "Zoë 🔑"))
    #expect(frames.count == 3)
    #expect(frames[0].hasPrefix(#"deposplit:1/3:f609aedd8e2ca4e0:{"v":1,"pseudonym":"Zo\u00eb \ud83d\udd11","filler":"abc"#))
    let digest = SHA256.hash(data: Data(frames.joined(separator: "\n").utf8))
    #expect(digest.map { String(format: "%02x", $0) }.joined() == vectorFramesSha256)
}

@Test func framesAreCollectedInAnyOrder() throws {
    let frames = QrFrames.split(payload(pseudonym: "Zoë 🔑", length: 4300))
    var collector = QrFrameCollector()
    guard case .complete(let json) = acceptAll(frames.reversed(), into: &collector) else {
        Issue.record("expected a complete payload")
        return
    }
    #expect(try pseudonym(in: json) == "Zoë 🔑")
}

@Test func aRepeatedFrameDoesNotCountTwice() {
    let frames = QrFrames.split(payload(pseudonym: "bob"))
    var collector = QrFrameCollector()
    for _ in 0..<3 { #expect(collector.accept(frames[1]) == .collecting(collected: 1, count: frames.count)) }
    #expect(collector.accept(frames[0]) == .collecting(collected: 2, count: frames.count))
}

@Test func aFrameOfAnotherPayloadStartsOver() throws {
    let bob = QrFrames.split(payload(pseudonym: "bob"))
    let eve = QrFrames.split(payload(pseudonym: "eve"))
    var collector = QrFrameCollector()
    _ = acceptAll(bob.dropLast(), into: &collector)
    #expect(collector.accept(eve[0]) == .collecting(collected: 1, count: eve.count))
    guard case .complete(let json) = acceptAll(eve.dropFirst(), into: &collector) else {
        Issue.record("expected a complete payload")
        return
    }
    #expect(try pseudonym(in: json) == "eve")
}

@Test func aSequenceThatDoesNotMatchItsIdIsDroppedAndCanBeReadAgain() {
    let frames = QrFrames.split(payload(pseudonym: "bob"))
    var collector = QrFrameCollector()
    let corrupted = [String(frames[0].dropLast()) + "!"] + Array(frames.dropFirst())
    #expect(acceptAll(corrupted, into: &collector) == .collecting(collected: 0, count: frames.count))
    #expect(acceptAll(frames, into: &collector) == .complete(payload(pseudonym: "bob")))
}

@Test func aForeignCodeIsRefusedButIgnoredOnceASequenceHasBegun() {
    let frames = QrFrames.split(payload(pseudonym: "bob"))
    var collector = QrFrameCollector()
    let foreign = [
        "https://example.com", "deposplit:0/9:0123456789abcdef:x", "deposplit:3/2:0123456789abcdef:x",
        payload(pseudonym: "bob"),
    ]
    for code in foreign { #expect(collector.accept(code) == .notAFrame) }
    _ = collector.accept(frames[0])
    #expect(collector.accept("https://example.com") == .collecting(collected: 1, count: frames.count))
}
