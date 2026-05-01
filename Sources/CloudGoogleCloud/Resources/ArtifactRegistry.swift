import CloudCore

extension GoogleCloud {
    public struct ArtifactRegistry: GoogleCloudResourceProvider {
        public let resource: Resource
        public let location: String

        public var repositoryId: Output<String> {
            output.keyPath("repositoryId")
        }

        public var url: Output<String> {
            "\(location)-docker.pkg.dev/\(resource.context.googleCloudProjectId)/\(repositoryId)"
        }

        public init(
            _ name: String,
            location: String? = nil,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            let location = location ?? context.googleCloudRegion
            self.location = location

            let api = GoogleCloud.APIService.dependency("artifactregistry", options: options, context: context)
            let dependsOn: [any ResourceProvider] = (options?.dependsOn ?? []) + [api]
            let resolved = (options ?? .init()).dependsOn(dependsOn)

            resource = Resource(
                name: name,
                type: "gcp:artifactregistry:Repository",
                properties: [
                    "format": "DOCKER",
                    "location": location,
                    "repositoryId": tokenize(context.stage, name, maxLength: 60),
                    "cleanupPolicies": [
                        [
                            "id": "delete-untagged",
                            "action": "DELETE",
                            "condition": [
                                "tagState": "UNTAGGED",
                                "olderThan": "86400s",
                            ],
                        ]
                    ],
                ],
                options: resolved,
                context: context,
                maxNameLength: 60
            )
        }
    }
}

extension GoogleCloud.ArtifactRegistry {
    public static func shared(
        location: String? = nil,
        options: Resource.Options? = nil,
        context: Context = .current
    ) -> Self {
        let suffix = options?.provider.map { $0.resource.chosenName } ?? ""
        return GoogleCloud.ArtifactRegistry(
            "shared-artifact-registry-\(suffix)",
            location: location,
            options: .provider(options?.provider),
            context: context
        )
    }
}
