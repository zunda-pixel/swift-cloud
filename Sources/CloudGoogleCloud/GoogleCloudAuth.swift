import AsyncHTTPClient
import CloudCore
import Crypto
import Foundation
import NIOCore
import NIOFoundationCompat
import _CryptoExtras

extension GoogleCloud {
    public actor Auth {
        public enum AuthError: Swift.Error {
            case credentialsNotFound
            case invalidCredentials(String)
            case tokenExchangeFailed(String)
        }

        public static let shared = Auth()

        struct Token {
            let value: String
            let expiresAt: Date
        }

        private var cached: Token?

        public func accessToken() async throws -> String {
            if let cached, cached.expiresAt.timeIntervalSinceNow > 60 {
                return cached.value
            }
            let credentials = try Self.loadCredentials()
            let token = try await Self.exchange(credentials)
            cached = token
            return token.value
        }
    }
}

extension GoogleCloud.Auth {
    enum Credentials {
        case serviceAccount(clientEmail: String, privateKey: String, tokenUri: String)
        case authorizedUser(clientId: String, clientSecret: String, refreshToken: String)
    }

    static func loadCredentials() throws -> Credentials {
        let env = Context.environment
        if let path = env["GOOGLE_APPLICATION_CREDENTIALS"], !path.isEmpty {
            return try parseCredentialsFile(at: path)
        }
        let defaultPath = "\(Files.userHomeDirectoryPath())/.config/gcloud/application_default_credentials.json"
        if Files.fileExists(atPath: defaultPath) {
            return try parseCredentialsFile(at: defaultPath)
        }
        throw AuthError.credentialsNotFound
    }

    private static func parseCredentialsFile(at path: String) throws -> Credentials {
        let data = try Files.readFile(atPath: path)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AuthError.invalidCredentials("Could not parse JSON at \(path)")
        }
        let type = (json["type"] as? String) ?? ""
        switch type {
        case "service_account":
            guard
                let clientEmail = json["client_email"] as? String,
                let privateKey = json["private_key"] as? String
            else {
                throw AuthError.invalidCredentials("Service account missing client_email or private_key")
            }
            let tokenUri = (json["token_uri"] as? String) ?? "https://oauth2.googleapis.com/token"
            return .serviceAccount(clientEmail: clientEmail, privateKey: privateKey, tokenUri: tokenUri)
        case "authorized_user":
            guard
                let clientId = json["client_id"] as? String,
                let clientSecret = json["client_secret"] as? String,
                let refreshToken = json["refresh_token"] as? String
            else {
                throw AuthError.invalidCredentials("Authorized user missing client_id, client_secret, or refresh_token")
            }
            return .authorizedUser(clientId: clientId, clientSecret: clientSecret, refreshToken: refreshToken)
        default:
            throw AuthError.invalidCredentials("Unsupported credential type: \(type)")
        }
    }
}

extension GoogleCloud.Auth {
    private static let scope = "https://www.googleapis.com/auth/cloud-platform"

    static func exchange(_ credentials: Credentials) async throws -> Token {
        switch credentials {
        case let .serviceAccount(clientEmail, privateKey, tokenUri):
            let assertion = try buildAssertion(clientEmail: clientEmail, privateKey: privateKey, audience: tokenUri)
            let body = "grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=\(assertion)"
            return try await postForToken(url: tokenUri, body: body)
        case let .authorizedUser(clientId, clientSecret, refreshToken):
            let body =
                "grant_type=refresh_token"
                + "&client_id=\(percentEncode(clientId))"
                + "&client_secret=\(percentEncode(clientSecret))"
                + "&refresh_token=\(percentEncode(refreshToken))"
            return try await postForToken(url: "https://oauth2.googleapis.com/token", body: body)
        }
    }

    static func buildAssertion(clientEmail: String, privateKey: String, audience: String) throws -> String {
        let header: [String: String] = ["alg": "RS256", "typ": "JWT"]
        let now = Date()
        let claims: [String: Any] = [
            "iss": clientEmail,
            "scope": scope,
            "aud": audience,
            "iat": Int(now.timeIntervalSince1970),
            "exp": Int(now.timeIntervalSince1970) + 3600,
        ]
        let headerData = try JSONSerialization.data(withJSONObject: header, options: [.sortedKeys])
        let claimsData = try JSONSerialization.data(withJSONObject: claims, options: [.sortedKeys])
        let signingInput = "\(headerData.base64URLEncodedString()).\(claimsData.base64URLEncodedString())"
        let key = try _RSA.Signing.PrivateKey(pemRepresentation: privateKey)
        let signature = try key.signature(for: Data(signingInput.utf8), padding: .insecurePKCS1v1_5)
        return "\(signingInput).\(signature.rawRepresentation.base64URLEncodedString())"
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int
    }

    private struct ErrorResponse: Decodable {
        let error: String?
        let error_description: String?
    }

    private static func postForToken(url: String, body: String) async throws -> Token {
        var request = HTTPClientRequest(url: url)
        request.method = .POST
        request.headers.add(name: "Content-Type", value: "application/x-www-form-urlencoded")
        request.body = .bytes(ByteBuffer(string: body))
        let response = try await HTTPClient.shared.execute(request, timeout: .seconds(30))
        let buffer = try await response.body.collect(upTo: 64 * 1024)
        let data = Data(buffer: buffer)
        guard response.status == .ok else {
            let detail = (try? JSONDecoder().decode(ErrorResponse.self, from: data))
                .flatMap { "\($0.error ?? ""): \($0.error_description ?? "")" }
                ?? String(data: data, encoding: .utf8) ?? ""
            throw AuthError.tokenExchangeFailed("HTTP \(response.status.code): \(detail)")
        }
        let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        return Token(
            value: decoded.access_token,
            expiresAt: Date().addingTimeInterval(TimeInterval(decoded.expires_in))
        )
    }
}

private func percentEncode(_ string: String) -> String {
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "+&=")
    return string.addingPercentEncoding(withAllowedCharacters: allowed) ?? string
}

extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
