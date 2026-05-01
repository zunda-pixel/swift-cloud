import CloudCore

extension GoogleCloud {
    public struct Bucket: GoogleCloudComponent {
        internal let bucket: Resource
        public let location: String

        public var name: Output<String> {
            bucket.id
        }

        public var url: Output<String> {
            "gs://\(name)"
        }

        public init(
            _ name: String,
            location: String? = nil,
            forceDestroy: Bool = true,
            uniformAccess: Bool = true,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            let location = location ?? context.googleCloudRegion
            self.location = location

            let api = GoogleCloud.APIService.dependency("storage", options: options, context: context)
            let dependsOn: [any ResourceProvider] = (options?.dependsOn ?? []) + [api]
            let resolved = (options ?? .init()).dependsOn(dependsOn)

            bucket = Resource(
                name: name,
                type: "gcp:storage:Bucket",
                properties: [
                    "location": location.uppercased(),
                    "forceDestroy": forceDestroy,
                    "uniformBucketLevelAccess": uniformAccess,
                ],
                options: resolved,
                context: context,
                maxNameLength: 63
            )
        }
    }
}

extension GoogleCloud.Bucket: GoogleCloudLinkable {
    public var environmentVariables: [String: any Input<String>] {
        [
            "BUCKET_\(bucket.chosenName)_NAME": name,
            "BUCKET_\(bucket.chosenName)_URL": url,
        ]
    }

    public func grantAccess(
        to serviceAccountEmail: any Input<String>,
        named: String,
        context: Context
    ) {
        _ = Resource(
            name: "\(named)-\(bucket.chosenName)-bucket-iam",
            type: "gcp:storage:BucketIAMMember",
            properties: [
                "bucket": name,
                "role": "roles/storage.objectAdmin",
                "member": "serviceAccount:\(serviceAccountEmail)",
            ],
            options: bucket.options,
            context: context
        )
    }
}
