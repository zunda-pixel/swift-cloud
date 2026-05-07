import AsyncHTTPClient
import CloudCore
import Foundation
import NIOCore
import NIOFoundationCompat
import NIOHTTP1

extension GoogleCloud {
    public final class Home: HomeProvider {
        public enum HomeError: Swift.Error {
            case requestFailed(status: UInt, body: String)
        }

        private let projectId: String
        private let region: String

        public init(projectId: String, region: String = "us-central1") {
            self.projectId = projectId
            self.region = region
        }

        public func bootstrap(with context: Context) async throws {
            try await ensureBucketExists()
        }

        public func putItem<T: HomeProviderItem>(_ item: T, fileName: String, with context: Context) async throws {
            let bucket = bucketName()
            let key = contextualFileName(fileName, with: context)
            let data = try JSONEncoder().encode(item)
            try await uploadObject(bucket: bucket, key: key, data: data, contentType: "application/json")
        }

        public func getItem<T: HomeProviderItem>(fileName: String, with context: Context) async throws -> T {
            let bucket = bucketName()
            let key = contextualFileName(fileName, with: context)
            let data = try await downloadObject(bucket: bucket, key: key)
            return try JSONDecoder().decode(T.self, from: data)
        }
    }
}

extension GoogleCloud.Home {
    public enum OwnershipError: Swift.Error, CustomStringConvertible {
        case crossProjectCollision(bucket: String, expectedProjectNumber: String, actualProjectNumber: String)
        case projectNumberLookupFailed(String)
        case metadataIncomplete(bucket: String, missingField: String)

        public var description: String {
            switch self {
            case let .crossProjectCollision(bucket, expected, actual):
                return """
                    GCS bucket "\(bucket)" already exists in project number \(actual), \
                    but this stack belongs to project number \(expected). Refusing to write \
                    state into a bucket we do not own. Either delete the stale bucket, or \
                    override Project.home with a custom HomeProvider.
                    """
            case let .projectNumberLookupFailed(detail):
                return "Could not resolve project number to verify GCS bucket ownership: \(detail)"
            case let .metadataIncomplete(bucket, missingField):
                return """
                    GCS bucket "\(bucket)" metadata is missing the `\(missingField)` field. \
                    This usually means insufficient IAM permissions on the bucket — refusing \
                    to write state without ownership verification.
                    """
            }
        }
    }

    private func bucketName() -> String {
        "swift-cloud-assets-\(projectId)"
    }

    private func ensureBucketExists() async throws {
        let bucket = bucketName()
        let token = try await GoogleCloud.Auth.shared.accessToken()

        if let metadata = try await fetchBucketMetadata(bucket: bucket, token: token) {
            try await verifyOwnership(bucket: bucket, metadata: metadata, token: token)
            return
        }

        try await createBucket(bucket: bucket, token: token)
    }

    /// Returns the bucket metadata if the bucket exists and we have read access.
    /// Returns `nil` on 404. Throws on other errors.
    private func fetchBucketMetadata(bucket: String, token: String) async throws -> [String: Any]? {
        let url = "https://storage.googleapis.com/storage/v1/b/\(bucket)"
        var request = HTTPClientRequest(url: url)
        request.method = .GET
        request.headers.add(name: "Authorization", value: "Bearer \(token)")
        let response = try await HTTPClient.shared.execute(request, timeout: .seconds(30))
        let buffer = try await response.body.collect(upTo: 64 * 1024)
        switch response.status {
        case .ok:
            let data = Data(buffer: buffer)
            return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        case .notFound:
            return nil
        default:
            let body = String(data: Data(buffer: buffer), encoding: .utf8) ?? ""
            throw HomeError.requestFailed(status: response.status.code, body: body)
        }
    }

    private func createBucket(bucket: String, token: String) async throws {
        let url = "https://storage.googleapis.com/storage/v1/b?project=\(projectId)"
        let payload: [String: Any] = [
            "name": bucket,
            "location": region.uppercased(),
            "iamConfiguration": ["uniformBucketLevelAccess": ["enabled": true]],
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        var request = HTTPClientRequest(url: url)
        request.method = .POST
        request.headers.add(name: "Authorization", value: "Bearer \(token)")
        request.headers.add(name: "Content-Type", value: "application/json")
        request.body = .bytes(ByteBuffer(data: body))
        let response = try await HTTPClient.shared.execute(request, timeout: .seconds(30))
        let buffer = try await response.body.collect(upTo: 64 * 1024)
        if response.status == .ok {
            return
        }
        if response.status == .conflict {
            // Bucket got created between our GET and POST, or exists in a foreign project.
            // Re-resolve and verify ownership.
            guard let metadata = try await fetchBucketMetadata(bucket: bucket, token: token) else {
                let body = String(data: Data(buffer: buffer), encoding: .utf8) ?? ""
                throw HomeError.requestFailed(status: response.status.code, body: body)
            }
            try await verifyOwnership(bucket: bucket, metadata: metadata, token: token)
            return
        }
        let bodyString = String(data: Data(buffer: buffer), encoding: .utf8) ?? ""
        throw HomeError.requestFailed(status: response.status.code, body: bodyString)
    }

    private func verifyOwnership(
        bucket: String,
        metadata: [String: Any],
        token: String
    ) async throws {
        // GCS bucket metadata returns `projectNumber` as a string (numeric id).
        guard let bucketProjectNumber = metadata["projectNumber"] as? String ?? (metadata["projectNumber"] as? Int).map(String.init) else {
            // Couldn't read projectNumber — likely insufficient IAM on the bucket.
            throw OwnershipError.metadataIncomplete(bucket: bucket, missingField: "projectNumber")
        }
        let expectedProjectNumber = try await resolveProjectNumber(token: token)
        guard bucketProjectNumber == expectedProjectNumber else {
            throw OwnershipError.crossProjectCollision(
                bucket: bucket,
                expectedProjectNumber: expectedProjectNumber,
                actualProjectNumber: bucketProjectNumber
            )
        }
    }

    /// Cache of `projectId → projectNumber`. Keyed so that distinct GoogleCloud.Home
    /// instances (e.g., a process driving multiple GCP projects) don't collide.
    private actor ProjectNumberCache {
        private var values: [String: String] = [:]

        func value(for projectId: String) -> String? {
            values[projectId]
        }

        func setValue(_ value: String, for projectId: String) {
            values[projectId] = value
        }
    }
    private static let projectNumberCache = ProjectNumberCache()

    private func resolveProjectNumber(token: String) async throws -> String {
        if let cached = await Self.projectNumberCache.value(for: projectId) {
            return cached
        }
        let url = "https://cloudresourcemanager.googleapis.com/v1/projects/\(projectId)"
        var request = HTTPClientRequest(url: url)
        request.method = .GET
        request.headers.add(name: "Authorization", value: "Bearer \(token)")
        let response = try await HTTPClient.shared.execute(request, timeout: .seconds(30))
        let buffer = try await response.body.collect(upTo: 64 * 1024)
        guard response.status == .ok else {
            let body = String(data: Data(buffer: buffer), encoding: .utf8) ?? ""
            throw OwnershipError.projectNumberLookupFailed("HTTP \(response.status.code): \(body)")
        }
        let data = Data(buffer: buffer)
        guard
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let projectNumber = json["projectNumber"] as? String
        else {
            throw OwnershipError.projectNumberLookupFailed(
                "projectNumber missing in projects.get response"
            )
        }
        await Self.projectNumberCache.setValue(projectNumber, for: projectId)
        return projectNumber
    }

    private func uploadObject(bucket: String, key: String, data: Data, contentType: String) async throws {
        let token = try await GoogleCloud.Auth.shared.accessToken()
        let encodedKey = encodeKey(key)
        let url =
            "https://storage.googleapis.com/upload/storage/v1/b/\(bucket)/o?uploadType=media&name=\(encodedKey)"
        var request = HTTPClientRequest(url: url)
        request.method = .POST
        request.headers.add(name: "Authorization", value: "Bearer \(token)")
        request.headers.add(name: "Content-Type", value: contentType)
        request.body = .bytes(ByteBuffer(data: data))
        let response = try await HTTPClient.shared.execute(request, timeout: .seconds(60))
        let buffer = try await response.body.collect(upTo: 1024 * 1024)
        guard response.status == .ok else {
            let body = String(data: Data(buffer: buffer), encoding: .utf8) ?? ""
            throw HomeError.requestFailed(status: response.status.code, body: body)
        }
    }

    private func downloadObject(bucket: String, key: String) async throws -> Data {
        let token = try await GoogleCloud.Auth.shared.accessToken()
        let encodedKey = encodeKey(key)
        let url = "https://storage.googleapis.com/storage/v1/b/\(bucket)/o/\(encodedKey)?alt=media"
        var request = HTTPClientRequest(url: url)
        request.method = .GET
        request.headers.add(name: "Authorization", value: "Bearer \(token)")
        let response = try await HTTPClient.shared.execute(request, timeout: .seconds(60))
        let buffer = try await response.body.collect(upTo: 64 * 1024 * 1024)
        guard response.status == .ok else {
            let body = String(data: Data(buffer: buffer), encoding: .utf8) ?? ""
            throw HomeError.requestFailed(status: response.status.code, body: body)
        }
        return Data(buffer: buffer)
    }

    private func encodeKey(_ key: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        return key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
    }
}

extension HomeProvider where Self == GoogleCloud.Home {
    public static func googleCloud(projectId: String, region: String = "us-central1") -> Self {
        .init(projectId: projectId, region: region)
    }
}
