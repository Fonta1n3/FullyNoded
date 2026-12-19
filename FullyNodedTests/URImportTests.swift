//
//  URImportTests.swift
//  FullyNodedTests
//
//  Importing a key from a BC-UR QR (crypto-account, crypto-hdkey, crypto-output) must give the
//  master key's fingerprint in the descriptor's origin. Keys are the BIP84/86 test vector's, so
//  the expected descriptors are the ones Fully Noded makes from the same seed words.
//

import XCTest
@testable import FullyNoded

final class URImportTests: KeyTestCase {

    private let master: UInt32 = 0x73c5da0a
    private var masterKey: String { Keys.masterKey(words: Vectors.words, coinType: "0", passphrase: "")! }
    private var bip84Xpub: String { Keys.xpub(path: "m/84'/0'/0'", masterKey: masterKey)! }
    private var bip86Xpub: String { Keys.xpub(path: "m/86'/0'/0'", masterKey: masterKey)! }
    private var bip44Xpub: String { Keys.xpub(path: "m/44'/0'/0'", masterKey: masterKey)! }

    // MARK: AirGap Vault

    /// AirGap Vault's "Sparrow" QR (bc-ur-generator.ts in airgap-angular-components) puts the
    /// account xpub's own fingerprint in the key's origin, and the master's only at the account
    /// level. Fully Noded used to take the origin's, which is why the reported wallet showed
    /// `[<xpub's own fingerprint>/84h/0h/0h]`.
    func testAirGapAccountGivesTheMasterFingerprint() throws {
        let ownFingerprint = fingerprint(ofXpub: bip84Xpub)
        XCTAssertNotEqual(ownFingerprint, master)

        let ur = accountUR(master: master, outputs: [[404]], xpub: bip84Xpub, path: [84, 0, 0], originFingerprint: ownFingerprint)
        let (descriptors, error) = URHelper.parseUr(urString: ur)

        XCTAssertNil(error)
        XCTAssertEqual(descriptors, ["wpkh([73c5da0a/84'/0'/0']\(bip84Xpub)/0/*)"])
        XCTAssertFalse(try XCTUnwrap(descriptors?.first).contains(URHelper.fingerprintHex(ownFingerprint)))
    }

    /// The same descriptor Fully Noded makes from the seed words itself, so a wallet imported
    /// from AirGap Vault matches one made from its words.
    func testAirGapAccountMatchesTheDescriptorFromTheSeedWords() throws {
        let fromWords = try XCTUnwrap(Keys.descriptorsFromSigner(signer: Vectors.words, passphrase: nil).0)
        let ur = accountUR(master: master, outputs: [[404]], xpub: bip84Xpub, path: [84, 0, 0], originFingerprint: fingerprint(ofXpub: bip84Xpub))
        let imported = try XCTUnwrap(URHelper.parseUr(urString: ur).descriptors?.first)

        XCTAssertEqual(Descriptor(imported).fingerprint, Descriptor(fromWords).fingerprint)
        XCTAssertEqual(Descriptor(imported).accountXpub, Descriptor(fromWords).accountXpub)
        XCTAssertEqual(Descriptor(imported).derivation.replacingOccurrences(of: "h", with: "'"),
                       Descriptor(fromWords).derivation.replacingOccurrences(of: "h", with: "'"))
    }

    /// AirGap Vault also exports legacy and taproot accounts this way. Taproot accounts used to
    /// import nothing at all.
    func testAirGapLegacyAndTaprootAccounts() {
        let legacy = accountUR(master: master, outputs: [[403]], xpub: bip44Xpub, path: [44, 0, 0], originFingerprint: fingerprint(ofXpub: bip44Xpub))
        XCTAssertEqual(URHelper.parseUr(urString: legacy).descriptors, ["pkh([73c5da0a/44'/0'/0']\(bip44Xpub)/0/*)"])

        let taproot = accountUR(master: master, outputs: [[409]], xpub: bip86Xpub, path: [86, 0, 0], originFingerprint: fingerprint(ofXpub: bip86Xpub))
        XCTAssertEqual(URHelper.parseUr(urString: taproot).descriptors, ["tr([73c5da0a/86'/0'/0']\(bip86Xpub)/0/*)"])
    }

    // MARK: Other accounts

    /// Keystone and others put the master fingerprint in both places, or only at the account level.
    func testSpecAccountsStillImport() {
        for origin in [master, nil] as [UInt32?] {
            let ur = accountUR(master: master, outputs: [[404]], xpub: bip84Xpub, path: [84, 0, 0], originFingerprint: origin)
            XCTAssertEqual(URHelper.parseUr(urString: ur).descriptors, ["wpkh([73c5da0a/84'/0'/0']\(bip84Xpub)/0/*)"])
        }
    }

    /// Every output in the account comes back, nested scripts included, each with the master's fingerprint.
    func testEveryOutputInAnAccount() throws {
        let ur = accountUR(master: master, outputs: [[403], [400, 404], [404], [409]], xpub: bip84Xpub, path: [84, 0, 0], originFingerprint: master)
        let descriptors = try XCTUnwrap(URHelper.parseUr(urString: ur).descriptors)

        XCTAssertEqual(descriptors.map { String($0.prefix(while: { $0 != "[" })) }, ["pkh(", "sh(wpkh(", "wpkh(", "tr("])
        XCTAssertTrue(descriptors.allSatisfy { $0.contains("[73c5da0a/84'/0'/0']") })
    }

    /// A fingerprint is 4 bytes: one starting with a zero byte keeps all eight hex digits.
    func testMasterFingerprintKeepsLeadingZeros() {
        let ur = accountUR(master: 0x0000abcd, outputs: [[404]], xpub: bip84Xpub, path: [84, 0, 0], originFingerprint: nil)
        XCTAssertEqual(URHelper.parseUr(urString: ur).descriptors, ["wpkh([0000abcd/84'/0'/0']\(bip84Xpub)/0/*)"])
    }

    func testAccountWithoutAFingerprintIsRefused() {
        let ur = accountUR(master: 0, outputs: [[404]], xpub: bip84Xpub, path: [84, 0, 0], originFingerprint: nil)
        XCTAssertNil(URHelper.parseUr(urString: ur).descriptors)
        XCTAssertEqual(URHelper.parseUr(urString: ur).error, "Unable to decode the master key fingerprint.")
    }

    /// Fully Noded's own account export reads back as the descriptor it came from.
    func testFullyNodedsOwnAccountExportRoundTrips() throws {
        let descriptor = "wpkh([73c5da0a/84'/0'/0']\(bip84Xpub)/0/*)"
        let ur = try XCTUnwrap(URHelper.descriptorToUrAccount(Descriptor(descriptor)))
        XCTAssertEqual(URHelper.parseUr(urString: ur).descriptors, [descriptor])
    }

    // MARK: A key alone

    /// A key alone has no master fingerprint to fall back on: one naming itself is refused, not
    /// imported with a fingerprint no signer will recognise.
    func testLoneKeyNamingItselfIsRefused() {
        let hdkey = hdkeyCBOR(xpub: bip84Xpub, path: [84, 0, 0], originFingerprint: fingerprint(ofXpub: bip84Xpub))
        let asHdkey = try! UR(type: "crypto-hdkey", cbor: hdkey).string
        let asOutput = try! UR(type: "crypto-output", cbor: .tagged(404, .tagged(.hdKey, hdkey))).string

        for ur in [asHdkey, asOutput] {
            let (descriptors, error) = URHelper.parseUr(urString: ur)
            XCTAssertNil(descriptors)
            XCTAssertEqual(error, URHelper.originNamesItselfError)
        }
    }

    func testLoneKeyWithTheMasterFingerprintImports() {
        let hdkey = hdkeyCBOR(xpub: bip84Xpub, path: [84, 0, 0], originFingerprint: master)
        let asHdkey = try! UR(type: "crypto-hdkey", cbor: hdkey).string
        let asOutput = try! UR(type: "crypto-output", cbor: .tagged(404, .tagged(.hdKey, hdkey))).string

        for ur in [asHdkey, asOutput] {
            XCTAssertEqual(URHelper.parseUr(urString: ur).descriptors, ["wpkh([73c5da0a/84'/0'/0']\(bip84Xpub)/0/*)"])
        }
    }

    // MARK: Building URs

    /// First 4 bytes of HASH160 of the xpub's public key: what AirGap Vault puts in the origin.
    private func fingerprint(ofXpub xpub: String) -> UInt32 {
        let keyData = URHelper.extractExtendedKey(xpub).keyData!
        return SPHashFN.hash160(keyData).prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
    }

    /// An hdkey as AirGap Vault encodes one: key, chain code, origin (hardened steps, a source
    /// fingerprint, depth) and the parent fingerprint.
    private func hdkeyCBOR(xpub: String, path: [UInt64], originFingerprint: UInt32?) -> CBOR {
        let parts = URHelper.extractExtendedKey(xpub)
        var origin = Map()
        origin.insert(CBOR.unsigned(1), CBOR.array(path.flatMap { [CBOR.unsigned($0), CBOR(booleanLiteral: true)] }))
        if let originFingerprint = originFingerprint {
            origin.insert(CBOR.unsigned(2), CBOR.unsigned(UInt64(originFingerprint)))
        }
        origin.insert(CBOR.unsigned(3), CBOR.unsigned(UInt64(path.count)))

        var hdkey = Map()
        hdkey.insert(CBOR.unsigned(3), CBOR.bytes(parts.keyData!))
        hdkey.insert(CBOR.unsigned(4), CBOR.bytes(parts.chaincode!))
        hdkey.insert(CBOR.unsigned(6), CBOR.tagged(.derivationPath, .map(origin)))
        hdkey.insert(CBOR.unsigned(8), CBOR.unsigned(UInt64(parts.parentFingerprint!.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })))
        return .map(hdkey)
    }

    /// A crypto-account holding the same key once per script, each script given as its tags
    /// from the outside in ([400, 404] is sh(wpkh())).
    private func accountUR(master: UInt32, outputs: [[Tag]], xpub: String, path: [UInt64], originFingerprint: UInt32?) -> String {
        let key = CBOR.tagged(.hdKey, hdkeyCBOR(xpub: xpub, path: path, originFingerprint: originFingerprint))
        let scripts = outputs.map { tags in tags.reversed().reduce(key) { CBOR.tagged($1, $0) } }
        var account = Map()
        account.insert(CBOR.unsigned(1), CBOR.unsigned(UInt64(master)))
        account.insert(CBOR.unsigned(2), CBOR.array(scripts))
        return try! UR(type: "crypto-account", cbor: .map(account)).string
    }
}
