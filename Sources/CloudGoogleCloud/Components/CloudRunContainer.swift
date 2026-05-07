import CloudCore
import Foundation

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

        func encode(envOverride: EnvironmentBackedEnv?) -> AnyEncodable {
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

// MARK: - Port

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

// MARK: - EnvVariable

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

// MARK: - VolumeMount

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

// MARK: - Probe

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

// MARK: - EnvironmentBackedEnv (internal)

/// Internal helper: an env list that combines a static [EnvVariable] spec with a
/// dynamic Environment populated by Linkable. The Environment is mutated up to
/// YAML serialization time, so we evaluate it lazily here.
struct EnvironmentBackedEnv: Encodable, @unchecked Sendable {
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
