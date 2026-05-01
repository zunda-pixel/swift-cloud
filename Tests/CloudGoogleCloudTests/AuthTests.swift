import Foundation
import Testing

@testable import CloudGoogleCloud

@Suite("GoogleCloud Auth")
struct AuthTests {
    @Test func base64URLEncodingStripsPaddingAndReplacesChars() {
        // "subjects?" base64 = "c3ViamVjdHM/" — replace `/` with `_`, no padding
        let data = Data("subjects?".utf8)
        let encoded = data.base64URLEncodedString()
        #expect(!encoded.contains("="))
        #expect(!encoded.contains("/"))
        #expect(!encoded.contains("+"))
        // Round-trip via standard base64 to verify
        let restored =
            encoded
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        var padded = restored
        while padded.count % 4 != 0 { padded += "=" }
        let decoded = Data(base64Encoded: padded)
        #expect(decoded == data)
    }

    @Test func buildAssertionProducesThreeBase64URLSegments() throws {
        // Generate an RSA private key on the fly to keep the test self-contained.
        let pem = try generateRSAPrivateKeyPEM()
        let assertion = try GoogleCloud.Auth.buildAssertion(
            clientEmail: "test@example.iam.gserviceaccount.com",
            privateKey: pem,
            audience: "https://oauth2.googleapis.com/token"
        )
        let parts = assertion.split(separator: ".")
        #expect(parts.count == 3)
        for part in parts {
            #expect(!part.contains("="))
            #expect(!part.contains("/"))
            #expect(!part.contains("+"))
        }
        // Decode the header and verify alg/typ
        var headerB64 = String(parts[0])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while headerB64.count % 4 != 0 { headerB64 += "=" }
        let headerData = try #require(Data(base64Encoded: headerB64))
        let header = try #require(try JSONSerialization.jsonObject(with: headerData) as? [String: String])
        #expect(header["alg"] == "RS256")
        #expect(header["typ"] == "JWT")
    }
}

import _CryptoExtras

private func generateRSAPrivateKeyPEM() throws -> String {
    let key = try _RSA.Signing.PrivateKey(keySize: .bits2048)
    return key.pemRepresentation
}
