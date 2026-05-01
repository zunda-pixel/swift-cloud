import CloudCore

extension GoogleCloud {
    public struct DockerImage: GoogleCloudResourceProvider {
        public let resource: Resource

        public var ref: Output<String> {
            output.keyPath("ref")
        }

        public var uri: Output<String> {
            ref
        }

        public init(
            _ name: String,
            repository: ArtifactRegistry,
            dockerFilePath: String,
            dockerContext: String = Context.projectDirectory,
            architecture: Architecture = .current,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            let clientConfig: Variable<[String: String]> = .invoke(
                name: "gcp-client-config",
                function: "gcp:organizations:getClientConfig"
            )

            let registryHost = "\(repository.location)-docker.pkg.dev"
            let imageTag: Output<String> = "\(repository.url)/\(name):latest"

            let dependsOn: [any ResourceProvider] = (options?.dependsOn ?? []) + [repository]
            let resolved = (options ?? .init()).dependsOn(dependsOn)

            resource = Resource(
                name: name,
                type: "docker-build:Image",
                properties: [
                    "context": ["location": dockerContext],
                    "dockerfile": ["location": dockerFilePath],
                    "platforms": ["linux/\(architecture.dockerPlatform)"],
                    "push": true,
                    "tags": [imageTag],
                    "registries": [
                        [
                            "address": registryHost,
                            "username": "oauth2accesstoken",
                            "password": clientConfig.output.keyPath("accessToken"),
                        ]
                    ],
                    "buildArgs": ["DOCKER_BUILDKIT": "1"],
                ],
                options: resolved,
                context: context
            )
        }
    }
}
