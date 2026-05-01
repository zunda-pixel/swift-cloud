import CloudCore

extension Provider {
    public static func googleCloud(
        projectId: String,
        region: String = "us-central1",
        credentials: String? = nil,
        accessToken: String? = nil
    ) -> Self {
        .init(
            plugin: .gcp,
            configuration: [
                "project": projectId,
                "region": region,
                "credentials": credentials,
                "accessToken": accessToken,
            ],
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
                ],
                options: nil,
                context: context
            )
        }
    }
}
