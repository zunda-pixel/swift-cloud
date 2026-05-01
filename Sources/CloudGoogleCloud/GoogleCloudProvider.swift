import CloudCore

extension Provider {
    public static func googleCloud(
        projectId: String,
        region: String = "us-central1",
        credentials: String? = nil,
        accessToken: String? = nil,
        defaultLabels: [String: String]? = nil
    ) -> Self {
        var path: [String: String?] = [:]
        if let defaultLabels {
            for (key, value) in defaultLabels {
                path["defaultLabels.\(key)"] = value
            }
        }
        return .init(
            plugin: .gcp,
            configuration: [
                "project": projectId,
                "region": region,
                "credentials": credentials,
                "accessToken": accessToken,
            ],
            pathConfiguration: path,
            dependencies: [.dockerBuild]
        )
    }
}

extension GoogleCloud {
    public struct Provider: ResourceProvider {
        public let resource: Resource

        public init(
            _ name: String,
            projectId: String,
            region: String = "us-central1",
            credentials: String? = nil,
            accessToken: String? = nil,
            defaultLabels: [String: String]? = nil,
            context: Context = .current
        ) {
            resource = Resource(
                name: name,
                type: "pulumi:providers:gcp",
                properties: [
                    "project": projectId,
                    "region": region,
                    "credentials": credentials,
                    "accessToken": accessToken,
                    "defaultLabels": defaultLabels,
                ],
                options: nil,
                context: context
            )
        }
    }
}
