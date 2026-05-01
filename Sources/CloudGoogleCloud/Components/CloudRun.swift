import CloudCore
import Foundation

extension GoogleCloud {
    public struct CloudRun: GoogleCloudComponent, EnvironmentProvider {
        public let serviceAccount: ServiceAccount
        public let dockerImage: DockerImage
        public let service: Resource
        public let invokerBinding: Resource?
        public let environment: Environment
        public let location: String

        public var name: Output<String> {
            service.name
        }

        public var chosenName: String {
            service.chosenName
        }

        public var url: Output<String> {
            service.output.keyPath("uri")
        }

        public var hostname: Output<String> {
            // Cloud Run's `uri` is like https://<svc>-<hash>-<region>.run.app
            // Pulumi YAML lacks a string-strip primitive; expose `uri` as canonical and leave
            // hostname-only consumers to apply ${...} expressions externally.
            url
        }

        public init(
            _ name: String,
            targetName: String,
            location: String? = nil,
            cpu: String = "1",
            memory: String = "512Mi",
            port: Int = 8080,
            concurrency: Int = 80,
            timeout: Duration = .seconds(300),
            minInstances: Int = 0,
            maxInstances: Int = 100,
            allowUnauthenticated: Bool = true,
            ingress: Ingress = .all,
            architecture: Architecture = .current,
            environment: [String: any Input<String>] = [:],
            arguments: [String]? = nil,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            let location = location ?? context.googleCloudRegion
            self.location = location

            let runAPI = GoogleCloud.APIService.dependency("run", options: options, context: context)
            let dependsOn: [any ResourceProvider] = (options?.dependsOn ?? []) + [runAPI]
            let resolved = (options ?? .init()).dependsOn(dependsOn)

            self.environment = Environment(environment, shape: .nameValueList)
            self.environment["PORT"] = "\(port)"

            serviceAccount = ServiceAccount(
                "\(name)-sa",
                displayName: "Cloud Run service account for \(name)",
                options: options,
                context: context
            )

            let repository = ArtifactRegistry.shared(location: location, options: options, context: context)
            let dockerFilePath = Docker.Dockerfile.filePath(name)

            dockerImage = DockerImage(
                "\(name)-image",
                repository: repository,
                dockerFilePath: dockerFilePath,
                architecture: architecture,
                options: options,
                context: context
            )

            service = Resource(
                name: name,
                type: "gcp:cloudrunv2:Service",
                properties: [
                    "location": location,
                    "ingress": ingress.rawValue,
                    "deletionProtection": false,
                    "template": [
                        "serviceAccount": serviceAccount.email,
                        "timeout": "\(timeout.components.seconds)s",
                        "maxInstanceRequestConcurrency": concurrency,
                        "scaling": [
                            "minInstanceCount": minInstances,
                            "maxInstanceCount": maxInstances,
                        ],
                        "containers": [
                            [
                                "image": dockerImage.uri,
                                "resources": [
                                    "limits": [
                                        "cpu": cpu,
                                        "memory": memory,
                                    ],
                                    "cpuIdle": minInstances == 0,
                                    "startupCpuBoost": true,
                                ],
                                "ports": [
                                    [
                                        "name": "http1",
                                        "containerPort": port,
                                    ]
                                ],
                                "env": self.environment,
                            ]
                        ],
                    ],
                    "traffic": [
                        [
                            "type": "TRAFFIC_TARGET_ALLOCATION_TYPE_LATEST",
                            "percent": 100,
                        ]
                    ],
                ],
                options: resolved,
                context: context
            )

            if allowUnauthenticated {
                invokerBinding = Resource(
                    name: "\(name)-invoker",
                    type: "gcp:cloudrunv2:ServiceIamMember",
                    properties: [
                        "name": service.name,
                        "location": location,
                        "role": "roles/run.invoker",
                        "member": "allUsers",
                    ],
                    options: options,
                    context: context
                )
            } else {
                invokerBinding = nil
            }

            context.store.build { ctx in
                let dockerFile: String
                if let arguments = arguments {
                    dockerFile = Docker.Dockerfile.ubuntu(
                        targetName: targetName,
                        architecture: architecture,
                        port: port,
                        arguments: arguments
                    )
                } else {
                    dockerFile = Docker.Dockerfile.ubuntu(
                        targetName: targetName,
                        architecture: architecture,
                        port: port
                    )
                }
                try Docker.Dockerfile.write(dockerFile, to: dockerFilePath)
                try await ctx.builder.buildUbuntu(targetName: targetName, architecture: architecture)
            }
        }
    }
}

extension GoogleCloud.CloudRun {
    public enum Ingress: String, Sendable {
        case all = "INGRESS_TRAFFIC_ALL"
        case internalOnly = "INGRESS_TRAFFIC_INTERNAL_ONLY"
        case internalAndLoadBalancer = "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
    }
}

extension GoogleCloud.CloudRun {
    @discardableResult
    public func link(_ linkables: any GoogleCloudLinkable...) -> Self {
        link(linkables)
    }

    @discardableResult
    public func link(_ linkables: [any GoogleCloudLinkable]) -> Self {
        for linkable in linkables {
            linkable.grantAccess(
                to: serviceAccount.email,
                named: chosenName,
                context: serviceAccount.resource.context
            )
            environment.merge(linkable.environmentVariables)
        }
        return self
    }
}
