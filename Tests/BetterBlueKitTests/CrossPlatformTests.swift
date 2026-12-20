//
//  CrossPlatformTests.swift
//  BetterBlueKitTests
//
//  Cross-platform regression tests verifying platform-agnostic behavior across
//  Apple, Linux, Windows, and Android runtimes.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import BetterBlueKit

@Suite("Cross-Platform Compatibility Tests")
struct CrossPlatformTests {

    @Test("TroubleshootingDocument bundled resource matches embedded fallback")
    func testTroubleshootingDocumentParity() {
        let bundled = TroubleshootingDocument.loadBundledMarkdown()
        #expect(bundled != nil, "Expected bundled Troubleshooting.md to be discoverable during tests")
        if let bundled {
            #expect(
                bundled.trimmingCharacters(in: .whitespacesAndNewlines)
                    == TroubleshootingDocument.embeddedMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        #expect(!TroubleshootingDocument.markdown.isEmpty)
        #expect(TroubleshootingDocument.sections.count >= 4)
        #expect(TroubleshootingDocument.sections.contains { $0.title == "Supported Regions" })
    }

    @Test("extractNumber rejects JSON booleans and parses numeric values")
    func testExtractNumberBooleanDisambiguation() throws {
        let jsonData = Data(#"{"flagTrue": true, "flagFalse": false, "intVal": 42, "doubleVal": 72.5, "strVal": "99"}"#.utf8)
        let object = try #require(try JSONSerialization.jsonObject(with: jsonData) as? [String: Any])

        let intFromTrue: Int? = extractNumber(from: object["flagTrue"])
        let intFromFalse: Int? = extractNumber(from: object["flagFalse"])
        let doubleFromTrue: Double? = extractNumber(from: object["flagTrue"])
        let boolFromTrue: Bool? = extractNumber(from: object["flagTrue"])
        let intVal: Int? = extractNumber(from: object["intVal"])
        let doubleVal: Double? = extractNumber(from: object["doubleVal"])
        let strVal: Int? = extractNumber(from: object["strVal"])

        #expect(intFromTrue == nil)
        #expect(intFromFalse == nil)
        #expect(doubleFromTrue == nil)
        #expect(boolFromTrue == true)
        #expect(intVal == 42)
        #expect(doubleVal == 72.5)
        #expect(strVal == 99)
    }

    @Test("EuropeCCILogin isolated sessions share in-memory ephemeral cookies")
    func testEuropeIsolatedCookieStorageIsSharedAndIsolated() throws {
        let baseConfig = URLSessionConfiguration.ephemeral
        let (authA, noRedirectA) = makeIsolatedLoginSessions(from: baseConfig)
        let (authB, noRedirectB) = makeIsolatedLoginSessions(from: baseConfig)
        defer {
            authA.finishTasksAndInvalidate()
            noRedirectA.finishTasksAndInvalidate()
            authB.finishTasksAndInvalidate()
            noRedirectB.finishTasksAndInvalidate()
        }

        let storageA = try #require(authA.configuration.httpCookieStorage)
        let noRedirectStorageA = try #require(noRedirectA.configuration.httpCookieStorage)
        let storageB = try #require(authB.configuration.httpCookieStorage)

        #expect(storageA === noRedirectStorageA)
        #expect(storageA !== storageB)

        let cookieURL = try #require(URL(string: "https://idpconnect-eu.hyundai.com/auth"))
        let cookie = try #require(HTTPCookie(properties: [
            .domain: "idpconnect-eu.hyundai.com",
            .path: "/",
            .name: "bbk_test_session",
            .value: "isolated-value"
        ]))
        storageA.setCookie(cookie)

        #expect(noRedirectStorageA.cookies(for: cookieURL)?.contains { $0.name == "bbk_test_session" } == true)
        #expect(storageB.cookies(for: cookieURL)?.contains { $0.name == "bbk_test_session" } != true)
    }

    @Test("Pure-Swift RSA PKCS#1 v1.5 encryption produces modulus-sized output")
    func testPureSwiftRSAEncryption() throws {
        // Synthetic 128-byte (1024-bit) odd modulus and standard exponent 65537
        var modulusBytes = [UInt8](repeating: 0xAA, count: 128)
        modulusBytes[0] = 0xD5
        modulusBytes[127] = 0x01
        let modulus = Data(modulusBytes)
        let exponent = Data([0x01, 0x00, 0x01])
        let plaintext = Data("hunter2".utf8)

        let cipher1 = try #require(
            APIClientBase.rsaEncryptPKCS1PureSwift(plaintext: plaintext, modulus: modulus, exponent: exponent)
        )
        let cipher2 = try #require(
            APIClientBase.rsaEncryptPKCS1PureSwift(plaintext: plaintext, modulus: modulus, exponent: exponent)
        )

        #expect(cipher1.count == modulus.count)
        #expect(cipher2.count == modulus.count)
        // Random PKCS#1 v1.5 padding ensures two encryptions of the same plaintext differ.
        #expect(cipher1 != cipher2)
    }
}
