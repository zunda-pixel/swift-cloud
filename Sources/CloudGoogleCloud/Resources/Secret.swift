import CloudCore

extension GoogleCloud {
    public struct Secret: GoogleCloudResourceProvider {
        public let resource: Resource

        public var secretId: Output<String> {
            output.keyPath("secretId")
        }

        /// The fully qualified resource name (`projects/<project>/secrets/<secretId>`),
        /// suitable for IAM bindings and `cloudrunv2` `secret_key_ref`.
        public var fullName: Output<String> {
            output.keyPath("id")
        }

        public init(
            _ secretId: String,
            replication: Replication = .automatic,
            preventDestroy: Bool = false,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            let api = GoogleCloud.APIService.dependency("secretmanager", options: options, context: context)
            let dependsOn: [any ResourceProvider] = (options?.dependsOn ?? []) + [api]
            var resolved = (options ?? .init()).dependsOn(dependsOn)
            if preventDestroy {
                resolved = resolved.protect(true)
            }

            resource = Resource(
                name: secretId,
                type: "gcp:secretmanager:Secret",
                properties: [
                    "secretId": secretId,
                    "replication": replication.encoded,
                ],
                options: resolved,
                context: context
            )
        }
    }
}

extension GoogleCloud.Secret {
    public enum Replication {
        case automatic
        case userManaged(locations: [String])

        var encoded: AnyEncodable {
            switch self {
            case .automatic:
                return ["auto": [:] as [String: String]]
            case .userManaged(let locations):
                return [
                    "userManaged": [
                        "replicas": locations.map { ["location": $0] }
                    ]
                ]
            }
        }
    }
}

extension GoogleCloud {
    public struct SecretVersion: GoogleCloudResourceProvider {
        public let resource: Resource

        public init(
            _ name: String,
            secret: Secret,
            data: any Input<String>,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            resource = Resource(
                name: name,
                type: "gcp:secretmanager:SecretVersion",
                properties: [
                    "secret": secret.fullName,
                    "secretData": data,
                ],
                options: options,
                context: context
            )
        }
    }
}
