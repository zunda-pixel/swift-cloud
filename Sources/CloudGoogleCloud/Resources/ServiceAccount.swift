import CloudCore

extension GoogleCloud {
    public struct ServiceAccount: GoogleCloudResourceProvider {
        public let resource: Resource

        public var email: Output<String> {
            output.keyPath("email")
        }

        public var member: Output<String> {
            "serviceAccount:\(email)"
        }

        public init(
            _ name: String,
            displayName: String? = nil,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            let iam = GoogleCloud.APIService.dependency("iam", options: options, context: context)
            let dependsOn: [any ResourceProvider] = (options?.dependsOn ?? []) + [iam]
            let resolved = (options ?? .init()).dependsOn(dependsOn)

            resource = Resource(
                name: name,
                type: "gcp:serviceaccount:Account",
                properties: [
                    "accountId": tokenize(context.stage, name, maxLength: 30),
                    "displayName": displayName ?? name,
                ],
                options: resolved,
                context: context,
                maxNameLength: 30
            )
        }
    }
}
