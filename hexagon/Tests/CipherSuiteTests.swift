import Testing
@testable import hexagon

// CipherSuite's wire round-trip, mirroring ShareTransactionType's
// existing String-raw-value pattern.

@Test func cipherSuiteWireValueRoundTrips() {
    #expect(CipherSuite.mlDsa65XWingV1.rawValue == "mldsa65+xwing-v1")
    #expect(CipherSuite(rawValue: "mldsa65+xwing-v1") == .mlDsa65XWingV1)
}

@Test func cipherSuiteRejectsAnUnknownWireValue() {
    #expect(CipherSuite(rawValue: "made-up-suite") == nil)
}

@Test func cipherSuiteDoesNotKnowTheRetiredCurve25519Suite() {
    #expect(CipherSuite(rawValue: "ed25519+x25519-v1") == nil)
}

@Test func cipherSuiteCurrentHasTheKeyLengthsOfMlDsa65AndXWing() {
    #expect(CipherSuite.current == .mlDsa65XWingV1)
    #expect(CipherSuite.current.verifyKeyLength == 1952)
    #expect(CipherSuite.current.encKeyLength == 1216)
}
