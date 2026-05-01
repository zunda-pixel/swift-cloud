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
    private func bucketName() -> String {
        "swift-cloud-assets-\(projectId)"
    }

    private func ensureBucketExists() async throws {
        let bucket = bucketName()
        let token = try await GoogleCloud.Auth.shared.accessToken()

        let getURL = "https://storage.googleapis.com/storage/v1/b/\(bucket)"
        var head = HTTPClientRequest(url: getURL)
        head.method = .GET
        head.headers.add(name: "Authorization", value: "Bearer \(token)")
        let headResp = try await HTTPClient.shared.execute(head, timeout: .seconds(30))
        let headBuffer = try await headResp.body.collect(upTo: 64 * 1024)
        if headResp.status == .ok {
            return
        }
        if headResp.status != .notFound {
            // Surface unexpected errors (e.g., 403)
            let body = String(data: Data(buffer: headBuffer), encoding: .utf8) ?? ""
            throw HomeError.requestFailed(status: headResp.status.code, body: body)
        }

        let createURL = "https://storage.googleapis.com/storage/v1/b?project=\(projectId)"
        let payload: [String: Any] = [
            "name": bucket,
            "location": region.uppercased(),
            "iamConfiguration": ["uniformBucketLevelAccess": ["enabled": true]],
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        var create = HTTPClientRequest(url: createURL)
        create.method = .POST
        create.headers.add(name: "Authorization", value: "Bearer \(token)")
        create.headers.add(name: "Content-Type", value: "application/json")
        create.body = .bytes(ByteBuffer(data: body))
        let createResp = try await HTTPClient.shared.execute(create, timeout: .seconds(30))
        let createBuffer = try await createResp.body.collect(upTo: 64 * 1024)
        // 409 is "already owned" — treat as success
        if createResp.status == .ok || createResp.status == .conflict {
            return
        }
        let bodyString = String(data: Data(buffer: createBuffer), encoding: .utf8) ?? ""
        throw HomeError.requestFailed(status: createResp.status.code, body: bodyString)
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
