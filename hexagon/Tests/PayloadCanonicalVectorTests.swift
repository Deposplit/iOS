import Testing
@testable import hexagon
import Foundation
import CryptoKit

// Cross-platform interop vector for PayloadCanonical.forOpen's byte construction — mirrors the
// existing hand-derived SSS test vectors (ShamirTest.kt / ShamirSecretSharingTests.swift).
// ML-DSA-65 sign/verify interop across BouncyCastle/CryptoKit is proven by verifying the signatures
// in BouncyCastleVectors.swift; what this vector actually exercises is the *canonical byte
// construction* itself — a field-order or encoding slip on any one platform would silently produce a
// different signature than the other three even though each platform's own sign/verify round-trips
// fine internally.
//
// Identical fixed inputs, keypair, and expected outputs are checked into
// deposplit.com/hexagons/relay/src/test/scala/value_objects/PayloadCanonicalVectorTests.scala,
// deposplit.com/hexagons/phon/src/test/scala/value_objects/svo/PayloadCanonicalVectorTests.scala
// and Android/hexagon/src/test/kotlin/com/deposplit/value_objects/PayloadCanonicalVectorTest.kt.
// All four must produce byte-identical canonical bytes, and the three on BouncyCastle the same
// signature for the same 32-byte private key seed.

// Private key seed: bytes 0x00..0x1f. Not a real identity — a fixed, reproducible fixture.
private let privateKeySeed = Data((0..<32).map { UInt8($0) })
private let expectedPublicKeySha256 = "d666806e11cee19a7c989f7445f90dd419cf4d2d51db8c0fdb4c0f0a542238c9"

private let fixtureSecretId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
private let fixtureRecipientKey = Data(repeating: 0x02, count: 32)
// Any non-empty bytes will do: this vector checks the canonical construction, not the box that seals a label.
private let fixtureSealedLabel = Data([6, 7, 8, 9, 10])
private let fixtureSecretCreatedAt: Date = {
    let f = ISO8601DateFormatter()
    return f.date(from: "2026-01-01T00:00:00Z")!
}()
private let fixtureCiphertext = Data([1, 2, 3, 4, 5])
// k/n, then mimeType — each appended at the end of the field sequence in turn, so the fields
// above are byte-identical to the vector that predates them.
private let fixtureK = 2
private let fixtureN = 3
private let fixtureMimeType = MimeType("text/plain")

private func fixedPrivateKey() throws -> MLDSA65.PrivateKey {
    try MLDSA65.PrivateKey(seedRepresentation: privateKeySeed, publicKey: nil)
}

@Test func forOpenProducesTheFixedCanonicalBytes() {
    let canon = PayloadCanonical.forOpen(
        secretId: fixtureSecretId, transactionType: .deposit, recipientKey: fixtureRecipientKey,
        sealedLabel: fixtureSealedLabel, secretCreatedAt: fixtureSecretCreatedAt, ciphertext: fixtureCiphertext,
        k: fixtureK, n: fixtureN, mimeType: fixtureMimeType
    )
    let expected = "11111111-1111-1111-1111-111111111111\ndeposit\nAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI\nBgcICQo=\n1767225600000\nAQIDBAU=\n2\n3\ntext/plain"
    #expect(String(data: canon, encoding: .utf8) == expected)
}

// NOTE: CryptoKit signs hedged (randomized) for fault-attack resistance — signature bytes differ from
// the deterministic ones BouncyCastle made for these vectors, even for the same seed and message.
// Cross-library sign byte-identity therefore cannot be checked here. Instead: (a) the canonical
// bytes test above confirms field-order/encoding is identical on all platforms; (b) the
// verification test below confirms CryptoKit accepts a BouncyCastle-produced signature;
// (c) this test confirms CryptoKit's public key derivation matches and its own signatures verify.
@Test func signingWithTheFixedSeedDerivesTheExpectedPublicKeyAndProducesAVerifiableSignature() throws {
    let canon = PayloadCanonical.forOpen(
        secretId: fixtureSecretId, transactionType: .deposit, recipientKey: fixtureRecipientKey,
        sealedLabel: fixtureSealedLabel, secretCreatedAt: fixtureSecretCreatedAt, ciphertext: fixtureCiphertext,
        k: fixtureK, n: fixtureN, mimeType: fixtureMimeType
    )
    let privateKey = try fixedPrivateKey()
    let digest = SHA256.hash(data: privateKey.publicKey.rawRepresentation)
    #expect(digest.map { String(format: "%02x", $0) }.joined() == expectedPublicKeySha256)

    let signature = try privateKey.signature(for: canon)
    #expect(privateKey.publicKey.isValidSignature(signature, for: canon))
}

@Test func theFixedSignatureVerifiesAgainstTheFixedPublicKey() throws {
    let canon = PayloadCanonical.forOpen(
        secretId: fixtureSecretId, transactionType: .deposit, recipientKey: fixtureRecipientKey,
        sealedLabel: fixtureSealedLabel, secretCreatedAt: fixtureSecretCreatedAt, ciphertext: fixtureCiphertext,
        k: fixtureK, n: fixtureN, mimeType: fixtureMimeType
    )
    let publicKey = try fixedPrivateKey().publicKey
    #expect(publicKey.isValidSignature(vectorOpenSignature, for: canon))
}

// ---------------------------------------------------------------------------
// forOpen for a withdrawal — every optional field absent, so four trailing empty lines.
// ---------------------------------------------------------------------------

private func withdrawalCanonical() -> Data {
    PayloadCanonical.forOpen(
        secretId: fixtureSecretId, transactionType: .withdrawal, recipientKey: fixtureRecipientKey,
        sealedLabel: fixtureSealedLabel, secretCreatedAt: fixtureSecretCreatedAt, ciphertext: nil
    )
}

@Test func forOpenForAWithdrawalProducesTheFixedCanonicalBytes() {
    let expected = "11111111-1111-1111-1111-111111111111\nwithdrawal\nAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI\nBgcICQo=\n1767225600000\n\n\n\n"
    #expect(String(data: withdrawalCanonical(), encoding: .utf8) == expected)
}

@Test func theFixedWithdrawalSignatureVerifiesAgainstTheFixedPublicKey() throws {
    let publicKey = try fixedPrivateKey().publicKey
    #expect(publicKey.isValidSignature(vectorWithdrawalSignature, for: withdrawalCanonical()))
}

// ---------------------------------------------------------------------------
// forRotation — same cross-platform-interop purpose as forOpen above, using the
// same fixed private key seed. Identical fixture checked into
// deposplit.com/hexagons/relay/src/test/scala/value_objects/PayloadCanonicalVectorTests.scala
// and Android's PayloadCanonicalVectorTest.kt. Closes the gap this file's own comment used to
// flag: forRotation's vector was never added here when the rotation push shipped, and the
// appended newCipherSuite field made recomputing it unavoidable, so it is added properly now.
// ---------------------------------------------------------------------------

private let fixtureRotationRecipientKey = Data(repeating: 0x03, count: 32)
private let fixtureNewVerifyKey = Data(repeating: 0x04, count: 32)
private let fixtureNewEncKey = Data(repeating: 0x05, count: 32)
private let fixtureNewCipherSuite = CipherSuite.current

@Test func forRotationProducesTheFixedCanonicalBytes() {
    let canon = PayloadCanonical.forRotation(recipientKey: fixtureRotationRecipientKey, newVerifyKey: fixtureNewVerifyKey, newEncKey: fixtureNewEncKey, newCipherSuite: fixtureNewCipherSuite)
    let expected = "AwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwM\nBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ\nBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQU\nmldsa65+xwing-v1"
    #expect(String(data: canon, encoding: .utf8) == expected)
}

@Test func theFixedRotationSignatureVerifiesAgainstTheFixedPublicKey() throws {
    let canon = PayloadCanonical.forRotation(recipientKey: fixtureRotationRecipientKey, newVerifyKey: fixtureNewVerifyKey, newEncKey: fixtureNewEncKey, newCipherSuite: fixtureNewCipherSuite)
    let publicKey = try fixedPrivateKey().publicKey
    #expect(publicKey.isValidSignature(vectorRotationSignature, for: canon))
}

// ---------------------------------------------------------------------------
// forHeartbeat — same cross-platform-interop purpose as forOpen above, using the same
// fixed private key seed. Identical fixture checked into
// deposplit.com/hexagons/relay/src/test/scala/value_objects/PayloadCanonicalVectorTests.scala.
// ---------------------------------------------------------------------------

private let fixtureHeartbeatOwnerKey = Data(repeating: 0x06, count: 32)
// Deliberately out of sorted order in the fixture to prove forHeartbeat sorts before joining — a
// naive pass-through would silently disagree with a platform that assembled the list differently.
private let fixtureHeartbeatSecretIds = [
    UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
    UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
    UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
]
// 2026-01-02T03:04:05.678Z — appended as a 4th line, with milliseconds that are not zero.
private let fixtureHeartbeatEmittedAt = Date(timeIntervalSince1970: 1767323045.678)

@Test func forHeartbeatProducesTheFixedCanonicalBytesSortedRegardlessOfInputOrder() {
    let canon = PayloadCanonical.forHeartbeat(ownerKey: fixtureHeartbeatOwnerKey, secretIds: fixtureHeartbeatSecretIds, optedOut: false, emittedAt: fixtureHeartbeatEmittedAt)
    let expected = "BgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgY\n11111111-1111-1111-1111-111111111111,22222222-2222-2222-2222-222222222222,33333333-3333-3333-3333-333333333333\nfalse\n1767323045678"
    #expect(String(data: canon, encoding: .utf8) == expected)
}

@Test func theFixedHeartbeatSignatureVerifiesAgainstTheFixedPublicKey() throws {
    let canon = PayloadCanonical.forHeartbeat(ownerKey: fixtureHeartbeatOwnerKey, secretIds: fixtureHeartbeatSecretIds, optedOut: false, emittedAt: fixtureHeartbeatEmittedAt)
    let publicKey = try fixedPrivateKey().publicKey
    #expect(publicKey.isValidSignature(vectorHeartbeatSignature, for: canon))
}
