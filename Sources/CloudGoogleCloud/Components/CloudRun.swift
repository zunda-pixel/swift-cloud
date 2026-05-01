import CloudCore
import Foundation

extension GoogleCloud {
    public struct CloudRun: GoogleCloudComponent, EnvironmentProvider {
        public let serviceAccount: ServiceAccount
        public let dockerImage: DockerImage?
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
            url
        }

        /// Multi-container designated init. Use this when you need sidecars,
        /// secret-sourced env, volumes, probes, or container `dependsOn`.
        public init(
            _ name: String,
            serviceAccount providedServiceAccount: ServiceAccount? = nil,
            location: String? = nil,
            containers: [Container],
            volumes: [Volume] = [],
            ingress: Ingress = .all,
            timeout: Duration = .seconds(300),
            concurrency: Int = 80,
            minInstances: Int = 0,
            maxInstances: Int = 100,
            executionEnvironment: ExecutionEnvironment? = nil,
            allowUnauthenticated: Bool = true,
            deletionProtection: Bool = false,
            ignoreImageChanges: Bool = false,
            labels: [String: String]? = nil,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            precondition(!containers.isEmpty, "GoogleCloud.CloudRun requires at least one container")

            let location = location ?? context.googleCloudRegion
            self.location = location

            let runAPI = GoogleCloud.APIService.dependency("run", options: options, context: context)
            let dependsOn: [any ResourceProvider] = (options?.dependsOn ?? []) + [runAPI]
            var resolved = (options ?? .init()).dependsOn(dependsOn)
            if ignoreImageChanges {
                resolved = resolved.ignoreChanges(
                    (resolved.ignoreChanges ?? []) + ["template.containers[0].image"]
                )
            }

            // Reuse the first container's plain env as the EnvironmentProvider surface.
            // Linkable env merges happen onto this Environment.
            let envSurface = Environment(shape: .nameValueList)
            self.environment = envSurface

            self.serviceAccount =
                providedServiceAccount
                ?? ServiceAccount(
                    "\(name)-sa",
                    displayName: "Cloud Run service account for \(name)",
                    options: options,
                    context: context
                )
            // dockerImage is only set by the convenience init; designated init has no
            // single canonical image.
            self.dockerImage = nil

            // Synchronize environment-provider env into the first container's env list.
            // We flatten container[0].env at encode time to include both the static spec
            // and Linkable-injected env vars.
            let firstContainerEnv = EnvironmentBackedEnv(
                static: containers[0].env,
                dynamic: envSurface
            )

            var renderedContainers: [AnyEncodable] = []
            for (idx, container) in containers.enumerated() {
                if idx == 0 {
                    renderedContainers.append(container.encode(envOverride: firstContainerEnv))
                } else {
                    renderedContainers.append(container.encode(envOverride: nil))
                }
            }

            let template: AnyEncodable = [
                "serviceAccount": self.serviceAccount.email,
                "timeout": "\(timeout.components.seconds)s",
                "maxInstanceRequestConcurrency": concurrency,
                "executionEnvironment": executionEnvironment?.rawValue,
                "scaling": [
                    "minInstanceCount": minInstances,
                    "maxInstanceCount": maxInstances,
                ],
                "containers": renderedContainers,
                "volumes": volumes.isEmpty ? nil : volumes.map { $0.encoded },
            ]

            service = Resource(
                name: name,
                type: "gcp:cloudrunv2:Service",
                properties: [
                    "location": location,
                    "ingress": ingress.rawValue,
                    "deletionProtection": deletionProtection,
                    "labels": labels,
                    "template": template,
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
        }

        /// Convenience init: build the given Swift target into a single-container
        /// Cloud Run service. Equivalent to calling the designated init with
        /// `containers: [.image(name: "app", image: <built-image>.uri, ...)]`.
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
            deletionProtection: Bool = false,
            architecture: Architecture = .current,
            environment: [String: any Input<String>] = [:],
            arguments: [String]? = nil,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            let location = location ?? context.googleCloudRegion
            let repository = ArtifactRegistry.shared(location: location, options: options, context: context)
            let dockerFilePath = Docker.Dockerfile.filePath(name)

            let dockerImage = DockerImage(
                "\(name)-image",
                repository: repository,
                dockerFilePath: dockerFilePath,
                architecture: architecture,
                options: options,
                context: context
            )

            let initialEnv = environment.map { Container.EnvVariable.plain($0.key, $0.value) }
                + [Container.EnvVariable.plain("PORT", "\(port)")]

            self.init(
                name,
                location: location,
                containers: [
                    Container(
                        name: "app",
                        image: dockerImage.uri,
                        cpu: cpu,
                        memory: memory,
                        cpuIdle: minInstances == 0,
                        ports: [Container.Port(name: "http1", containerPort: port)],
                        env: initialEnv
                    )
                ],
                ingress: ingress,
                timeout: timeout,
                concurrency: concurrency,
                minInstances: minInstances,
                maxInstances: maxInstances,
                allowUnauthenticated: allowUnauthenticated,
                deletionProtection: deletionProtection,
                options: options,
                context: context
            )

            context.store.build { ctx in
                let dockerFile: String
                if let arguments {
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

    public enum ExecutionEnvironment: String, Sendable {
        case gen1 = "EXECUTION_ENVIRONMENT_GEN1"
        case gen2 = "EXECUTION_ENVIRONMENT_GEN2"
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

// MARK: - Container

extension GoogleCloud.CloudRun {
    public struct Container: Sendable {
        public var name: String
        public var image: any Input<String>
        public var args: [String]?
        public var command: [String]?
        public var cpu: String
        public var memory: String
        public var cpuIdle: Bool
        public var startupCpuBoost: Bool
        public var ports: [Port]
        public var env: [EnvVariable]
        public var volumeMounts: [VolumeMount]
        public var startupProbe: Probe?
        public var livenessProbe: Probe?
        public var dependsOn: [String]

        public init(
            name: String,
            image: any Input<String>,
            args: [String]? = nil,
            command: [String]? = nil,
            cpu: String = "1",
            memory: String = "512Mi",
            cpuIdle: Bool = false,
            startupCpuBoost: Bool = true,
            ports: [Port] = [],
            env: [EnvVariable] = [],
            volumeMounts: [VolumeMount] = [],
            startupProbe: Probe? = nil,
            livenessProbe: Probe? = nil,
            dependsOn: [String] = []
        ) {
            self.name = name
            self.image = image
            self.args = args
            self.command = command
            self.cpu = cpu
            self.memory = memory
            self.cpuIdle = cpuIdle
            self.startupCpuBoost = startupCpuBoost
            self.ports = ports
            self.env = env
            self.volumeMounts = volumeMounts
            self.startupProbe = startupProbe
            self.livenessProbe = livenessProbe
            self.dependsOn = dependsOn
        }

        fileprivate func encode(envOverride: EnvironmentBackedEnv?) -> AnyEncodable {
            let envField: AnyEncodable
            if let envOverride {
                envField = AnyEncodable(envOverride)
            } else if env.isEmpty {
                envField = AnyEncodable(nil as Sendable?)
            } else {
                envField = AnyEncodable(env.map { $0.encoded })
            }
            return [
                "name": name,
                "image": image,
                "args": args,
                "command": command,
                "resources": [
                    "limits": [
                        "cpu": cpu,
                        "memory": memory,
                    ],
                    "cpuIdle": cpuIdle,
                    "startupCpuBoost": startupCpuBoost,
                ],
                "ports": ports.isEmpty ? nil : ports.map { $0.encoded },
                "env": envField,
                "volumeMounts": volumeMounts.isEmpty ? nil : volumeMounts.map { $0.encoded },
                "startupProbe": startupProbe?.encoded,
                "livenessProbe": livenessProbe?.encoded,
                "dependsOn": dependsOn.isEmpty ? nil : dependsOn,
            ]
        }
    }
}

extension GoogleCloud.CloudRun.Container {
    public struct Port: Sendable {
        public var name: String?
        public var containerPort: Int

        public init(name: String? = nil, containerPort: Int) {
            self.name = name
            self.containerPort = containerPort
        }

        var encoded: AnyEncodable {
            ["name": name, "containerPort": containerPort]
        }
    }
}

extension GoogleCloud.CloudRun.Container {
    public struct EnvVariable: Sendable {
        public var name: String
        public var value: (any Input<String>)?
        public var secretRef: SecretRef?

        public init(
            name: String,
            value: (any Input<String>)? = nil,
            secretRef: SecretRef? = nil
        ) {
            self.name = name
            self.value = value
            self.secretRef = secretRef
        }

        public static func plain(_ name: String, _ value: any Input<String>) -> Self {
            .init(name: name, value: value)
        }

        public static func secret(
            _ name: String,
            _ secret: GoogleCloud.Secret,
            version: String = "latest"
        ) -> Self {
            .init(name: name, secretRef: .init(secret: secret.secretId, version: version))
        }

        public static func secret(
            _ name: String,
            secretId: any Input<String>,
            version: String = "latest"
        ) -> Self {
            .init(name: name, secretRef: .init(secret: secretId, version: version))
        }

        var encoded: AnyEncodable {
            if let secretRef {
                return [
                    "name": name,
                    "valueSource": [
                        "secretKeyRef": [
                            "secret": secretRef.secret,
                            "version": secretRef.version,
                        ]
                    ],
                ]
            } else {
                return ["name": name, "value": value]
            }
        }
    }

    public struct SecretRef: Sendable {
        public var secret: any Input<String>
        public var version: String

        public init(secret: any Input<String>, version: String = "latest") {
            self.secret = secret
            self.version = version
        }
    }
}

extension GoogleCloud.CloudRun.Container {
    public struct VolumeMount: Sendable {
        public var name: String
        public var mountPath: String

        public init(name: String, mountPath: String) {
            self.name = name
            self.mountPath = mountPath
        }

        var encoded: AnyEncodable {
            ["name": name, "mountPath": mountPath]
        }
    }
}

extension GoogleCloud.CloudRun.Container {
    public struct Probe: Sendable {
        public enum Action: Sendable {
            case tcp(port: Int)
            case http(path: String, port: Int, headers: [String: String]? = nil)
        }

        public var action: Action
        public var timeoutSeconds: Int?
        public var periodSeconds: Int?
        public var failureThreshold: Int?
        public var initialDelaySeconds: Int?

        public init(
            action: Action,
            timeoutSeconds: Int? = nil,
            periodSeconds: Int? = nil,
            failureThreshold: Int? = nil,
            initialDelaySeconds: Int? = nil
        ) {
            self.action = action
            self.timeoutSeconds = timeoutSeconds
            self.periodSeconds = periodSeconds
            self.failureThreshold = failureThreshold
            self.initialDelaySeconds = initialDelaySeconds
        }

        public static func tcp(
            port: Int,
            timeoutSeconds: Int? = nil,
            periodSeconds: Int? = nil,
            failureThreshold: Int? = nil,
            initialDelaySeconds: Int? = nil
        ) -> Self {
            .init(
                action: .tcp(port: port),
                timeoutSeconds: timeoutSeconds,
                periodSeconds: periodSeconds,
                failureThreshold: failureThreshold,
                initialDelaySeconds: initialDelaySeconds
            )
        }

        public static func http(
            path: String,
            port: Int,
            headers: [String: String]? = nil,
            timeoutSeconds: Int? = nil,
            periodSeconds: Int? = nil,
            failureThreshold: Int? = nil,
            initialDelaySeconds: Int? = nil
        ) -> Self {
            .init(
                action: .http(path: path, port: port, headers: headers),
                timeoutSeconds: timeoutSeconds,
                periodSeconds: periodSeconds,
                failureThreshold: failureThreshold,
                initialDelaySeconds: initialDelaySeconds
            )
        }

        var encoded: AnyEncodable {
            switch action {
            case .tcp(let port):
                return [
                    "tcpSocket": ["port": port],
                    "timeoutSeconds": timeoutSeconds,
                    "periodSeconds": periodSeconds,
                    "failureThreshold": failureThreshold,
                    "initialDelaySeconds": initialDelaySeconds,
                ]
            case .http(let path, let port, let headers):
                let httpHeaders: [[String: String]]? = headers.map { dict in
                    dict.map { ["name": $0.key, "value": $0.value] }
                }
                return [
                    "httpGet": [
                        "path": path,
                        "port": port,
                        "httpHeaders": httpHeaders as Any?,
                    ],
                    "timeoutSeconds": timeoutSeconds,
                    "periodSeconds": periodSeconds,
                    "failureThreshold": failureThreshold,
                    "initialDelaySeconds": initialDelaySeconds,
                ]
            }
        }
    }
}

// MARK: - Volume

extension GoogleCloud.CloudRun {
    public struct Volume: Sendable {
        public var name: String
        public var source: Source

        public init(name: String, source: Source) {
            self.name = name
            self.source = source
        }

        public enum Source: Sendable {
            case secret(SecretVolume)
            case emptyDir(EmptyDir)
        }

        var encoded: AnyEncodable {
            switch source {
            case .secret(let v):
                return ["name": name, "secret": v.encoded]
            case .emptyDir(let v):
                return ["name": name, "emptyDir": v.encoded]
            }
        }
    }

    public struct SecretVolume: Sendable {
        public var secret: any Input<String>
        public var items: [Item]
        public var defaultMode: Int?

        public init(secret: any Input<String>, items: [Item], defaultMode: Int? = nil) {
            self.secret = secret
            self.items = items
            self.defaultMode = defaultMode
        }

        public init(secret: GoogleCloud.Secret, items: [Item], defaultMode: Int? = nil) {
            self.init(secret: secret.secretId, items: items, defaultMode: defaultMode)
        }

        public struct Item: Sendable {
            public var version: String
            public var path: String
            public var mode: Int?

            public init(version: String = "latest", path: String, mode: Int? = nil) {
                self.version = version
                self.path = path
                self.mode = mode
            }

            var encoded: AnyEncodable {
                ["version": version, "path": path, "mode": mode]
            }
        }

        var encoded: AnyEncodable {
            [
                "secret": secret,
                "items": items.map { $0.encoded },
                "defaultMode": defaultMode,
            ]
        }
    }

    public struct EmptyDir: Sendable {
        public var medium: Medium?
        public var sizeLimit: String?

        public init(medium: Medium? = nil, sizeLimit: String? = nil) {
            self.medium = medium
            self.sizeLimit = sizeLimit
        }

        public enum Medium: String, Sendable {
            case memory = "MEMORY"
        }

        var encoded: AnyEncodable {
            ["medium": medium?.rawValue, "sizeLimit": sizeLimit]
        }
    }
}

// Internal helper: an env list that combines a static [EnvVariable] spec with a
// dynamic Environment populated by Linkable. The Environment is mutated up to
// YAML serialization time, so we evaluate it lazily here.
private struct EnvironmentBackedEnv: Encodable, @unchecked Sendable {
    let `static`: [GoogleCloud.CloudRun.Container.EnvVariable]
    let dynamic: Environment

    private struct NameValuePair: Codable {
        let name: String
        let value: String
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        for env in `static` {
            try container.encode(env.encoded)
        }
        // Environment with shape .nameValueList encodes to [{name, value}, ...].
        // Splice those entries into our list rather than nesting.
        let data = try JSONEncoder().encode(dynamic)
        let pairs = try JSONDecoder().decode([NameValuePair].self, from: data)
        for pair in pairs {
            try container.encode(pair)
        }
    }
}
